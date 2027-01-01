/// The Summit runs on California time wherever the phone is set to, so Up
/// next, Now and Next, and the hours all read the clock through here.
library;

/// The clock in California at [at] (now, when left out), as a plain date and
/// time to compare with the Summit's own.
DateTime pacificNow([DateTime? at]) {
  final utc = (at ?? DateTime.now()).toUtc();
  final t = utc.subtract(Duration(hours: _hoursBehind(utc)));
  return DateTime(t.year, t.month, t.day, t.hour, t.minute, t.second);
}

/// The moment it is [minutes] after midnight in California on [date].
DateTime pacificMoment(DateTime date, int minutes) {
  final asUtc = DateTime.utc(date.year, date.month, date.day, 0, minutes);
  final guess = asUtc.add(const Duration(hours: 8));
  return asUtc.add(Duration(hours: _hoursBehind(guess)));
}

/// 7 from the second Sunday of March to the first Sunday of November (2 AM),
/// else 8.
int _hoursBehind(DateTime utc) {
  DateTime sunday(int month, int nth, int hour) {
    final first = DateTime.utc(utc.year, month);
    final day = 1 + (7 - first.weekday) % 7 + 7 * (nth - 1);
    return DateTime.utc(utc.year, month, day, hour);
  }

  final summer =
      !utc.isBefore(sunday(3, 2, 10)) && utc.isBefore(sunday(11, 1, 9));
  return summer ? 7 : 8;
}
