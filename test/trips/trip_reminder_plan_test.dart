import 'package:flutter_test/flutter_test.dart';
import 'package:odyssey/src/features/trips/application/trip_reminder_plan.dart';

void main() {
  List<PlannedTripReminder> plan({
    String startDate = '2026-12-10',
    String status = 'planned',
    required DateTime now,
    String tripId = 'trip-1',
    String title = 'Lisbon',
  }) =>
      TripReminderPlan.forTrip(
        tripId: tripId,
        title: title,
        startDate: startDate,
        status: status,
        now: now,
      );

  group('TripReminderPlan.forTrip', () {
    test('schedules both reminders at the backend hours when both are ahead',
        () {
      final reminders = plan(now: DateTime(2026, 12, 1, 12));

      expect(reminders.map((r) => r.kind), [
        TripReminderKind.startsTomorrow,
        TripReminderKind.startsToday,
      ]);
      expect(reminders[0].fireAt, DateTime(2026, 12, 9, 9));
      expect(reminders[1].fireAt, DateTime(2026, 12, 10, 8));
    });

    test('uses the backend wording', () {
      final reminders = plan(now: DateTime(2026, 12, 1));

      expect(reminders[0].title, 'Trip Starting Tomorrow!');
      expect(reminders[0].body,
          'Your trip "Lisbon" starts tomorrow. Are you ready?');
      expect(reminders[1].title, 'Your Trip Starts Today!');
      expect(reminders[1].body, 'Have an amazing time on "Lisbon"!');
    });

    test('payload routes like the server push and is marked local', () {
      final reminders = plan(now: DateTime(2026, 12, 1));

      expect(reminders[0].payload, {
        'type': 'trip_reminder',
        'trip_id': 'trip-1',
        'days_until_start': '1',
        'source': 'local',
      });
      expect(reminders[1].payload['days_until_start'], '0');
      expect(TripReminderPlan.isLocal(reminders[0].payload), isTrue);
      expect(
        TripReminderPlan.isLocal({'type': 'trip_reminder', 'trip_id': 'x'}),
        isFalse,
      );
    });

    test('skips the day-before reminder once its time has passed', () {
      final reminders = plan(now: DateTime(2026, 12, 9, 9, 0, 1));

      expect(reminders.map((r) => r.kind), [TripReminderKind.startsToday]);
    });

    test('a reminder due exactly now counts as passed', () {
      expect(
        plan(now: DateTime(2026, 12, 9, 9)).map((r) => r.kind),
        [TripReminderKind.startsToday],
      );
      expect(plan(now: DateTime(2026, 12, 10, 8)), isEmpty);
    });

    test('a trip created the evening before still gets the morning one', () {
      final reminders = plan(now: DateTime(2026, 12, 9, 21));

      expect(reminders.single.kind, TripReminderKind.startsToday);
      expect(reminders.single.fireAt, DateTime(2026, 12, 10, 8));
    });

    test('nothing for a trip that has started or is in the past', () {
      expect(plan(now: DateTime(2026, 12, 10, 9)), isEmpty);
      expect(plan(now: DateTime(2027, 1, 1)), isEmpty);
    });

    test('only planned trips are reminded, like the backend', () {
      for (final status in ['ongoing', 'completed', 'cancelled', '']) {
        expect(plan(status: status, now: DateTime(2026, 12, 1)), isEmpty,
            reason: status);
      }
    });

    test('day before crosses month and year boundaries', () {
      final reminders =
          plan(startDate: '2027-01-01', now: DateTime(2026, 12, 1));

      expect(reminders[0].fireAt, DateTime(2026, 12, 31, 9));
      expect(reminders[1].fireAt, DateTime(2027, 1, 1, 8));
    });

    test('a start date with a time part keeps its calendar date', () {
      final reminders =
          plan(startDate: '2026-12-10T00:00:00Z', now: DateTime(2026, 12, 1));

      expect(reminders[1].fireAt, DateTime(2026, 12, 10, 8));
    });

    test('an unreadable start date schedules nothing', () {
      expect(plan(startDate: '', now: DateTime(2026, 12, 1)), isEmpty);
      expect(plan(startDate: 'soon', now: DateTime(2026, 12, 1)), isEmpty);
      expect(plan(startDate: '2026-13-01', now: DateTime(2026, 12, 1)),
          isEmpty);
    });
  });

  group('TripReminderPlan.notificationId', () {
    test('is stable for a trip and differs between its two reminders', () {
      const id = '3f2b6c1e-9a4d-4e57-8c2b-1d0e5f6a7b8c';
      final tomorrow =
          TripReminderPlan.notificationId(id, TripReminderKind.startsTomorrow);
      final today =
          TripReminderPlan.notificationId(id, TripReminderKind.startsToday);

      expect(
        TripReminderPlan.notificationId(id, TripReminderKind.startsTomorrow),
        tomorrow,
      );
      expect(today, isNot(tomorrow));
    });

    test('fits a positive 32-bit int, clear of the foreground-push ids', () {
      for (var i = 0; i < 500; i++) {
        for (final kind in TripReminderKind.values) {
          final id = TripReminderPlan.notificationId('trip-$i-uuid', kind);
          expect(id, greaterThanOrEqualTo(100000));
          expect(id, lessThanOrEqualTo(0x7fffffff));
        }
      }
    });

    test('different trips get different ids', () {
      final ids = {
        for (var i = 0; i < 1000; i++)
          TripReminderPlan.notificationId(
              'trip-$i', TripReminderKind.startsTomorrow),
      };
      expect(ids.length, 1000);
    });

    test('plan uses the derived ids', () {
      final reminders = plan(now: DateTime(2026, 12, 1));
      expect(reminders[0].id,
          TripReminderPlan.notificationId('trip-1', TripReminderKind.startsTomorrow));
      expect(reminders[1].id,
          TripReminderPlan.notificationId('trip-1', TripReminderKind.startsToday));
    });
  });
}
