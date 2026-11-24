import 'dart:async';

import 'package:in_app_review/in_app_review.dart';

import 'analytics_service.dart';
import 'logger_service.dart';
import 'startup_prompt_queue.dart';
import 'storage_service.dart';

// ------------------------------------------------------------------
// Decision
// ------------------------------------------------------------------

/// Trips the person has made that, on their own, earn the ask.
const int kReviewMinTripsCreated = 2;

/// The slower path: one trip, plus enough returns over enough days to show the
/// app has stuck.
const int kReviewSingleTripMinTrips = 1;
const int kReviewSingleTripMinLaunches = 4;
const Duration kReviewSingleTripMinAge = Duration(days: 3);

/// Never ask on the first day, whatever the person has done.
const Duration kReviewMinInstallAge = Duration(days: 1);

/// At most one request per this long. The stores add their own quota on top
/// (Play and iOS both silently drop requests past it), so asking more often
/// would only spend the quota on moments that are not the best ones.
const Duration kReviewMinInterval = Duration(days: 120);

/// Whether now is a good moment to ask for a store rating.
///
/// Asks after [kReviewMinTripsCreated] trips the person made, or after one trip
/// once they have opened the app [kReviewSingleTripMinLaunches] times over at
/// least [kReviewSingleTripMinAge]. Never within [kReviewMinInstallAge] of the
/// first launch, and never twice within [kReviewMinInterval].
///
/// An unknown first launch counts as "too new": it is recorded on the first cold
/// start, so not having it means we cannot rule out the first day.
bool shouldRequestReview({
  required int tripsCreated,
  required int launches,
  required DateTime? firstLaunchAt,
  required DateTime? lastRequestedAt,
  required DateTime now,
}) {
  if (firstLaunchAt == null) return false;

  final installAge = now.difference(firstLaunchAt);
  if (installAge < kReviewMinInstallAge) return false;

  if (lastRequestedAt != null &&
      now.difference(lastRequestedAt) < kReviewMinInterval) {
    return false;
  }

  if (tripsCreated >= kReviewMinTripsCreated) return true;

  return tripsCreated >= kReviewSingleTripMinTrips &&
      launches >= kReviewSingleTripMinLaunches &&
      installAge >= kReviewSingleTripMinAge;
}

// ------------------------------------------------------------------
// Prompting
// ------------------------------------------------------------------

/// Asks for a store rating at calm moments: shortly after a trip is created,
/// and once per cold start when the home screen comes up.
///
/// The OS owns the actual sheet and may decline to show it (quota, sideloaded
/// or debug installs, no Play account), so "requested" is the most we can know
/// and the most we record.
class ReviewPromptService {
  ReviewPromptService._();
  static final ReviewPromptService instance = ReviewPromptService._();

  /// How long after the create-trip screen pops before asking, so the pop
  /// animation and the "Trip created." message land first.
  static const Duration tripCreatedDelay = Duration(seconds: 2);

  /// How long after the home screen appears before joining the startup prompt
  /// queue. The consent and notification prompts are queued from their own
  /// subsystems during launch; this lets them get in line first.
  static const Duration returnVisitDelay = Duration(seconds: 4);

  final StorageService _storage = StorageService();

  Future<void>? _launchRecorded;
  bool _returnVisitChecked = false;
  bool _inFlight = false;

  /// Counts this cold start and makes sure the first-launch time exists. Call
  /// once from main(); does not throw and need not be awaited.
  Future<void> recordLaunch() => _launchRecorded ??= () async {
        try {
          await _storage.ensureFirstLaunchAt();
          await _storage.incrementLaunchCount();
        } catch (e) {
          AppLogger.warning('Review prompt: could not record launch', e);
        }
      }();

  /// Considers asking once per process, after the home screen is first shown.
  void onHomeShown(AnalyticsClient analytics) {
    if (_returnVisitChecked) return;
    _returnVisitChecked = true;

    unawaited(Future<void>.delayed(returnVisitDelay, () async {
      await StartupPromptQueue.instance.enqueue(
        'review',
        () => _maybeRequest(analytics, trigger: 'return_visit'),
      );
    }));
  }

  /// Considers asking shortly after a trip was created from the UI. Call it
  /// before popping the create-trip screen; the delay covers the pop.
  ///
  /// Also goes through the startup prompt queue: normally idle by then, but a
  /// trip made in the first seconds after launch must not land on top of a
  /// consent or notification prompt.
  void onTripCreated(AnalyticsClient analytics) {
    unawaited(Future<void>.delayed(tripCreatedDelay, () async {
      await StartupPromptQueue.instance.enqueue(
        'review',
        () => _maybeRequest(analytics, trigger: 'trip_created'),
      );
    }));
  }

  Future<void> _maybeRequest(
    AnalyticsClient analytics, {
    required String trigger,
  }) async {
    if (_inFlight) return;
    _inFlight = true;
    try {
      await (_launchRecorded ?? Future<void>.value());

      final now = DateTime.now();
      final ask = shouldRequestReview(
        tripsCreated: await _storage.getTripsCreatedCount(),
        launches: await _storage.getLaunchCount(),
        firstLaunchAt: await _storage.ensureFirstLaunchAt(),
        lastRequestedAt: await _storage.getReviewLastRequestedAt(),
        now: now,
      );
      if (!ask) return;

      final review = InAppReview.instance;
      if (!await review.isAvailable()) {
        AppLogger.debug('Review prompt: not available on this install');
        return;
      }

      // Recorded before the request so a crash or kill mid-sheet cannot turn
      // into asking again on the next launch.
      await _storage.setReviewLastRequestedAt(now);
      AppLogger.info('Review prompt: requesting ($trigger)');
      await review.requestReview();
      unawaited(analytics.trackReviewPromptShown(trigger: trigger));
    } catch (e, st) {
      AppLogger.error('Review prompt ($trigger) failed', e, st);
    } finally {
      _inFlight = false;
    }
  }
}
