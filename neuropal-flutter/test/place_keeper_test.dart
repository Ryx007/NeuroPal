// The place in an open document: kept on this phone at once, never sent
// while nobody knows where the person was, never lost without a connection.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/data/backend.dart';
import 'package:neuropal/data/demo_source.dart';
import 'package:neuropal/data/file_vault.dart';
import 'package:neuropal/data/shelf.dart';
import 'package:neuropal/reader/core/reader_core.dart';
import 'package:neuropal/reader/core/reader_place.dart';
import 'package:neuropal/reader/place_keeper.dart';

/// A server's memory of one place, in the server's own words.
class FakePlaces extends DemoDocumentSource {
  Map<String, Object?>? session;
  bool reachable = true;
  final List<Map<String, Object?>> sent = [];

  @override
  Future<Object?> getProgress(String id) async {
    if (!reachable) throw const ApiException('no answer', unreachable: true);
    return session ??
        {'progress': 0, 'lastWordIndex': 0, 'positionAt': null, 'lastOpenedAt': null};
  }

  @override
  Future<Object?> saveProgress(String id, Map<String, Object?> body) async {
    if (!reachable) throw const ApiException('no answer', unreachable: true);
    sent.add(body);
    final at = body['at'] as String?;
    final held = session?['positionAt'] as String?;
    if (at != null && (held == null || at.compareTo(held) >= 0)) {
      session = {...body, 'positionAt': at, 'lastOpenedAt': at};
    }
    return session;
  }
}

class Desk {
  Desk(this.async, {FakePlaces? server, FileVault? files, this.epub = false})
    : server = server ?? FakePlaces(),
      files = files ?? MemoryVault();

  final FakeAsync async;
  final FakePlaces server;
  final FileVault files;
  final bool epub;
  final start = DateTime.utc(2026, 12, 25, 10);
  int told = 0;

  late final Shelf shelf = Shelf(files, 'ryx');
  DateTime now() => start.add(async.elapsed);

  PlaceKeeper open() {
    final keeper = PlaceKeeper(
      id: 'd1',
      source: server,
      shelf: shelf,
      epub: epub,
      describe: (p) => (
        progress: epub ? 0.5 : p / 10000,
        lastWordIndex: epub ? p % kStride : p,
        lastPage: epub ? p ~/ kStride : null,
        chapter: 'Two',
      ),
      onServerPlace: () => told++,
      clock: now,
    );
    unawaited(keeper.load().then((_) => keeper.ask()));
    async.flushMicrotasks();
    return keeper;
  }

  SavedPlace? get saved {
    SavedPlace? out;
    unawaited(shelf.place('d1').then((p) => out = p));
    async.flushMicrotasks();
    return out;
  }
}

