import 'package:barberly_core/spark_backend.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isShopSubscriptionActive', () {
    final now = DateTime.utc(2026, 12, 7, 12);
    test('accepts a server-started trial before its 14-day expiry', () {
      final startedAt = Timestamp.fromDate(now.subtract(const Duration(days: 13)));
      expect(
        isShopSubscriptionActive({
          'subscriptionStatus': 'trial',
          'plan': 'free',
          'trialStartedAt': startedAt,
        }, now: now),
        isTrue,
      );
    });

    test('rejects a server-started trial at and after its exact 14-day expiry', () {
      final startedAt = Timestamp.fromDate(now.subtract(const Duration(days: 14)));
      expect(
        isShopSubscriptionActive({
          'subscriptionStatus': 'trial',
          'plan': 'free',
          'trialStartedAt': startedAt,
        }, now: now),
        isFalse,
      );
    });

    test('honors an explicit owner-managed trial end date', () {
      expect(
        isShopSubscriptionActive({
          'subscriptionStatus': 'trial',
          'trialStartedAt': Timestamp.fromDate(now.subtract(const Duration(days: 30))),
          'trialEndsAt': Timestamp.fromDate(now.add(const Duration(days: 2))),
        }, now: now),
        isTrue,
      );
    });

    test('requires an unexpired end date for paid active subscriptions', () {
      expect(isShopSubscriptionActive({
        'subscriptionStatus': 'active',
        'plan': 'monthly',
        'subscriptionEndsAt': Timestamp.fromDate(now.add(const Duration(days: 1))),
      }, now: now), isTrue);
      expect(isShopSubscriptionActive({
        'subscriptionStatus': 'active',
        'plan': 'yearly',
        'subscriptionEndsAt': Timestamp.fromDate(now.subtract(const Duration(seconds: 1))),
      }, now: now), isFalse);
    });

    test('rejects permanent free access and requires paid plans with an expiry', () {
      expect(isShopSubscriptionActive({'subscriptionStatus': 'free'}, now: now), isFalse);
      expect(isShopSubscriptionActive({
        'subscriptionStatus': 'active',
        'plan': 'free',
        'subscriptionEndsAt': Timestamp.fromDate(now.add(const Duration(days: 30))),
      }, now: now), isFalse);
      expect(isShopSubscriptionActive({'subscriptionStatus': 'expired'}, now: now), isFalse);
      expect(isShopSubscriptionActive({}, now: now), isFalse);
    });
  });

  group('requireMatchingActiveReservation', () {
    const shopId = 'shop-a';
    const reservationId = 'reservation-a';
    const customerId = 'customer-a';

    test('accepts only the exact active reservation reference', () {
      expect(
        () => requireMatchingActiveReservation(
          exists: true,
          activeShopId: shopId,
          activeReservationId: reservationId,
          activeCustomerId: customerId,
          shopId: shopId,
          reservationId: reservationId,
          customerId: customerId,
        ),
        returnsNormally,
      );
    });

    test('rejects a missing or mismatched active reservation reference', () {
      for (final state in [
        (false, shopId, reservationId, customerId),
        (true, 'another-shop', reservationId, customerId),
        (true, shopId, 'another-reservation', customerId),
        (true, shopId, reservationId, 'another-customer'),
      ]) {
        expect(
          () => requireMatchingActiveReservation(
            exists: state.$1,
            activeShopId: state.$2,
            activeReservationId: state.$3,
            activeCustomerId: state.$4,
            shopId: shopId,
            reservationId: reservationId,
            customerId: customerId,
          ),
          throwsA(isA<StateError>()),
        );
      }
    });
  });

  group('decrementActiveQueueCount', () {
    test('decrements a positive queue count', () {
      expect(decrementActiveQueueCount(1), 0);
      expect(decrementActiveQueueCount(4), 3);
    });

    test('rejects zero and negative queue counts', () {
      expect(
        () => decrementActiveQueueCount(0),
        throwsA(isA<StateError>()),
      );
      expect(
        () => decrementActiveQueueCount(-1),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('requireQueueInteger', () {
    test('accepts valid integer queue values', () {
      expect(
        requireQueueInteger(
          0,
          label: 'sequence',
          min: 0,
          max: 25,
        ),
        0,
      );
      expect(
        requireQueueInteger(
          25,
          label: 'capacity',
          min: 1,
          max: 1000,
        ),
        25,
      );
    });

    test('rejects null, negative, fractional, non-integer and over-capacity values', () {
      for (final value in <Object?>[null, -1, 0.5, '1', 26]) {
        expect(
          () => requireQueueInteger(
            value,
            label: 'activeCount',
            min: 0,
            max: 25,
          ),
          throwsA(isA<StateError>()),
        );
      }
    });
  });

  group('countQueueEntriesAhead', () {
    test('counts the complete queue when more than 100 customers are ahead', () {
      final entries = List.generate(
        125,
        (index) => <String, dynamic>{
          'queueNumber': index + 1,
          'status': 'waiting',
        },
      );

      expect(countQueueEntriesAhead(entries, 126), 125);
    });

    test('counts only earlier active entries with valid integer numbers', () {
      final entries = <Map<String, dynamic>>[
        {'queueNumber': 1, 'status': 'waiting'},
        {'queueNumber': 2, 'status': 'called'},
        {'queueNumber': 3, 'status': 'serving'},
        {'queueNumber': 4, 'status': 'completed'},
        {'queueNumber': 0, 'status': 'waiting'},
        {'queueNumber': 5, 'status': 'waiting'},
        {'queueNumber': '6', 'status': 'waiting'},
      ];

      expect(countQueueEntriesAhead(entries, 5), 3);
    });
  });
}
