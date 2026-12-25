// How the app looks: the skin and its presets as small live pieces of the app,
// colours as named swatches, the finer settings of Signal below. A tap applies
// at once and can be taken back.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../home/field_strip.dart';
import '../shell/page.dart';
import '../theme/appearance.dart';
import '../theme/appearance_controller.dart';
import '../theme/classic_palette.dart';
import '../theme/css_color.dart';
import '../theme/np_style.dart';
import '../theme/tokens.g.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import '../widgets/np_pressable.dart';

String themeName(String theme) =>
    theme == 'contrast' ? 'High contrast' : capital(theme);

String capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Signal's finer settings that this app shows.
const _fine = {
  'base': 'Base',
  'field': 'Strip on Home',
  'brutality': 'Edges',
  'corners': 'Corners',
  'type': 'Headings',
};
const _edges = ['Thin', 'Fine', 'Bold', 'Heavy'];

class LookTopic extends StatefulWidget {
  const LookTopic({super.key});

  @override
  State<LookTopic> createState() => _LookTopicState();
}

class _LookTopicState extends State<LookTopic> {
  final List<Appearance> _before = [];

  void _apply({
    String? skin,
    Map<String, Object?> signal = const {},
    Map<String, Object?> classic = const {},
  }) {
    final look = context.read<AppearanceController>();
    setState(() => _before.add(look.appearance));
    look.change(skin: skin, signal: signal, classic: classic);
  }

  void _undo() {
    final before = _before.last;
    setState(_before.removeLast);
    context.read<AppearanceController>().change(
      skin: before.skin,
      signal: before.signal.toJson(),
      classic: before.classic.toJson(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final look = context.watch<AppearanceController>();
    final a = look.appearance;
    final signal = a.signal.toJson();
    Map<String, Object?> json(Map<String, Object?> change) => {
      ...a.toJson(),
      ...change,
    };
    LookCard card(
      String name,
      bool on,
      Map<String, Object?> change,
      VoidCallback pick,
    ) => LookCard(
      name: name,
      on: on,
      look: NpStyle.fromPalette(
        resolveAppearancePalette(json(change)),
        reduceMotion: true,
      ),
      field: normalizeAppearance(json(change)).signal.field,
      onTap: on ? () {} : pick,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Cards([
          for (final skin in const ['signal', 'classic'])
            card(
              capital(skin),
              a.skin == skin,
              {'skin': skin},
              () => _apply(skin: skin),
            ),
        ]),
        if (_before.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: NpButton(
              label: 'Undo the last change',
              icon: Icons.undo_rounded,
              kind: NpButtonKind.plain,
              onPressed: _undo,
            ),
          ),
        if (a.isSignal) ...[
          NpSection(
            title: 'Start from',
            children: [
              _Cards([
                for (final MapEntry(key: name, value: preset)
                    in kSignalPresets.entries)
                  card(
                    name,
                    look.signalPreset == name,
                    {'signal': preset},
                    () => _apply(signal: preset),
                  ),
              ]),
            ],
          ),
          NpSection(
            title: 'Colour',
            children: [
              _Swatches(
                value: a.signal.acc.toUpperCase(),
                colours: {
                  for (final c in kSignalAccents)
                    c['hex']!: (name: c['name']!, hex: c['hex']!),
                },
                onPick: (hex) => _apply(signal: {'acc': hex}),
              ),
            ],
          ),
          NpSection(
            title: 'Finer',
            children: [
              for (final MapEntry(key: id, value: label) in _fine.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: NpChoice<Object>(
                    label: label,
                    options: {
                      for (final v in kSignalOptions[id]!)
                        v: id == 'brutality' ? _edges[v as int] : '$v',
                    },
                    value: signal[id]!,
                    onChanged: (v) => _apply(signal: {id: v}),
                  ),
                ),
            ],
          ),
        ] else ...[
          NpSection(
            title: 'Light',
            children: [
              _Cards([
                for (final theme in kClassicThemeNames)
                  card(
                    themeName(theme),
                    a.classic.theme == theme,
                    {
                      'classic': {...a.classic.toJson(), 'theme': theme},
                    },
                    () => _apply(classic: {'theme': theme}),
                  ),
              ]),
            ],
          ),
          // High contrast keeps its own colours.
          if (a.classic.theme != 'contrast')
            NpSection(
              title: 'Colour',
              children: [
                _Swatches(
                  value: a.classic.accent,
                  colours: {
                    for (final accent in kClassicAccentNames)
                      accent: (
                        name: capital(accent),
                        hex: resolveClassicPalette({
                          'theme': a.classic.theme,
                          'accent': accent,
                        }).accentFill,
                      ),
                  },
                  onPick: (accent) => _apply(classic: {'accent': accent}),
                ),
              ],
            ),
        ],
      ],
    );
  }
}

class _Cards extends StatelessWidget {
  const _Cards(this.cards);
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final across = (box.maxWidth / 160).floor().clamp(2, 4);
      final width = ((box.maxWidth - 16 * (across - 1)) / across).clamp(
        0.0,
        210.0,
      );
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final card in cards) SizedBox(width: width, child: card),
        ],
      );
    },
  );
}

