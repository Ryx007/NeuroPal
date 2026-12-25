// How the voice sounds: which one, its pitch, what it says at an equation.
// The reader's Voice panel and Settings show the same.

import 'package:flutter/material.dart';

import '../data/settings_controller.dart';
import '../reader/speech_engine.dart';
import '../reader/tts_player.dart' show languageName, languageOf;
import '../reader/wpm.dart';
import '../services.dart';
import '../theme/np_style.dart';
import '../widgets/np_controls.dart';

class VoiceSettings extends StatefulWidget {
  const VoiceSettings({super.key, required this.services, required this.lang});

  final AppServices services;

  /// The voices for this language are shown first.
  final String lang;

  @override
  State<VoiceSettings> createState() => _VoiceSettingsState();
}

class _VoiceSettingsState extends State<VoiceSettings> {
  late final Future<List<TtsVoice>> _voices = widget.services.engine.voices();
  late String _lang = languageOf(widget.lang);

  @override
  Widget build(BuildContext context) {
    final settings = widget.services.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder(
            future: _voices,
            builder: (context, answer) => _list(settings, answer.data),
          ),
          const SizedBox(height: 20),
          NpStepper(
            label: 'Pitch',
            value: settings.pitch,
            min: 0.5,
            max: 1.5,
            step: 0.1,
            show: (v) => v.toStringAsFixed(1),
            onChanged: settings.setPitch,
          ),
          const SizedBox(height: 20),
          NpChoice(
            label: 'At an equation',
            options: const {true: 'Say “equation”', false: 'Say nothing'},
            value: settings.sayEquations,
            onChanged: settings.setSayEquations,
          ),
        ],
      ),
    );
  }

  Widget _list(SettingsController settings, List<TtsVoice>? all) {
    final s = NpStyle.of(context);
    if (all == null) return Text('Looking for voices…', style: s.second);
    final langs = {_lang, for (final v in all) languageOf(v.locale)}.toList()
      ..sort((a, b) => languageName(a).compareTo(languageName(b)));
    final here = [
      for (final v in all)
        if (languageOf(v.locale) == _lang) v,
    ]..sort((a, b) => b.score != a.score
        ? b.score.compareTo(a.score)
        : a.name.compareTo(b.name));
    final chosen = settings.voiceFor(_lang);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (langs.length > 1)
          Row(
            children: [
              Expanded(child: Text('Language', style: s.bodyText)),
              DropdownButton<String>(
                value: _lang,
                underline: const SizedBox.shrink(),
                dropdownColor: s.panelSolid,
                style: s.bodyStrong,
                items: [
                  for (final l in langs)
                    DropdownMenuItem(value: l, child: Text(languageName(l))),
                ],
                onChanged: (l) => setState(() => _lang = l ?? _lang),
              ),
            ],
          ),
        if (here.isEmpty)
          Text(
            'This phone has no voice for ${languageName(_lang)} yet. Add one '
            'in the phone’s text-to-speech settings.',
            style: s.second,
          )
        else ...[
          _voice('The phone’s own', null, chosen == null, null),
          for (final (i, v) in here.indexed)
            _voice(
              'Voice ${i + 1}',
              v,
              chosen == v.toChoice(),
              [
                if (v.locale.contains(RegExp('[-_]')))
                  v.locale.split(RegExp('[-_]'))[1].toUpperCase(),
                if (v.networkRequired) 'needs a connection',
                if (!v.networkRequired && v.score >= 100) 'high quality',
              ].join(', '),
            ),
        ],
      ],
    );
  }

  Widget _voice(String name, TtsVoice? voice, bool chosen, String? about) =>
      NpRow(
        title: name,
        subtitle: about == null || about.isEmpty ? null : about,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        selected: chosen,
        trailing: chosen ? const Icon(Icons.check_rounded, size: 20) : null,
        onTap: () {
          widget.services.settings.setVoice(_lang, voice?.toChoice());
        },
      );
}

/// Words a minute, for the voice and for "35 min left".
class SpeedSettings extends StatelessWidget {
  const SpeedSettings({super.key, required this.settings});
  final SettingsController settings;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        NpStepper(
          label: 'Words a minute',
          value: settings.wpm.toDouble(),
          min: kMinWpm.toDouble(),
          max: kMaxWpm.toDouble(),
          step: 10,
          show: (v) => '${v.round()}',
          onChanged: (v) => settings.setWpm(v.round()),
        ),
        Slider(
          value: settings.wpm.toDouble(),
          min: kMinWpm.toDouble(),
          max: kMaxWpm.toDouble(),
          divisions: (kMaxWpm - kMinWpm) ~/ 10,
          semanticFormatterCallback: (v) => '${v.round()} words a minute',
          onChanged: (v) => settings.setWpm(v.round()),
        ),
      ],
    ),
  );
}
