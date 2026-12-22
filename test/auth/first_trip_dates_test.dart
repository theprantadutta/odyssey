import 'package:flutter_test/flutter_test.dart';

import 'package:odyssey/src/features/auth/application/first_trip_dates.dart';

void main() {
  test('every preset is a Friday to Sunday on the right side of today', () {
    // A full year of start days, so every weekday, month end and the turn of
    // the year are covered.
    for (var i = 0; i < 366; i++) {
      final now = DateTime(2026, 12, 1 + i, 15, 30);
      final today = DateTime(now.year, now.month, now.day);
      int daysOut(DateTime d) => DateTime.utc(d.year, d.month, d.day)
          .difference(DateTime.utc(today.year, today.month, today.day))
          .inDays;

      for (final preset in FirstTripDates.values) {
        final d = preset.resolve(now);
        expect(d.start.weekday, DateTime.friday);
        expect(d.end.weekday, DateTime.sunday);
        expect(daysOut(d.end) - daysOut(d.start), 2);
      }
      expect(
        daysOut(FirstTripDates.soon.resolve(now).start),
        inInclusiveRange(7, 13),
      );
      expect(
        daysOut(FirstTripDates.later.resolve(now).start),
        inInclusiveRange(30, 36),
      );
      expect(
        daysOut(FirstTripDates.past.resolve(now).end),
        inInclusiveRange(-7, -1),
      );
    }
  });
}
