// What the app does, in the phone's log: only in a trial build
// (--dart-define=NEUROPAL_TRACE=true, scripts/android-try.py reads it).

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

const bool _on = bool.fromEnvironment('NEUROPAL_TRACE');

void trace(String Function() words) {
  if (_on) debugPrint('np ${words()}');
}

/// Frames that a person would wait for, and what took the time.
void traceSlowFrames() {
  if (!_on) return;
  SchedulerBinding.instance.addTimingsCallback((frames) {
    for (final f in frames) {
      final all = f.totalSpan.inMilliseconds;
      if (all < 250) continue;
      trace(
        () => 'slow frame: $all ms, build ${f.buildDuration.inMilliseconds}, '
            'raster ${f.rasterDuration.inMilliseconds}',
      );
    }
  });
}

/// A message to or from the reading page in one short line: numbers, yes and
/// no, and words of one kind, never the text of a document.
String shortMessage(Map<Object?, Object?> message) => [
  message['type'],
  for (final MapEntry(:key, :value) in message.entries)
    if (key != 'type' &&
        key != 'text' &&
        (value is num || value is bool || (value is String && value.length < 16)))
      '$key=$value',
].join(' ');
