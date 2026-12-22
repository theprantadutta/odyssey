/// Ready-made dates for the first trip, so naming a place is enough to start.
///
/// The calendar used to open empty and 'Create my trip' stayed off until both
/// ends were tapped. Dates can be changed there and at any time later.
enum FirstTripDates {
  soon('Coming up'),
  later('In a month'),
  past('Already been');

  const FirstTripDates(this.label);

  final String label;

  /// Friday to Sunday: the first one at least a week away, the first one at
  /// least 30 days away, or the last one already over.
  ({DateTime start, DateTime end}) resolve(DateTime now) {
    final friday = switch (this) {
      soon => _fridayFrom(now, 7),
      later => _fridayFrom(now, 30),
      past => _fridayFrom(now, -9),
    };
    return (
      start: friday,
      end: DateTime(friday.year, friday.month, friday.day + 2),
    );
  }

  /// The first Friday on or after [offset] days from [now]. Built from
  /// calendar fields rather than durations, which a clock change would shift.
  static DateTime _fridayFrom(DateTime now, int offset) {
    final from = DateTime(now.year, now.month, now.day + offset);
    final ahead = (DateTime.friday - from.weekday) % 7;
    return DateTime(from.year, from.month, from.day + ahead);
  }
}
