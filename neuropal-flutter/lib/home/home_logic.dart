// Home's words and choices as pure functions.

import '../data/models.dart';
import '../day/day_models.dart';
import '../day/day_rules.dart';
import '../pal/pal_avatar.dart';
import '../theme/pal.dart';

/// Today's check-in and since when it holds; null when there was none today
/// (yesterday's says nothing about now).
({NervousState state, DateTime since})? checkinToday(
  List<Checkin> all,
  DateTime now,
) {
  DateTime at(Checkin c) =>
      DateTime.fromMillisecondsSinceEpoch(c.atMs).toLocal();
  final today = [
    for (final c in all)
      if (sameDay(at(c), now.toLocal())) c,
  ];
  if (today.isEmpty) return null;
  final state = today.last.state;
  var i = today.length - 1;
  while (i > 0 && today[i - 1].state == state) {
    i -= 1;
  }
  return (state: state, since: at(today[i]));
}

String clockAt(DateTime at, {required bool signal}) =>
    clockText(at.hour, at.minute, signal: signal);

/// An anchor is "now" for this many minutes after its time.
const int kNowMinutes = 15;

/// The anchor that is now or comes next (null: none is left today), and the
/// ones that passed without a tick, the latest first.
({DayAnchor? next, List<DayAnchor> missed}) anchorsNow(
  List<DayAnchor> open,
  DateTime now,
) {
  final byTime = [...open]
    ..sort((a, b) => a.minutesOfDay - b.minutesOfDay);
  DayAnchor? next;
  final missed = <DayAnchor>[];
  for (final a in byTime) {
    if (minutesUntil(a, now) > -kNowMinutes) {
      next ??= a;
    } else {
      missed.insert(0, a);
    }
  }
  return (next: next, missed: missed);
}

/// "now", "in 35 min", "in 2 h 10 min", "2 h ago".
String whenAnchor(int minutes) {
  String span(int m) => m < 60
      ? '$m min'
      : m % 60 == 0
      ? '${m ~/ 60} h'
      : '${m ~/ 60} h ${m % 60} min';
  if (minutes > 0) return 'in ${span(minutes)}';
  return minutes > -kNowMinutes ? 'now' : '${span(-minutes)} ago';
}

/// "Good evening, Ryx"
String greeting(DateTime now, String? name) {
  final hello = switch (now.hour) {
    < 5 => 'Good night',
    < 12 => 'Good morning',
    < 18 => 'Good afternoon',
    _ => 'Good evening',
  };
  final first = (name ?? '').trim().split(RegExp(r'\s+')).first;
  return first.isEmpty ? hello : '$hello, $first';
}

/// Long titles are cut at a word, never mid-word.
String shorten(String s, [int n = 42]) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.length <= n) return t;
  final cut = t.substring(0, n - 1);
  final space = cut.lastIndexOf(' ');
  final head = space > n * 0.5 ? cut.substring(0, space) : cut;
  return '${head.replaceAll(RegExp(r'[\s,;:–—-]+$'), '')}…';
}

/// What Pal says, in the way of talking that was chosen for him.
String helloFor(PalSettings pal, NervousState? state) => palSay(
  pal,
  switch (state) {
    NervousState.red => 'helloOver',
    NervousState.yellow => 'helloOff',
    NervousState.green => 'helloOkay',
    null => 'helloUnset',
  },
);

/// The check-in → Pal's face.
PalMood moodFor(NervousState? state) => switch (state) {
  NervousState.red => PalMood.over,
  NervousState.yellow => PalMood.off,
  _ => PalMood.okay,
};

/// The document to go on with: the last read of those not finished; null
/// when nothing was begun.
DocumentSummary? resumeDocument(List<DocumentSummary> docs) {
  DocumentSummary? best;
  for (final d in docs) {
    if (d.id.isEmpty || d.isFinished || d.isFailed) continue;
    if (d.readingProgress <= 0 && d.lastReadAt == null) continue;
    final newer = (d.lastReadAt ?? '').compareTo(best?.lastReadAt ?? '');
    if (best == null || newer > 0) best = d;
  }
  return best;
}
