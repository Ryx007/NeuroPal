// The look follows the account, and choosing one here never overwrites what
// other devices set up (their look, Pal, Home).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:neuropal/theme/appearance.dart';
import 'package:neuropal/theme/look_sync.dart';
import 'package:neuropal/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fakes.dart';

/// GET/PUT /api/me/appearance as the server does it: an older copy is
/// refused with 409 and the stored one.
class LookServer {
  Map<String, Object?>? stored;
  final List<String> asked = [];

  Map<String, Handler> get routes => {
    'GET /api/me/appearance': (_) {
      asked.add('GET');
      return jsonResponse({'appearance': stored});
    },
    'PUT /api/me/appearance': (r) {
      asked.add('PUT');
      final next = ((jsonDecode(r.body) as Map)['appearance']! as Map).cast<String, Object?>();
      final held = stored?['updatedAt'] as String?;
      if (held != null && held.compareTo(next['updatedAt']! as String) > 0) {
        return jsonResponse({'error': 'stale appearance', 'appearance': stored}, 409);
      }
      stored = next;
      return jsonResponse({'appearance': stored});
    },
  };
}

Map<String, Object?> _look({required String at, String pal = 'Miso'}) {
  final json = normalizeAppearance({
    'skin': 'classic',
    'classic': {'theme': 'sepia', 'accent': 'emerald'},
    'pal': {'name': pal},
    'updatedAt': at,
  }).toJson();
  return json;
}

Future<AppServices> _start(http.Client client, {Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final services = AppServices(
    prefs: await SharedPreferences.getInstance(),
    engine: FakeSpeechEngine(),
    httpClient: client,
  );
  addTearDown(services.lookSync.stop);
  services.lookSync.start();
  await services.backend.probe();
  await services.auth.check();
  await pumpEventQueue();
  return services;
}

void main() {
  test('a new phone takes the account’s look before it says anything', () async {
    final server = LookServer()..stored = _look(at: '2026-12-01T10:00:00.000Z');
    final s = await _start(fakeBackend(routes: server.routes));
    expect(server.asked, ['GET']);
    expect(s.appearance.appearance.classic.theme, 'sepia');
    expect(s.appearance.appearance.pal.name, 'Miso');

    // One tap on a look changes the look, and nothing else.
    s.appearance.change(skin: 'signal');
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await pumpEventQueue();
    expect(server.stored!['skin'], 'signal');
    expect((server.stored!['pal']! as Map)['name'], 'Miso');
    expect((server.stored!['classic']! as Map)['theme'], 'sepia');
  });

  test('chosen before the server was heard: only what was chosen goes up', () {
    final theirs = normalizeAppearance(_look(at: '2026-12-01T10:00:00.000Z'));
    final here = normalizeAppearance({
      ...Appearance.initial().toJson(),
      'skin': 'signal',
      'updatedAt': '2026-12-25T10:00:00.000Z',
    });
    final merged = mergeLook(here, theirs, null);
    expect(merged.skin, 'signal');
    expect(merged.pal.name, 'Miso');
    expect(merged.classic.theme, 'sepia');
    expect(merged.updatedAt, '2026-12-25T10:00:00.000Z');
  });

  test('a newer look from another device is taken, also after a 409', () async {
    final server = LookServer()..stored = _look(at: '2999-01-01T10:00:00.000Z', pal: 'Newer');
    final s = await _start(fakeBackend(routes: server.routes));
    s.appearance.change(skin: 'signal');
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await pumpEventQueue();
    expect(server.stored!['skin'], 'classic');
    expect(s.appearance.appearance.pal.name, 'Newer');
    expect(s.appearance.appearance.skin, 'classic');
  });

  test('a server without the route leaves this phone’s look alone', () async {
    final s = await _start(fakeBackend());
    s.appearance.change(skin: 'signal');
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await pumpEventQueue();
    expect(s.appearance.appearance.skin, 'signal');
    expect(s.lookSync.pending, isFalse);
  });
}
