// Words a minute → the engine's rate, and what a voice's own pace teaches.

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/reader/wpm.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Android: linear, halved because flutter_tts doubles it', () {
    double rate(int wpm) => speechRate(wpm, 175, TargetPlatform.android);
    expect(rate(175), closeTo(0.5, 0.001));
    expect(rate(350), closeTo(1, 0.001));
  });

  test('grows with the speed and stays in what engines take', () {
    for (final p in [TargetPlatform.android, TargetPlatform.iOS]) {
      var before = 0.0;
      for (var wpm = kMinWpm; wpm <= kMaxWpm; wpm += 10) {
        final rate = speechRate(wpm, kTypicalPace, p);
        expect(rate, greaterThan(before), reason: '$p $wpm');
        expect(rate, inInclusiveRange(0.1, 1.5));
        before = rate;
      }
    }
  });

  test('a fast voice is slowed down, and that is remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final pace = VoicePace(prefs);
    expect(pace.of('fast'), closeTo(kTypicalPace, 0.1));
    // 400 words in the time of 250 a minute, at its natural speed.
    pace.learn('fast', 400, const Duration(milliseconds: 96000), 1);
    expect(pace.of('fast'), greaterThan(225));
    expect(VoicePace(prefs).of('fast'), closeTo(pace.of('fast'), 1));
    expect(pace.of('another'), closeTo(kTypicalPace, 0.1));
    expect(
      speechRate(180, pace.of('fast'), TargetPlatform.android),
      lessThan(speechRate(180, kTypicalPace, TargetPlatform.android)),
    );
  });

  test('a call in the middle of an utterance teaches nothing', () {
    final pace = VoicePace()..learn('v', 400, const Duration(hours: 1), 1);
    expect(pace.of('v'), closeTo(kTypicalPace, 0.1));
  });

  test('speeds are kept between 80 and 450', () {
    expect((clampWpm(20), clampWpm(999)), (80, 450));
  });
}
