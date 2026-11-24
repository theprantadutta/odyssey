import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../../core/services/logger_service.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/storage_service.dart';
import '../data/models/trip_model.dart';
import 'trip_reminder_plan.dart';

/// Schedules "your trip starts tomorrow / today" reminders on the device, for
/// guests only.
///
/// Signed-in users get the same reminders as server pushes
/// (NotificationJobs.SendTripReminders), so scheduling them locally too would
/// show everything twice. Guests have no account and no registered device, so
/// the server cannot reach them at all; this fills that gap.
///
/// Every entry point swallows its own failures. A reminder is a nicety, and
/// none of these calls may break creating, editing or deleting a trip.
class TripReminderScheduler {
  static final TripReminderScheduler _instance = TripReminderScheduler._();
  factory TripReminderScheduler() => _instance;
  TripReminderScheduler._();

  /// Told the analytics type of each reminder newly scheduled. Set by the
  /// auth notifier, which has the analytics provider; this class has no Ref.
  ///
  /// A reminder that was already pending and is only being replaced (an edit,
  /// the cold-start resync) is not reported again, so the count means
  /// "reminders set up", not "app launches".
  void Function(String type)? onScheduled;

  bool _timeZoneReady = false;

  /// Brings each of [trip]'s reminders in line with its current dates and
  /// title: replaces the ones still ahead, cancels the rest.
  Future<void> syncTrip(TripModel trip) async {
    try {
      if (!await _isGuest()) return;
      await _schedule(trip, await _pendingIds());
    } catch (e) {
      AppLogger.error('Could not schedule reminders for trip ${trip.id}', e);
    }
  }

  /// Cancels both reminders of a deleted trip.
  Future<void> cancelTrip(String tripId) async {
    try {
      await _cancelTrip(tripId);
    } catch (e) {
      AppLogger.error('Could not cancel reminders for trip $tripId', e);
    }
  }

  /// Rebuilds every guest reminder from [trips]: cancels all of ours, then
  /// schedules what is still ahead.
  ///
  /// For a cold start. Covers a reboot on a device that dropped its alarms, an
  /// update, and anything that changed the trips without going through the
  /// repository. Not a guest: cancels and stops.
  Future<void> resync(List<TripModel> trips) async {
    try {
      final pending = await _pendingIds();
      await cancelAll();
      if (!await _isGuest()) return;
      for (final trip in trips) {
        await _schedule(trip, pending);
      }
    } catch (e) {
      AppLogger.error('Could not resync trip reminders', e);
    }
  }

  /// Cancels every trip reminder this device scheduled. For sign-in: from then
  /// on the server sends them.
  Future<void> cancelAll() async {
    try {
      final pending = await NotificationService().pendingLocalNotifications();
      for (final entry in pending.entries) {
        final data = entry.value;
        if (data['type'] == TripReminderPlan.payloadType &&
            TripReminderPlan.isLocal(data)) {
          await NotificationService().cancelLocalNotification(entry.key);
        }
      }
    } catch (e) {
      AppLogger.error('Could not cancel local trip reminders', e);
    }
  }

  Future<Set<int>> _pendingIds() async =>
      (await NotificationService().pendingLocalNotifications()).keys.toSet();

  Future<bool> _isGuest() async {
    final storage = StorageService();
    return await storage.isGuestMode() && !await storage.isAuthenticated();
  }

  Future<void> _cancelTrip(String tripId) async {
    for (final kind in TripReminderKind.values) {
      await NotificationService()
          .cancelLocalNotification(TripReminderPlan.notificationId(tripId, kind));
    }
  }

  Future<void> _schedule(TripModel trip, Set<int> previouslyPending) async {
    // Cancel first: a reminder whose time moved into the past, or a trip that
    // is no longer planned, must not keep its old one.
    await _cancelTrip(trip.id);

    if (!await _ensureTimeZone()) return;

    final now = tz.TZDateTime.now(tz.local);
    final reminders = TripReminderPlan.forTrip(
      tripId: trip.id,
      title: trip.title,
      startDate: trip.startDate,
      status: trip.status,
      now: DateTime(now.year, now.month, now.day, now.hour, now.minute,
          now.second),
    );

    for (final reminder in reminders) {
      final at = reminder.fireAt;
      final when = tz.TZDateTime(tz.local, at.year, at.month, at.day, at.hour);
      // The plan compared wall-clock times; this is the zoned check, which
      // also catches a DST gap pushing the time backwards.
      if (!when.isAfter(now)) continue;

      await NotificationService().scheduleLocalNotification(
        id: reminder.id,
        title: reminder.title,
        body: reminder.body,
        scheduledDate: when,
        data: reminder.payload,
      );
      if (!previouslyPending.contains(reminder.id)) {
        onScheduled?.call(reminder.kind.analyticsType);
      }
      AppLogger.info(
        'Scheduled ${reminder.kind.analyticsType} reminder for trip '
        '${trip.id} at $when',
      );
    }
  }

  /// Loads the zone database and sets the device's zone, once.
  ///
  /// Returns false when the zone cannot be determined. Scheduling against UTC
  /// instead would put "starts today" at 8:00 UTC - the previous evening in
  /// the Americas - so nothing is scheduled rather than something wrong.
  Future<bool> _ensureTimeZone() async {
    if (_timeZoneReady) return true;
    try {
      tz_data.initializeTimeZones();
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
      _timeZoneReady = true;
      return true;
    } catch (e) {
      AppLogger.error('Could not determine the device time zone', e);
      return false;
    }
  }
}
