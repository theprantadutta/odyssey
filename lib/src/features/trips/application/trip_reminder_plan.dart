/// Which "your trip starts soon" reminders a trip should have on this device.
///
/// The device-side twin of the backend's trip reminder job
/// (odyssey-backend, `NotificationJobs.SendTripReminders`). That job only
/// reaches signed-in users with a registered device; guests get these instead,
/// scheduled locally. Hours, wording and payload are kept the same so the two
/// read as one feature, and a tap on either opens the trip the same way.
///
/// Pure on purpose: no plugin, no time zone database, no storage. Times are
/// wall-clock local [DateTime]s; the scheduler turns them into zoned ones.
library;

/// The two reminders, in the backend's terms.
enum TripReminderKind {
  /// The day before, at [TripReminderPlan.tomorrowHour].
  startsTomorrow(daysUntilStart: 1, analyticsType: 'starts_tomorrow'),

  /// The morning of, at [TripReminderPlan.todayHour].
  startsToday(daysUntilStart: 0, analyticsType: 'starts_today');

  const TripReminderKind({
    required this.daysUntilStart,
    required this.analyticsType,
  });

  /// Matches the backend's `days_until_start` data field.
  final int daysUntilStart;

  /// The `type` reported by `trackLocalReminderScheduled`.
  final String analyticsType;
}

/// One reminder to schedule.
class PlannedTripReminder {
  const PlannedTripReminder({
    required this.id,
    required this.kind,
    required this.fireAt,
    required this.title,
    required this.body,
    required this.payload,
  });

  /// Stable notification id, derived from the trip id and [kind].
  final int id;
  final TripReminderKind kind;

  /// Wall-clock local time to show it at.
  final DateTime fireAt;
  final String title;
  final String body;

  /// Same keys the backend sends, plus [TripReminderPlan.localSourceKey].
  final Map<String, String> payload;
}

abstract final class TripReminderPlan {
  /// Local hour for "your trip starts tomorrow" (backend: TomorrowReminderHour).
  static const int tomorrowHour = 9;

  /// Local hour for "your trip starts today" (backend: TodayReminderHour).
  static const int todayHour = 8;

  /// The backend's `NotificationType.TripReminder`; routes a tap to the trip.
  static const String payloadType = 'trip_reminder';

  /// Marks a payload as scheduled on the device rather than pushed. The server
  /// never sends this key.
  static const String localSourceKey = 'source';
  static const String localSourceValue = 'local';

  /// The backend only reminds about trips that are still being planned.
  static const String remindableStatus = 'planned';

  /// Whether a tapped notification's data came from a local reminder.
  static bool isLocal(Map<String, dynamic> data) =>
      data[localSourceKey] == localSourceValue;

  /// The reminders still worth scheduling for a trip, given the time now.
  ///
  /// Empty for a trip that is not `planned`, whose start date cannot be read,
  /// or whose reminder times have already passed. A reminder exactly at [now]
  /// counts as passed: scheduling it would show it late, if at all.
  static List<PlannedTripReminder> forTrip({
    required String tripId,
    required String title,
    required String startDate,
    required String status,
    required DateTime now,
  }) {
    if (status != remindableStatus) return const [];

    final start = parseStartDate(startDate);
    if (start == null) return const [];

    final reminders = <PlannedTripReminder>[];
    for (final kind in TripReminderKind.values) {
      final day = DateTime(start.year, start.month, start.day - kind.daysUntilStart);
      final hour =
          kind == TripReminderKind.startsTomorrow ? tomorrowHour : todayHour;
      final fireAt = DateTime(day.year, day.month, day.day, hour);
      if (!fireAt.isAfter(now)) continue;

      reminders.add(PlannedTripReminder(
        id: notificationId(tripId, kind),
        kind: kind,
        fireAt: fireAt,
        title: titleFor(kind),
        body: bodyFor(kind, title),
        payload: {
          'type': payloadType,
          'trip_id': tripId,
          'days_until_start': '${kind.daysUntilStart}',
          localSourceKey: localSourceValue,
        },
      ));
    }
    return reminders;
  }

  /// Same text as the backend job.
  static String titleFor(TripReminderKind kind) => switch (kind) {
        TripReminderKind.startsTomorrow => 'Trip Starting Tomorrow!',
        TripReminderKind.startsToday => 'Your Trip Starts Today!',
      };

  static String bodyFor(TripReminderKind kind, String tripTitle) =>
      switch (kind) {
        TripReminderKind.startsTomorrow =>
          'Your trip "$tripTitle" starts tomorrow. Are you ready?',
        TripReminderKind.startsToday => 'Have an amazing time on "$tripTitle"!',
      };

  /// The calendar date a trip starts on, ignoring any time part.
  ///
  /// Start dates are stored as `yyyy-MM-dd`, but a server-shaped value with a
  /// time (`2026-12-01T00:00:00Z`) must not shift a day by being converted to
  /// local time, so only the date digits are used.
  static DateTime? parseStartDate(String value) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(value.trim());
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    return DateTime(year, month, day);
  }

  /// Ids reserved for trip reminders start here, clear of the ids the
  /// foreground-push path uses (milliseconds modulo 100000).
  static const int _idBase = 100000000;
  static const int _idSlots = 1000000000;

  /// A stable, positive 32-bit notification id for a trip's reminder.
  ///
  /// FNV-1a over the trip id: `String.hashCode` is not guaranteed stable
  /// across runs, and the id has to survive restarts so a reschedule replaces
  /// the earlier one and a delete can cancel it.
  static int notificationId(String tripId, TripReminderKind kind) {
    var hash = 0x811c9dc5;
    for (final unit in tripId.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return _idBase + (hash % _idSlots) * 2 + kind.index;
  }
}
