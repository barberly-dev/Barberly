import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Local, Spark-compatible alerts for live queue events.
///
/// These listeners run while the corresponding app process is active. True
/// push delivery while the app is backgrounded or terminated requires a
/// trusted server sender (for example FCM + Cloud Functions).
class BarberlyNotificationService {
  BarberlyNotificationService._();

  static final BarberlyNotificationService instance =
      BarberlyNotificationService._();

  static const _bookingChannel = 'barberly_new_bookings';
  static const _callChannel = 'barberly_customer_calls';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  String? _barberShopId;
  String? _customerReservationKey;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _barberQueueSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _customerReservationSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _platformAnnouncementSubscription;
  String? _platformAnnouncementAudience;
  final Map<int, Future<void> Function(String announcementId, String audience)>
      _announcementHandlers = {};
  int _nextAnnouncementHandlerId = 0;
  String? _pendingAnnouncementPayload;
  Future<void>? _initializing;

  int registerAnnouncementOpenedHandler(
    Future<void> Function(String announcementId, String audience) handler,
  ) {
    final id = ++_nextAnnouncementHandlerId;
    _announcementHandlers[id] = handler;
    final payload = _pendingAnnouncementPayload;
    if (payload != null) {
      _pendingAnnouncementPayload = null;
      _dispatchAnnouncementPayload(payload);
    }
    return id;
  }

  void unregisterAnnouncementOpenedHandler(int id) {
    _announcementHandlers.remove(id);
  }

  Future<void> initialize() async {
    if (_initialized) return;
    if (_initializing != null) {
      await _initializing;
      return;
    }
    final initialization = _initializePlugin();
    _initializing = initialization;
    try {
      await initialization;
    } finally {
      _initializing = null;
    }
  }

