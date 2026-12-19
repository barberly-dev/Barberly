import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:barberly_core/barberly_core.dart';

void main() {
  group('completed reservation ordering', () {
    test('sorts by completion time rather than reservation creation time', () {
      final records = [
        {
          'id': 'created-first-finished-last',
          'status': 'completed',
          'createdAt': DateTime(2026, 12, 10, 9),
          'completedAt': DateTime(2026, 12, 10, 12),
        },
        {
          'id': 'created-later-finished-first',
          'status': 'completed',
          'createdAt': DateTime(2026, 12, 10, 10),
          'completedAt': DateTime(2026, 12, 10, 11),
        },
        {
          'id': 'still-waiting',
          'status': 'waiting',
          'createdAt': DateTime(2026, 12, 10, 13),
        },
      ];

      final sorted = sortCompletedReservationRecords(records);

      expect(
        sorted.map((record) => record['id']).toList(),
        ['created-first-finished-last', 'created-later-finished-first'],
      );
    });

    test('supports Firestore Timestamp completion values', () {
      final records = [
        {
          'id': 'older',
          'status': 'completed',
          'createdAt': Timestamp.fromDate(DateTime(2026, 12, 10, 9)),
          'completedAt': Timestamp.fromDate(DateTime(2026, 12, 10, 11)),
        },
        {
          'id': 'newer',
          'status': 'completed',
          'createdAt': Timestamp.fromDate(DateTime(2026, 12, 10, 8)),
          'completedAt': Timestamp.fromDate(DateTime(2026, 12, 10, 12)),
        },
      ];

      final sorted = sortCompletedReservationRecords(records);

      expect(sorted.map((record) => record['id']).toList(), ['newer', 'older']);
    });

    test('falls back to createdAt for older completed records', () {
      final records = [
        {
          'id': 'older',
          'status': 'completed',
          'createdAt': DateTime(2026, 12, 10, 9),
        },
        {
          'id': 'newer',
          'status': 'completed',
          'createdAt': DateTime(2026, 12, 10, 10),
        },
      ];

      final sorted = sortCompletedReservationRecords(records);

      expect(sorted.map((record) => record['id']).toList(), ['newer', 'older']);
    });
  });
}
