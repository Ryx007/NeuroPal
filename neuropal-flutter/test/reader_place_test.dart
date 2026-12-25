// The Dart port of packages/reader/src/place.js against the cases the
// JavaScript answers.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/reader/core/reader_core.dart';
import 'package:neuropal/reader/core/reader_place.dart';

typedef Json = Map<String, dynamic>;

void main() {
  final cases = jsonDecode(
    File('test/fixtures/reader_place_cases.json').readAsStringSync(),
  ) as Json;

  ReaderPlace? place(Object? v) => v is Map
      ? ReaderPlace(v['position'] as int, v['at'] as String)
      : null;
  Json dump(PlaceState s) => {
    'position': s.position,
    'at': s.at,
    'known': s.known,
    'heard': s.heard,
    'unsent': s.unsent,
    'moved': s.moved,
    'go': s.go,
    'back': s.back,
    'settled': s.settled,
    'seconds': s.seconds,
  };

  test('runs of events', () {
    var steps = 0;
    for (final run in (cases['runs'] as List).cast<List<dynamic>>()) {
      late PlaceState s;
      for (final e in run.cast<Json>()) {
        final sent = e['sent'] as Json?;
        s = switch (e['do']) {
          'open' => PlaceState.open(
            place(e['device']),
            heard: (e['device'] as Json?)?['heard'] as String?,
            unsent: (e['device'] as Json?)?['unsent'] == true,
          ),
          'known' => s.learned(place(e['server'])),
          'moved' => s.movedTo(
            e['position'] as int,
            e['now'] as String,
            PlaceMove.values.byName(e['how'] as String),
          ),
          'read' => s.read((e['seconds'] as num).toDouble()),
          'sent' => s.sent((
            position: sent!['position'] as int?,
            at: sent['at'] as String?,
            seconds: sent['seconds'] as int,
          ), place(e['answer'])),
          'shown' => s.shown(),
          'backDone' => s.backDone(),
          'send' => s,
          final other => throw StateError('unknown step $other'),
        };
        steps += 1;
        expect(dump(s), e['state'], reason: 'step ${e['do']}');
        final body = s.toSend();
        expect(
          body == null
              ? null
              : {
                  'position': body.position,
                  'at': body.at,
                  'seconds': body.seconds,
                },
          e['send'],
          reason: 'after ${e['do']}',
        );
      }
    }
    expect(steps, greaterThan(300));
  });

  test("the server's numbers", () {
    for (final c in (cases['mayGo'] as List).cast<Json>()) {
      final kept = c['kept'] as Json;
      expect(
        placeMayGo(
          place(kept)!,
          kept['heard'] as String?,
          (c['server'] as Json?)?['at'] == null ? null : place(c['server']),
        ),
        c['out'],
        reason: '$c',
      );
    }
    for (final c in (cases['sessions'] as List).cast<Json>()) {
      final p = placeFromSession(c['session'], epub: c['kind'] == 'epub');
      expect(
        p == null ? null : {'position': p.position, 'at': p.at},
        c['out'],
      );
    }
  });
}
