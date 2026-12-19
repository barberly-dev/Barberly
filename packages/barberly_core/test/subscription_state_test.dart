import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:barberly_core/spark_backend.dart';

void main() {
  group('shop subscription activation', () {
    final now = DateTime(2026, 12, 19, 15, 0);

    test('a new shop with an immediate trial end is inactive by default', () {
      final shop = {
        'subscriptionStatus': 'trial',
        'plan': 'free',
        'trialStartedAt': Timestamp.fromDate(now),
        'trialEndsAt': Timestamp.fromDate(now),
      };

      expect(isShopSubscriptionActive(shop, now: now), isFalse);
      expect(
        isShopSubscriptionActive(
          shop,
          now: now.add(const Duration(milliseconds: 1)),
        ),
        isFalse,
      );
    });

    test('an owner-granted future trial is active', () {
      final shop = {
        'subscriptionStatus': 'trial',
        'plan': 'free',
        'trialStartedAt': Timestamp.fromDate(now),
        'trialEndsAt': Timestamp.fromDate(now.add(const Duration(days: 7))),
      };

      expect(isShopSubscriptionActive(shop, now: now), isTrue);
    });

    test('legacy trial records retain the 14-day fallback', () {
      final shop = {
        'subscriptionStatus': 'trial',
        'plan': 'free',
        'trialStartedAt': Timestamp.fromDate(now),
      };

      expect(
        isShopSubscriptionActive(
          shop,
          now: now.add(const Duration(days: 13)),
        ),
        isTrue,
      );
      expect(
        isShopSubscriptionActive(
          shop,
          now: now.add(const Duration(days: 14)),
        ),
        isFalse,
      );
    });
  });
}