  Future<void> _initializePlugin() async {
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) {
        _dispatchAnnouncementPayload(response.payload);
      },
    );

    final launchDetails = await _plugin.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp == true) {
      _dispatchAnnouncementPayload(
        launchDetails?.notificationResponse?.payload,
      );
    }

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    _initialized = true;
  }

  void _dispatchAnnouncementPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    final parts = payload.split('|');
    if (parts.length != 3 || parts.first != 'platform-announcement') return;
    final handler = _announcementHandlers.isEmpty
        ? null
        : _announcementHandlers.values.last;
    if (handler == null) {
      _pendingAnnouncementPayload = payload;
      return;
    }
    unawaited(handler(parts[1], parts[2]));
  }

  Future<void> watchBarberBookings(String shopId) async {
    await initialize();
    if (_barberShopId == shopId && _barberQueueSubscription != null) return;
    await _barberQueueSubscription?.cancel();
    _barberShopId = shopId;
    var firstSnapshot = true;

    final query = FirebaseFirestore.instance
        .collection('shops')
        .doc(shopId)
        .collection('reservations')
        .where('status', whereIn: const ['waiting', 'called', 'serving']);

    _barberQueueSubscription = query.snapshots().listen((snapshot) {
      if (firstSnapshot) {
        firstSnapshot = false;
        return;
      }
      for (final change in snapshot.docChanges) {
        if (change.type != DocumentChangeType.added) continue;
        final data = change.doc.data() ?? <String, dynamic>{};
        if (data['source'] == 'walk_in') continue;
        final number = data['queueNumber'] ?? '—';
        final customer = (data['customerName'] as String?)?.trim();
        unawaited(_show(
          id: _notificationId(),
          title: 'حجز جديد في BARBERLY',
          body: customer == null || customer.isEmpty
              ? 'الزبون حجز الدور رقم $number'
              : '$customer حجز الدور رقم $number',
          channelId: _bookingChannel,
          channelName: 'الحجوزات الجديدة',
          channelDescription: 'تنبيه الحلاق عند وصول حجز جديد من زبون',
          importance: Importance.high,
          priority: Priority.high,
        ));
      }
    });
  }

  Future<void> watchCustomerReservation({
    required String uid,
    required String shopId,
    required String reservationId,
  }) async {
    await initialize();
    final key = '$uid/$shopId/$reservationId';
    if (_customerReservationKey == key &&
        _customerReservationSubscription != null) {
      return;
    }
    await _customerReservationSubscription?.cancel();
    _customerReservationKey = key;
    var previousStatus = '';

    _customerReservationSubscription = FirebaseFirestore.instance
        .collection('shops')
        .doc(shopId)
        .collection('reservations')
        .doc(reservationId)
        .snapshots()
        .listen((snapshot) {
      if (!snapshot.exists) return;
      final data = snapshot.data() ?? {};
      final status = data['status'] as String? ?? 'waiting';
      if (previousStatus.isEmpty) {
        previousStatus = status;
        return;
      }
      if (status == previousStatus) return;
      previousStatus = status;

      final number = data['queueNumber'] ?? '—';
      if (status == 'called') {
        unawaited(_show(
          id: _notificationId(),
          title: 'حان دورك! ✂️',
          body: 'الحلاق يناديك الآن. دورك رقم $number، تفضل إلى الكرسي.',
          channelId: _callChannel,
          channelName: 'نداء الحلاق',
          channelDescription: 'رنين مميز عندما يناديك الحلاق',
          importance: Importance.max,
          priority: Priority.max,
          sound: const RawResourceAndroidNotificationSound('barber_call'),
          vibrationPattern: Int64List.fromList(
              const [0, 350, 180, 350, 180, 650]),
        ));
      } else if (status == 'serving') {
        unawaited(_show(
          id: _notificationId(),
          title: 'بدأت خدمتك',
          body: 'الحلاق بدأ خدمتك. نتمنى لك حلاقة موفقة!',
          channelId: _bookingChannel,
          channelName: 'تحديثات الدور',
          channelDescription: 'تحديثات حالة الحجز',
          importance: Importance.high,
          priority: Priority.high,
        ));
      } else if (status == 'completed') {
        unawaited(_show(
          id: _notificationId(),
          title: 'شكراً لزيارتك 💈',
          body: 'اكتملت خدمتك. ننتظرك مرة أخرى في BARBERLY.',
          channelId: _bookingChannel,
          channelName: 'تحديثات الدور',
          channelDescription: 'تحديثات حالة الحجز',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ));
      }
    });
  }

  Future<void> watchPlatformAnnouncements({required String audience}) async {
    if (audience != 'barbers' && audience != 'customers') {
      throw ArgumentError.value(audience, 'audience');
    }
    await initialize();
    if (_platformAnnouncementAudience == audience &&
        _platformAnnouncementSubscription != null) return;
    await _platformAnnouncementSubscription?.cancel();
    _platformAnnouncementAudience = audience;
    var firstSnapshot = true;
    final query = FirebaseFirestore.instance
        .collection('platformAnnouncements')
        .where('audience', whereIn: [audience, 'all'])
        .limit(30);
    _platformAnnouncementSubscription = query.snapshots().listen((snapshot) {
      if (firstSnapshot) {
        firstSnapshot = false;
        return;
      }
      for (final change in snapshot.docChanges) {
        if (change.type != DocumentChangeType.added) continue;
        final data = change.doc.data() ?? <String, dynamic>{};
        if (data['active'] != true) continue;
        final title = (data['title'] as String? ?? 'إعلان جديد من BARBERLY').trim();
        final body = (data['body'] as String? ?? '').trim();
        if (title.isEmpty || body.isEmpty) continue;
        unawaited(_show(
          id: _notificationId(),
          title: title,
          body: body,
          channelId: 'barberly_platform_news',
          channelName: 'إعلانات BARBERLY',
          channelDescription: 'إعلانات وتنبيهات المنصة من الإدارة',
          importance: Importance.high,
          priority: Priority.high,
          payload: 'platform-announcement|${change.doc.id}|$audience',
        ));
      }
    }, onError: (_) {
      // Announcement delivery must never interrupt booking or queue flows.
    });
  }

  Future<void> stopPlatformAnnouncementWatch() async {
    await _platformAnnouncementSubscription?.cancel();
    _platformAnnouncementSubscription = null;
    _platformAnnouncementAudience = null;
  }

  Future<void> stopCustomerReservationWatch() async {
    await _customerReservationSubscription?.cancel();
    _customerReservationSubscription = null;
    _customerReservationKey = null;
  }

  Future<void> stopBarberWatch() async {
    await _barberQueueSubscription?.cancel();
    _barberQueueSubscription = null;
    _barberShopId = null;
  }

  Future<void> _show({
    required int id,
    required String title,
    required String body,
    required String channelId,
    required String channelName,
    required String channelDescription,
    required Importance importance,
    required Priority priority,
    AndroidNotificationSound? sound,
    Int64List? vibrationPattern,
    String? payload,
  }) async {
    try {
      await initialize();
      await _plugin.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelName,
            channelDescription: channelDescription,
            importance: importance,
            priority: priority,
            sound: sound,
            playSound: true,
            enableVibration: true,
            vibrationPattern: vibrationPattern,
            category: AndroidNotificationCategory.message,
          ),
        ),
        payload: payload,
      );
    } catch (_) {
      // Notification permission or channel restrictions must never break
      // booking and queue operations.
    }
  }

  int _notificationId() =>
      DateTime.now().microsecondsSinceEpoch.remainder(2147483647);
}
