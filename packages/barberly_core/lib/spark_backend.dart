import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// Decrements the active queue count without hiding inconsistent queue state.
int decrementActiveQueueCount(int currentCount) {
  if (currentCount <= 0) {
    throw StateError('عداد الطابور غير متوافق مع الدور النشط. حدّث الطابور ثم أعد المحاولة.');
  }
  return currentCount - 1;
}

/// Reads a trusted integer from queue metadata without silently truncating values.
int requireQueueInteger(
  Object? value, {
  required String label,
  required int min,
  int? max,
}) {
  if (value is! int || value < min || (max != null && value > max)) {
    throw StateError('بيانات $label غير متوافقة. حدّث الطابور ثم أعد المحاولة.');
  }
  return value;
}

/// Counts every active queue entry before [queueNumber].
///
/// The queue capacity is bounded at 1,000, so the live query can safely read
/// the complete active queue instead of silently truncating it at 100 entries.
int countQueueEntriesAhead(
  Iterable<Map<String, dynamic>> entries,
  int queueNumber,
) {
  const activeStatuses = {'waiting', 'called', 'serving'};
  return entries.where((entry) {
    final number = entry['queueNumber'];
    return number is int &&
        number > 0 &&
        number < queueNumber &&
        activeStatuses.contains(entry['status']);
  }).length;
}

void requireMatchingActiveReservation({
  required bool exists,
  required Object? activeShopId,
  required Object? activeReservationId,
  required Object? activeCustomerId,
  required String shopId,
  required String reservationId,
  required String customerId,
}) {
  if (!exists ||
      activeShopId != shopId ||
      activeReservationId != reservationId ||
      activeCustomerId != customerId) {
    throw StateError('مرجع الحجز النشط مفقود أو لا يطابق الدور الحالي.');
  }
}

/// Returns whether a shop may accept new queue entries at [now].
/// Firestore rules remain authoritative; this is an early UI/client check.
bool isShopSubscriptionActive(
  Map<String, dynamic> shopData, {
  DateTime? now,
}) {
  final current = now ?? DateTime.now();
  final status = shopData['subscriptionStatus'];
  if (status == 'trial') {
    final explicitEnd = shopData['trialEndsAt'];
    if (explicitEnd is Timestamp) return explicitEnd.toDate().isAfter(current);
    final startedAt = shopData['trialStartedAt'];
    return startedAt is Timestamp &&
        startedAt.toDate().add(const Duration(days: 14)).isAfter(current);
  }
  if (status == 'active') {
    if (!['monthly', 'yearly'].contains(shopData['plan'])) return false;
    final end = shopData['subscriptionEndsAt'];
    return end is Timestamp && end.toDate().isAfter(current);
  }
  return false;
}