/// One look to choose: a small piece of the app in it.
class LookCard extends StatelessWidget {
  const LookCard({
    super.key,
    required this.name,
    required this.on,
    required this.look,
    required this.field,
    required this.onTap,
  });

  final String name;
  final bool on;

  /// The style the picture is drawn in.
  final NpStyle look;
  final String field;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return NpPressable(
      onTap: onTap,
      selected: on,
      semanticLabel: name,
      focusRadius: 20,
      stretch: true,
      builder: (context, pressed, focused) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: on ? s.accentText : s.line,
                width: 2,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: _Sample(look: look, field: field),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: _Ticked(name: name, on: on),
          ),
        ],
      ),
    );
  }
}

class _Ticked extends StatelessWidget {
  const _Ticked({required this.name, required this.on});
  final String name;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (on) ...[
          Icon(Icons.check_rounded, size: 18, color: s.accentText),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            name,
            style: s.second.copyWith(
              color: s.text,
              fontWeight: on ? FontWeight.w700 : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _Sample extends StatelessWidget {
  const _Sample({required this.look, required this.field});
  final NpStyle look;
  final String field;

  @override
  Widget build(BuildContext context) {
    final s = look;
    Widget bar(double? width, double height, Color color, [double r = 3]) =>
        Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(r),
          ),
        );
    return Container(
      height: 104,
      padding: const EdgeInsets.all(10),
      color: s.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (s.isSignal && field != 'None')
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: SizedBox(
                  height: 14,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: FieldPainter.of(s, field, grain: 1),
                  ),
                ),
              ),
            ),
          bar(62, 9, s.text, s.isSignal ? 1 : 4),
          const SizedBox(height: 8),
          FractionallySizedBox(
            widthFactor: 0.8,
            child: bar(null, 6, s.textMuted),
          ),
          const Spacer(),
          Container(
            width: 66,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: s.accentFill,
              borderRadius: BorderRadius.circular(
                s.isSignal ? s.radiusMedium / 2 : 13,
              ),
              border: s.isSignal && s.borderWidth > 0
                  ? Border.all(color: s.shadow, width: s.borderWidth.clamp(0, 2))
                  : null,
              boxShadow: s.isSignal && s.shadowOffset > 0
                  ? [
                      BoxShadow(
                        color: s.shadow,
                        offset: Offset(s.shadowOffset / 2, s.shadowOffset / 2),
                      ),
                    ]
                  : null,
            ),
            child: bar(30, 6, s.accentInk),
          ),
        ],
      ),
    );
  }
}

typedef _Colour = ({String name, String hex});

class _Swatches extends StatelessWidget {
  const _Swatches({
    required this.value,
    required this.colours,
    required this.onPick,
  });

  final String value;
  final Map<String, _Colour> colours;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final MapEntry(key: id, value: c) in colours.entries)
          NpPressable(
            onTap: () => onPick(id),
            selected: id == value,
            semanticLabel: c.name,
            focusRadius: 14,
            builder: (context, pressed, focused) => ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 76),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: id == value ? s.text : Colors.transparent,
                        width: 3,
                      ),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: parseCssColor(c.hex),
                        border: Border.all(color: s.control),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  _Ticked(name: c.name, on: id == value),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
