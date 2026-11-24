import 'package:flutter_test/flutter_test.dart';
import 'package:odyssey/src/core/services/review_prompt_service.dart';

void main() {
  final now = DateTime(2026, 11, 24, 12);
  DateTime daysAgo(num days) =>
      now.subtract(Duration(minutes: (days * 24 * 60).round()));

  bool decide({
    int trips = 0,
    int launches = 1,
    DateTime? firstLaunchAt,
    DateTime? lastRequestedAt,
  }) =>
      shouldRequestReview(
        tripsCreated: trips,
        launches: launches,
        firstLaunchAt: firstLaunchAt,
        lastRequestedAt: lastRequestedAt,
        now: now,
      );

  group('shouldRequestReview', () {
    test('two trips after the first day asks', () {
      expect(decide(trips: 2, firstLaunchAt: daysAgo(2)), isTrue);
    });

    test('more than two trips asks', () {
      expect(decide(trips: 7, firstLaunchAt: daysAgo(30)), isTrue);
    });

    test('no trips never asks, however engaged', () {
      expect(decide(trips: 0, launches: 50, firstLaunchAt: daysAgo(60)),
          isFalse);
    });

    test('one trip alone is not enough', () {
      expect(decide(trips: 1, launches: 1, firstLaunchAt: daysAgo(10)),
          isFalse);
    });

    test('one trip with enough launches over enough days asks', () {
      expect(
        decide(
          trips: 1,
          launches: kReviewSingleTripMinLaunches,
          firstLaunchAt: now.subtract(kReviewSingleTripMinAge),
        ),
        isTrue,
      );
    });

    test('one trip with too few launches waits', () {
      expect(
        decide(
          trips: 1,
          launches: kReviewSingleTripMinLaunches - 1,
          firstLaunchAt: daysAgo(10),
        ),
        isFalse,
      );
    });

    test('one trip with enough launches but too soon waits', () {
      expect(
        decide(trips: 1, launches: 10, firstLaunchAt: daysAgo(2.9)),
        isFalse,
      );
    });

    test('never on the first day, even with two trips', () {
      expect(decide(trips: 5, firstLaunchAt: daysAgo(0.5)), isFalse);
      expect(decide(trips: 5, firstLaunchAt: now), isFalse);
    });

    test('exactly one day after first launch is allowed', () {
      expect(
        decide(trips: 2, firstLaunchAt: now.subtract(kReviewMinInstallAge)),
        isTrue,
      );
    });

    test('unknown first launch never asks', () {
      expect(decide(trips: 5, launches: 20, firstLaunchAt: null), isFalse);
    });

    test('asked recently: waits out the interval', () {
      expect(
        decide(
          trips: 5,
          firstLaunchAt: daysAgo(365),
          lastRequestedAt: daysAgo(119),
        ),
        isFalse,
      );
    });

    test('asked long enough ago: asks again', () {
      expect(
        decide(
          trips: 5,
          firstLaunchAt: daysAgo(365),
          lastRequestedAt: now.subtract(kReviewMinInterval),
        ),
        isTrue,
      );
    });

    test('thresholds match the agreed rules', () {
      expect(kReviewMinTripsCreated, 2);
      expect(kReviewSingleTripMinTrips, 1);
      expect(kReviewSingleTripMinLaunches, 4);
      expect(kReviewSingleTripMinAge, const Duration(days: 3));
      expect(kReviewMinInstallAge, const Duration(days: 1));
      expect(kReviewMinInterval, const Duration(days: 120));
    });
  });
}