/// Spark-compatible client operations. Every write is guarded by Firestore
/// security rules and grouped into transactions where queue state changes.
class SparkBackend {
  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static Future<void> createShop({
    required String uid,
    required String name,
    required String city,
    required String phone,
  }) async {
    final profileRef = _db.collection('profiles').doc(uid);
    final shopRef = _db.collection('shops').doc();
    final memberRef = shopRef.collection('members').doc(uid);
    final queueRef = shopRef.collection('meta').doc('queue');

    await _db.runTransaction((tx) async {
      final profile = await tx.get(profileRef);
      final data = profile.data();
      if (!profile.exists || data?['role'] != 'barber') {
        throw StateError('أنشئ حساب الحلاق أولاً.');
      }
      if ((data?['shopId'] as String?)?.isNotEmpty == true) {
        throw StateError('هذا الحساب مرتبط بمحل بالفعل.');
      }
      tx.set(shopRef, {
        'ownerId': uid,
        'name': name.trim(),
        'city': city.trim(),
        'phone': phone.trim(),
        'status': 'open',
        'subscriptionStatus': 'trial',
        'plan': 'free',
        'trialStartedAt': FieldValue.serverTimestamp(),
        // Firestore create rules require trial status, but an immediate explicit
        // end keeps new shops inactive until the owner grants a trial or plan.
        'trialEndsAt': FieldValue.serverTimestamp(),
        'queueCapacity': 25,
        'averageServiceMinutes': 20,
        'ratingCount': 0,
        'ratingTotal': 0,
        'lastRatedReservationId': null,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.set(memberRef, {
        'uid': uid,
        'role': 'owner',
        'displayName': data?['displayName'] ?? '',
        'joinedAt': FieldValue.serverTimestamp(),
      });
      tx.set(queueRef, {
        'sequence': 0,
        'activeCount': 0,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.update(profileRef, {
        'shopId': shopRef.id,
        'shopName': name.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<Map<String, dynamic>> createInvitation({
    required String uid,
    required String shopId,
    required String shopName,
  }) async {
    final random = Random.secure();
    final token = base64UrlEncode(
      List<int>.generate(32, (_) => random.nextInt(256)),
    ).replaceAll('=', '');
    final invitationRef = _db
        .collection('shops')
        .doc(shopId)
        .collection('invitations')
        .doc(token);
    await invitationRef.set({
      'shopId': shopId,
      'shopName': shopName,
      'createdBy': uid,
      'createdAt': FieldValue.serverTimestamp(),
      'used': false,
    });
    final created = await invitationRef.get(
      const GetOptions(source: Source.server),
    );
    final createdAt = created.data()?['createdAt'];
    if (createdAt is! Timestamp) {
      throw StateError(
        'تعذر الحصول على وقت الخادم لإنشاء الدعوة. حاول مجدداً.',
      );
    }
    final serverOffsetMillis =
        createdAt.millisecondsSinceEpoch -
            DateTime.now().millisecondsSinceEpoch;
    final expiresAt = Timestamp(
      createdAt.seconds + const Duration(minutes: 15).inSeconds,
      createdAt.nanoseconds,
    );
    await invitationRef.update({'expiresAt': expiresAt});
    return {
      'token': token,
      'expiresAtMillis': expiresAt.millisecondsSinceEpoch,
      'serverOffsetMillis': serverOffsetMillis,
      'shopName': shopName,
    };
  }

  static Future<void> joinShop({
    required String uid,
    required String shopId,
    required String token,
  }) async {
    final profileRef = _db.collection('profiles').doc(uid);
    final shopRef = _db.collection('shops').doc(shopId);
    final invitationRef =
        shopRef.collection('invitations').doc(token);
    final memberRef = shopRef.collection('members').doc(uid);

    await _db.runTransaction((tx) async {
      final profile = await tx.get(profileRef);
      late final DocumentSnapshot<Map<String, dynamic>> invitation;
      try {
        invitation = await tx.get(invitationRef);
      } on FirebaseException catch (error) {
        if (error.code == 'permission-denied') {
          throw StateError(
            'انتهت صلاحية رمز الدعوة أو سبق استعماله. اطلب رمزاً جديداً من الحلاق.',
          );
        }
        rethrow;
      }
      if (!profile.exists || profile.data()?['role'] != 'customer') {
        throw StateError('يجب استخدام حساب زبون للانضمام.');
      }
      if ((profile.data()?['shopId'] as String?)?.isNotEmpty == true) {
        throw StateError('حسابك مرتبط بمحل بالفعل.');
      }
      if (!invitation.exists) {
        throw StateError('رمز الدعوة غير صالح.');
      }
      final invite = invitation.data()!;
      if (invite['used'] == true || invite['expiresAt'] is! Timestamp) {
        throw StateError('رمز الدعوة غير صالح. اطلب رمزاً جديداً من الحلاق.');
      }
      tx.set(memberRef, {
        'uid': uid,
        'role': 'customer',
        'displayName': profile.data()?['displayName'] ?? '',
        'invitationId': token,
        'joinedAt': FieldValue.serverTimestamp(),
      });
      tx.update(invitationRef, {
        'used': true,
        'usedBy': uid,
        'usedAt': FieldValue.serverTimestamp(),
      });
      tx.update(profileRef, {
        'shopId': shopId,
        'shopName': invite['shopName'] ?? 'محل الحلاقة',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<Map<String, dynamic>> createReservation({
    required String uid,
    required String shopId,
  }) async {
    final profileRef = _db.collection('profiles').doc(uid);
    final shopRef = _db.collection('shops').doc(shopId);
    final memberRef = shopRef.collection('members').doc(uid);
    final activeRef = _db.collection('activeReservations').doc(uid);
    final metaRef = shopRef.collection('meta').doc('queue');
    final reservationRef = shopRef.collection('reservations').doc();
    final publicQueueRef = shopRef.collection('publicQueue').doc(reservationRef.id);
    var queueNumber = 0;
    var waitMinutes = 0;

    await _db.runTransaction((tx) async {
      final profile = await tx.get(profileRef);
      final member = await tx.get(memberRef);
      final shop = await tx.get(shopRef);
      final active = await tx.get(activeRef);
      final meta = await tx.get(metaRef);
      if (!profile.exists ||
          profile.data()?['role'] != 'customer' ||
          profile.data()?['shopId'] != shopId ||
          !member.exists ||
          member.data()?['role'] != 'customer') {
        throw StateError('اربط حسابك بالمحل بدعوة صالحة أولاً.');
      }
      if (!shop.exists || shop.data()?['status'] != 'open') {
        throw StateError('المحل مغلق ولا يستقبل الحجوزات حالياً.');
      }
      if (!isShopSubscriptionActive(shop.data() ?? <String, dynamic>{})) {
        throw StateError('انتهت الفترة التجريبية أو الاشتراك. تواصل مع إدارة BARBERLY لتجديده.');
      }
      if (active.exists) {
        throw StateError('لديك حجز نشط بالفعل.');
      }
      final state = meta.data() ?? <String, dynamic>{};
      final capacity = requireQueueInteger(
        shop.data()?['queueCapacity'],
        label: 'سعة الطابور',
        min: 1,
        max: 1000,
      );
      final activeCount = requireQueueInteger(
        state['activeCount'],
        label: 'عدد الأدوار النشطة',
        min: 0,
        max: capacity,
      );
      final sequence = requireQueueInteger(
        state['sequence'],
        label: 'تسلسل الطابور',
        min: 0,
        max: 9007199254740990,
      );
      final averageServiceMinutes = requireQueueInteger(
        shop.data()?['averageServiceMinutes'],
        label: 'متوسط مدة الخدمة',
        min: 5,
        max: 120,
      );
      if (activeCount >= capacity) {
        throw StateError('اكتملت سعة الطابور حالياً.');
      }
      queueNumber = sequence + 1;
      waitMinutes = activeCount * averageServiceMinutes;
      tx.set(reservationRef, {
        'shopId': shopId,
        'customerId': uid,
        'customerName': profile.data()?['displayName'] ?? '',
        'customerPhone': profile.data()?['phoneNumber'] ?? '',
        'queueNumber': queueNumber,
        'status': 'waiting',
        'source': 'remote',
        'estimatedWaitMinutes': waitMinutes,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.set(publicQueueRef, {
        'queueNumber': queueNumber,
        'status': 'waiting',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.set(activeRef, {
        'shopId': shopId,
        'reservationId': reservationRef.id,
        'customerId': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
      tx.update(metaRef, {
        'sequence': queueNumber,
        'activeCount': activeCount + 1,
        'lastReservationId': reservationRef.id,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
    return {
      'reservationId': reservationRef.id,
      'queueNumber': queueNumber,
      'estimatedWaitMinutes': waitMinutes,
    };
  }

  static Future<void> createWalkInReservation({
    required String uid,
    required String shopId,
    required String customerName,
    required String customerPhone,
  }) async {
    final shopRef = _db.collection('shops').doc(shopId);
    final memberRef = shopRef.collection('members').doc(uid);
    final metaRef = shopRef.collection('meta').doc('queue');
    final reservationRef = shopRef.collection('reservations').doc();
    final publicQueueRef = shopRef.collection('publicQueue').doc(reservationRef.id);

    await _db.runTransaction((tx) async {
      final member = await tx.get(memberRef);
      final shop = await tx.get(shopRef);
      final meta = await tx.get(metaRef);
      if (!member.exists ||
          !['owner', 'staff'].contains(member.data()?['role'])) {
        throw StateError('هذه العملية متاحة لطاقم المحل فقط.');
      }
      if (!shop.exists || shop.data()?['status'] != 'open') {
        throw StateError('افتح المحل قبل إضافة زبون للطابور.');
      }
      if (!isShopSubscriptionActive(shop.data() ?? <String, dynamic>{})) {
        throw StateError('انتهت الفترة التجريبية أو الاشتراك. تواصل مع إدارة BARBERLY لتجديده.');
      }
      final state = meta.data() ?? <String, dynamic>{};
      final capacity = requireQueueInteger(
        shop.data()?['queueCapacity'],
        label: 'سعة الطابور',
        min: 1,
        max: 1000,
      );
      final activeCount = requireQueueInteger(
        state['activeCount'],
        label: 'عدد الأدوار النشطة',
        min: 0,
        max: capacity,
      );
      final sequence = requireQueueInteger(
        state['sequence'],
        label: 'تسلسل الطابور',
        min: 0,
        max: 9007199254740990,
      );
      final averageServiceMinutes = requireQueueInteger(
        shop.data()?['averageServiceMinutes'],
        label: 'متوسط مدة الخدمة',
        min: 5,
        max: 120,
      );
      if (activeCount >= capacity) {
        throw StateError('وصل الطابور إلى الحد الأقصى.');
      }
      final queueNumber = sequence + 1;
      tx.set(reservationRef, {
        'shopId': shopId,
        'customerId': null,
        'customerName': customerName.trim(),
        'customerPhone': customerPhone.trim(),
        'queueNumber': queueNumber,
        'status': 'waiting',
        'source': 'walk_in',
        'estimatedWaitMinutes': activeCount * averageServiceMinutes,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.set(publicQueueRef, {
        'queueNumber': queueNumber,
        'status': 'waiting',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.update(metaRef, {
        'sequence': queueNumber,
        'activeCount': activeCount + 1,
        'lastReservationId': reservationRef.id,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static bool _canTransition(String current, String next) {
    const allowed = {
      'waiting': ['called', 'cancelled', 'skipped'],
      'called': ['serving', 'cancelled', 'skipped'],
      'serving': ['completed'],
    };
    return allowed[current]?.contains(next) ?? false;
  }

  static Future<void> transitionReservation({
    required String uid,
    required String shopId,
    required String reservationId,
    required String nextStatus,
  }) async {
    final shopRef = _db.collection('shops').doc(shopId);
    final reservationRef =
        shopRef.collection('reservations').doc(reservationId);
    final memberRef = shopRef.collection('members').doc(uid);
    final metaRef = shopRef.collection('meta').doc('queue');
    final publicQueueRef = shopRef.collection('publicQueue').doc(reservationId);

    await _db.runTransaction((tx) async {
      final reservation = await tx.get(reservationRef);
      if (!reservation.exists) throw StateError('الحجز غير موجود.');
      final data = reservation.data()!;
      final customerCancel = data['customerId'] == uid &&
          nextStatus == 'cancelled';
      DocumentSnapshot<Map<String, dynamic>>? member;
      if (!customerCancel) member = await tx.get(memberRef);
      final currentStatus = data['status'] as String? ?? '';
      if (customerCancel) {
        if (currentStatus != 'waiting' && currentStatus != 'called') {
          throw StateError('لا يمكن إلغاء الدور بعد بدء الخدمة.');
        }
      } else {
        if (member == null ||
            !member.exists ||
            !['owner', 'staff'].contains(member.data()?['role'])) {
          throw StateError('ليست لديك صلاحية لتغيير هذا الدور.');
        }
        if (!_canTransition(currentStatus, nextStatus)) {
          throw StateError('انتقال الحالة غير مسموح.');
        }
      }
      final terminal =
          ['completed', 'cancelled', 'skipped'].contains(nextStatus);
      final meta = terminal ? await tx.get(metaRef) : null;
      final rawCustomerId = data['customerId'];
      if (rawCustomerId != null &&
          (rawCustomerId is! String || rawCustomerId.isEmpty)) {
        throw StateError('مرجع الزبون في الحجز غير صالح.');
      }
      final customerId = rawCustomerId as String?;
      final activeRef = customerId == null
          ? null
          : _db.collection('activeReservations').doc(customerId);
      final active = terminal && activeRef != null
          ? await tx.get(activeRef)
          : null;
      if (terminal) {
        tx.delete(publicQueueRef);
      } else {
        tx.set(publicQueueRef, {
          'queueNumber': data['queueNumber'],
          'status': nextStatus,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      tx.update(reservationRef, {
        'status': nextStatus,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': uid,
        if (nextStatus == 'called') 'calledAt': FieldValue.serverTimestamp(),
        if (nextStatus == 'serving') 'startedAt': FieldValue.serverTimestamp(),
        if (nextStatus == 'completed')
          'completedAt': FieldValue.serverTimestamp(),
      });
      if (terminal) {
        if (activeRef != null) {
          requireMatchingActiveReservation(
            exists: active?.exists == true,
            activeShopId: active?.data()?['shopId'],
            activeReservationId: active?.data()?['reservationId'],
            activeCustomerId: active?.data()?['customerId'],
            shopId: shopId,
            reservationId: reservationId,
            customerId: customerId!,
          );
          tx.delete(activeRef);
        }
        final count = requireQueueInteger(
          meta?.data()?['activeCount'],
          label: 'عدد الأدوار النشطة',
            min: 0,
          max: 1000,
        );
        tx.update(metaRef, {
          'activeCount': decrementActiveQueueCount(count),
          'lastTransitionReservationId': reservationId,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  /// Allows a customer to rate only their own completed reservation once.
  /// The review and shop aggregate are committed atomically under Firestore rules.
  static Future<void> submitRating({
    required String uid,
    required String shopId,
    required String reservationId,
    required int rating,
  }) async {
    if (rating < 1 || rating > 5) {
      throw StateError('التقييم يجب أن يكون بين نجمة واحدة وخمس نجوم.');
    }
    final shopRef = _db.collection('shops').doc(shopId);
    final reservationRef =
        shopRef.collection('reservations').doc(reservationId);
    final reviewRef = shopRef.collection('reviews').doc(reservationId);

    await _db.runTransaction((tx) async {
      final shop = await tx.get(shopRef);
      final reservation = await tx.get(reservationRef);
      final existingReview = await tx.get(reviewRef);
      if (!shop.exists || !reservation.exists) {
        throw StateError('المحل أو الحجز غير موجود.');
      }
      final reservationData = reservation.data()!;
      if (reservationData['customerId'] != uid ||
          reservationData['status'] != 'completed') {
        throw StateError('يمكنك تقييم خدمتك المكتملة فقط.');
      }
      if (existingReview.exists) {
        throw StateError('سبق لك تقييم هذه الخدمة.');
      }
      final shopData = shop.data()!;
      final rawCount = shopData['ratingCount'] ?? 0;
      final rawTotal = shopData['ratingTotal'] ?? 0;
      if (rawCount is! int || rawTotal is! int || rawCount < 0 || rawTotal < 0) {
        throw StateError('ملخص التقييمات غير صالح. تواصل مع الدعم.');
      }
      tx.set(reviewRef, {
        'reservationId': reservationId,
        'customerId': uid,
        'rating': rating,
        'createdAt': FieldValue.serverTimestamp(),
      });
      tx.update(shopRef, {
        'ratingCount': rawCount + 1,
        'ratingTotal': rawTotal + rating,
        'lastRatedReservationId': reservationId,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<void> setAverageServiceMinutes({
    required String uid,
    required String shopId,
    required int minutes,
  }) async {
    if (minutes < 5 || minutes > 120) {
      throw StateError('مدة الحلاقة يجب أن تكون بين 5 و120 دقيقة.');
    }
    final shopRef = _db.collection('shops').doc(shopId);
    final memberRef = shopRef.collection('members').doc(uid);
    await _db.runTransaction((tx) async {
      final member = await tx.get(memberRef);
      final shop = await tx.get(shopRef);
      if (!member.exists || !['owner', 'staff'].contains(member.data()?['role'])) {
        throw StateError('هذه العملية متاحة لطاقم المحل فقط.');
      }
      if (!shop.exists) throw StateError('المحل غير موجود.');
      tx.update(shopRef, {
        'averageServiceMinutes': minutes,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': uid,
      });
    });
  }

  static Future<void> setShopStatus({
    required String uid,
    required String shopId,
    required String status,
  }) async {
    final shopRef = _db.collection('shops').doc(shopId);
    final memberRef = shopRef.collection('members').doc(uid);
    await _db.runTransaction((tx) async {
      final member = await tx.get(memberRef);
      final shop = await tx.get(shopRef);
      if (!member.exists ||
          !['owner', 'staff'].contains(member.data()?['role'])) {
        throw StateError('هذه العملية متاحة لطاقم المحل فقط.');
      }
      if (!shop.exists) throw StateError('المحل غير موجود.');
      tx.update(shopRef, {
        'status': status,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': uid,
      });
    });
  }
}