void main() {
  test('a place that can’t be asked for is not the start of the book', () {
    fakeAsync((async) {
      final desk = Desk(async);
      desk.server
        ..session = {'progress': 0.62, 'lastWordIndex': 6200, 'positionAt': '2026-12-24T20:00:00.000Z'}
        ..reachable = false;
      final place = desk.open();
      expect(place.state.known, isFalse);

      // They read on from the first page meanwhile: nothing of it is sent.
      place.move(3, PlaceMove.voice);
      async.elapse(const Duration(seconds: 1));
      desk.server.reachable = true;
      expect(desk.server.sent, isEmpty);

      // The server answers at last: their place stands, and the one it had
      // is a tap away.
      async.elapse(const Duration(seconds: 90));
      expect(place.answered, isTrue);
      expect(place.state.position, 3);
      expect(place.state.back, 6200);
      expect(desk.server.sent, isNotEmpty);
      place.close();
    });
  });

  test('listening without a connection is kept, and sent when it is back', () {
    fakeAsync((async) {
      final files = MemoryVault();
      final server = FakePlaces();
      final first = Desk(async, server: server, files: files);
      final place = first.open();
      server.reachable = false;
      for (var w = 0; w <= 7000; w += 100) {
        place.move(w, PlaceMove.voice);
        async.elapse(const Duration(seconds: 1));
      }
      place.close();
      async.flushMicrotasks();
      expect(server.sent, isEmpty);
      expect(first.saved!.position, 7000);
      expect(first.saved!.unsent, isTrue);
      expect(first.saved!.chapter, 'Two');

      // The app is closed and opened again, now with a connection.
      server.reachable = true;
      final again = Desk(async, server: server, files: files).open();
      expect(again.state.position, 7000);
      async.elapse(const Duration(seconds: 2));
      expect(server.session!['lastWordIndex'], 7000);
      expect(first.saved!.unsent, isFalse);
      again.close();
    });
  });

  test('the connection comes back: the server is asked before anything is written over', () {
    fakeAsync((async) {
      final desk = Desk(async);
      final place = desk.open();
      place.move(100);
      async.elapse(const Duration(seconds: 3));
      expect(desk.server.sent, hasLength(1));
      desk.server.reachable = false;
      place.move(200);
      async.elapse(const Duration(seconds: 3));
      // Read on on the laptop meanwhile, before this phone's last page.
      desk.server.session = {
        'progress': 0.5,
        'lastWordIndex': 5000,
        'positionAt': readerStamp(desk.start.add(const Duration(seconds: 2))),
        'lastOpenedAt': readerStamp(desk.start.add(const Duration(seconds: 2))),
      };
      desk.server.reachable = true;
      async.elapse(const Duration(seconds: 30));
      expect(place.state.position, 200);
      expect(place.state.back, 5000, reason: 'the other place is a tap away');
      expect(desk.server.sent.last['lastWordIndex'], 200);
      place.close();
    });
  });

  test('what was only loaded is never sent', () {
    fakeAsync((async) {
      final desk = Desk(async);
      desk.server.session = {'lastWordIndex': 800, 'positionAt': '2026-12-24T20:00:00.000Z'};
      final place = desk.open();
      expect(place.state.position, 800);
      place.leave();
      async.elapse(const Duration(minutes: 5));
      expect(desk.server.sent, isEmpty);
      place.close();
    });
  });

  test('a book’s place is a chapter and a word in it', () {
    fakeAsync((async) {
      final desk = Desk(async, epub: true);
      desk.server.session = {
        'lastWordIndex': 350,
        'lastPage': 12,
        'positionAt': '2026-12-24T20:00:00.000Z',
      };
      final place = desk.open();
      expect(place.state.position, packPosition(12, 350));
      place.move(packPosition(13, 4));
      async.elapse(const Duration(seconds: 2));
      expect(desk.server.sent.single['lastPage'], 13);
      expect(desk.server.sent.single['lastWordIndex'], 4);
      place.close();
    });
  });

  test('another device read on: its place wins on return, with the way back', () {
    fakeAsync((async) {
      final desk = Desk(async);
      final place = desk.open();
      place.move(400);
      async.elapse(const Duration(seconds: 2));
      desk.server.session = {'lastWordIndex': 2400, 'positionAt': '2026-12-25T11:00:00.000Z'};
      final before = desk.told;
      unawaited(place.ask());
      async.flushMicrotasks();
      expect(desk.told, before + 1);
      expect(place.state.go, isTrue);
      expect(place.state.position, 2400);
      expect(place.state.back, 400);
      place.close();
    });
  });

  test('a moment of quiet before each sending; a voice is told now and then', () {
    fakeAsync((async) {
      final desk = Desk(async);
      final place = desk.open();
      for (var w = 1; w <= 60; w++) {
        place.move(w, PlaceMove.voice);
        async.elapse(const Duration(seconds: 1));
      }
      expect(desk.server.sent.length, inInclusiveRange(2, 4));
      place.close();
    });
  });

  test('the demo library keeps its places on the phone', () {
    fakeAsync((async) {
      final files = MemoryVault();
      final shelf = Shelf(files, 'demo');
      PlaceKeeper make() => PlaceKeeper(
        id: 'demo-1',
        source: null,
        shelf: shelf,
        epub: false,
        describe: (p) => (progress: 0, lastWordIndex: p, lastPage: null, chapter: ''),
        onServerPlace: () {},
      );
      final one = make();
      unawaited(one.load().then((_) => one.ask()));
      async.flushMicrotasks();
      one.move(12);
      one.close();
      async.flushMicrotasks();
      final two = make();
      unawaited(two.load());
      async.flushMicrotasks();
      expect(two.state.position, 12);
      expect(files.files.keys.where((k) => k.contains('unsent')), isEmpty);
    });
  });
}
