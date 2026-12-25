// The day's rules that are pure functions of the data and the time: the
// next anchor, minutes until it, and every time or date as words. Shared by
// Home, the anchors page and Settings (the sync status line).
//
// Clocks follow the skin, as in the other clients: Classic says "2:05 PM",
// Signal says "14:05".

import 'day_models.dart';

String _pad2(int n) => n.toString().padLeft(2, '0');

/// "14:05"
String hhmm(int hour, int minute) => '${_pad2(hour)}:${_pad2(minute)}';

/// "2:05 PM"
String time12(int hour, int minute) {
  final h = hour % 12 == 0 ? 12 : hour % 12;
  return '$h:${_pad2(minute)} ${hour >= 12 ? 'PM' : 'AM'}';
}

/// The skin's clock for a time of day.
String clockText(int hour, int minute, {required bool signal}) =>
    signal ? hhmm(hour, minute) : time12(hour, minute);

String anchorClock(DayAnchor a, {required bool signal}) =>
    clockText(a.hour, a.minute, signal: signal);

/// Minutes from [now] to the anchor's time today (negative once it passed).
int minutesUntil(DayAnchor a, DateTime now) =>
    a.minutesOfDay - (now.hour * 60 + now.minute);

/// Home's "Next anchor" (as in the Expo and web apps): the first anchor not
/// done today that is still ahead; else the last one not done (it is
/// happening now or overdue). [anchors] are the live ones, by time.
DayAnchor? nextAnchor(List<DayAnchor> anchors, DateTime now, String today) {
  final nowMin = now.hour * 60 + now.minute;
  final pending = [
    for (final a in anchors)
      if (a.doneOn != today) a,
  ];
  for (final a in pending) {
    if (a.minutesOfDay >= nowMin) return a;
  }
  return pending.isEmpty ? null : pending.last;
}

/// How far an anchor may move, as the editor names it.
String flexChoiceLabel(int m) {
  if (m == 0) return 'Exact time';
  if (m >= 60 && m % 60 == 0) {
    final h = m ~/ 60;
    return '± $h ${h == 1 ? 'hour' : 'hours'}';
  }
  return '± $m min';
}

const List<String> _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];
const List<String> _weekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
];

/// "Friday, 25 December"
String dateWords(DateTime d) =>
    '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';

/// "19 Nov"
String shortDate(DateTime d) =>
    '${d.day} ${_months[d.month - 1].substring(0, 3)}';

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
