// What the app remembers about reading, and what older versions of it left.
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/data/settings_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SettingsController> settings([Map<String, Object>? saved]) async {
  if (saved != null) SharedPreferences.setMockInitialValues(saved);
  return SettingsController(await SharedPreferences.getInstance());
}

void main() {
  test('the older app’s font, size, spacing and voice are carried over', () async {
    final s = await settings({
      'np.reader.font': 'Lora',
      'np.reader.fontSize': 24.0,
      'np.reader.lineHeight': 1.8,
      'np.reader.wpm': 260,
      'np.reader.voice': '{"name":"it-it-x-kda-local","locale":"it-IT"}',
    });
    expect((s.reader.font, s.reader.size, s.reader.lineHeight), ('serif', 24, 1.8));
    expect(s.wpm, 260);
    expect(s.voiceFor('it')!.name, 'it-it-x-kda-local');
    expect(s.voiceFor('en'), isNull);
  });

  test('everything that is set is there the next time', () async {
    final s = await settings({})
      ..setReader({'page': 'dusk', 'size': 22})
      ..setVoice('it-IT', const VoiceChoice(name: 'Alice', locale: 'it-IT'))
      ..setSayEquations(false)
      ..setBrightness(0.3)
      ..setKeepDocuments(false);
    expect(s.reader.page, 'dusk');
    final again = await settings();
    expect((again.reader.page, again.reader.size), ('dusk', 22));
    expect(again.voiceFor('it')!.name, 'Alice');
    expect((again.sayEquations, again.brightness, again.keepDocuments), (false, 0.3, false));
    again.setBrightness(null);
    expect((await settings()).brightness, isNull);
  });

  test('nonsense in the store means the defaults', () async {
    final s = await settings({
      'np.reader.look': '{"size":',
      'np.reader.voices': '[1,2]',
      'np.reader.wpm': 9000,
      'np.reader.pitch': 12.0,
    });
    expect((s.reader.size, s.wpm, s.pitch), (20, 450, 1.5));
    expect(s.voiceFor('en'), isNull);
  });
}
