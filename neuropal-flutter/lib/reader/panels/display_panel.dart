// Display options: the page stays in view behind them, so a change shows at
// once.

import 'package:flutter/material.dart';

import '../../data/settings_controller.dart';
import '../../theme/css_color.dart';
import '../../theme/np_style.dart';
import '../../widgets/np_buttons.dart';
import '../../widgets/np_controls.dart';
import '../../widgets/np_pressable.dart';
import '../core/reader_core.dart';
import '../reader_look.dart';
import '../reader_session.dart';

class DisplayPanel extends StatefulWidget {
  const DisplayPanel({super.key, required this.session, required this.dress});

  final ReaderSession session;
  final PageDress dress;

  @override
  State<DisplayPanel> createState() => _DisplayPanelState();
}

class _DisplayPanelState extends State<DisplayPanel> {
  static int _tab = 0;

  SettingsController get _settings => widget.session.services.settings;
  void _set(String key, Object? value) => _settings.setReader({key: value});

  void _reset() {
    final before = _settings.reader;
    final brightness = _settings.brightness;
    _settings
      ..restoreReader(const ReaderSettings())
      ..setBrightness(null);
    widget.session.say('Display options are as they came.', () {
      _settings
        ..restoreReader(before)
        ..setBrightness(brightness);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _settings,
    builder: (context, _) {
      final now = _settings.reader;
      final parts = [
        ...switch (_tab) {
          0 => _text(now),
          1 => _light(now),
          _ => _focus(now),
        },
        Align(
          alignment: Alignment.centerLeft,
          child: NpButton(
            label: 'Reset',
            icon: Icons.restart_alt_rounded,
            kind: NpButtonKind.plain,
            semanticLabel: 'Reset all display options',
            onPressed: _reset,
          ),
        ),
      ];
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: NpTabs(
              tabs: const ['Text', 'Light', 'Focus'],
              index: _tab,
              onChanged: (i) => setState(() => _tab = i),
            ),
          ),
          Expanded(
            child: ListView.separated(
              key: ValueKey(_tab),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              itemCount: parts.length,
              separatorBuilder: (_, _) => const SizedBox(height: 20),
              itemBuilder: (context, i) => parts[i],
            ),
          ),
        ],
      );
    },
  );

  List<Widget> _text(ReaderSettings now) {
    final s = NpStyle.of(context);
    final epub = widget.session.doc.value.isEpub;
    return [
      Column(
        children: [
          NpStepper(
            label: 'Size',
            value: now.size,
            min: 14,
            max: 40,
            step: 1,
            show: (v) => '${v.round()}',
            onChanged: (v) => _set('size', v),
          ),
          Slider(
            value: now.size,
            min: 14,
            max: 40,
            divisions: 26,
            semanticFormatterCallback: (v) => 'Size ${v.round()}',
            onChanged: (v) => _set('size', v),
          ),
        ],
      ),
      _Group(
        label: 'Font',
        children: [
          NpChip(
            label: 'The skin’s own',
            selected: now.font == 'skin',
            onTap: () => _set('font', 'skin'),
          ),
          if (epub)
            NpChip(
              label: 'The book’s own',
              selected: now.font == 'book',
              onTap: () => _set('font', 'book'),
            ),
          for (final f in kReaderFonts)
            NpChip(
              label: f.label,
              selected: now.font == f.id,
              labelStyle: s.fonts
                  .body(16, s.text)
                  .copyWith(fontFamily: f.preview),
              onTap: () => _set('font', f.id),
            ),
        ],
      ),
      NpStepper(
        label: 'Line spacing',
        value: now.lineHeight,
        min: 1.2,
        max: 2.4,
        step: 0.1,
        show: (v) => v.toStringAsFixed(1),
        onChanged: (v) => _set('lineHeight', v),
      ),
      NpStepper(
        label: 'Letter spacing',
        value: now.letterSpacing,
        min: 0,
        max: 0.12,
        step: 0.02,
        show: (v) => v < 0.001 ? 'None' : '${(v * 100).round()}%',
        onChanged: (v) => _set('letterSpacing', v),
      ),
      NpChoice(
        label: 'Align',
        options: const {'left': 'Left', 'justify': 'Justified'},
        value: now.align,
        onChanged: (v) => _set('align', v),
      ),
      NpChoice(
        label: 'Margins',
        options: const {
          'narrow': 'Narrow',
          'normal': 'Normal',
          'wide': 'Wide',
        },
        value: now.margins,
        onChanged: (v) => _set('margins', v),
      ),
      NpChoice(
        label: 'Layout',
        options: const {
          'auto': 'Auto',
          'one': 'One page',
          'two': 'Two pages',
          'scroll': 'Scroll',
        },
        value: now.layout,
        onChanged: (v) => _set('layout', v),
      ),
    ];
  }

  List<Widget> _light(ReaderSettings now) {
    final s = NpStyle.of(context);
    final brightness = _settings.brightness;
    return [
      Column(
        children: [
          NpSwitchRow(
            label: 'The phone’s own brightness',
            value: brightness == null,
            line: false,
            onChanged: (on) => _settings.setBrightness(on ? null : 0.5),
          ),
          if (brightness != null)
            Slider(
              value: brightness,
              semanticFormatterCallback: (v) =>
                  'Brightness ${(v * 100).round()}%',
              onChanged: _settings.setBrightness,
            ),
        ],
      ),
      _Group(
        label: 'Page colour',
        children: [
          for (final c in kPageColours)
            _Swatch(
              name: c.label,
              background: c.background ?? widget.dress.background,
              text: c.text ?? widget.dress.text,
              selected: now.page == c.name,
              onTap: () => _set('page', c.name),
            ),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NpChoice(
            label: 'Night warmth',
            options: const {
              'off': 'Off',
              'evening': 'In the evening',
              'always': 'Always',
            },
            value: now.warmth,
            onChanged: (v) => _set('warmth', v),
          ),
          const SizedBox(height: 8),
          Text('Takes some of the blue out of the page.', style: s.second),
        ],
      ),
    ];
  }

  List<Widget> _focus(ReaderSettings now) => [
    NpChoice(
      label: 'Highlight while listening',
      options: const {
        'word': 'Word',
        'sentence': 'Sentence',
        'both': 'Both',
        'none': 'None',
      },
      value: now.highlight,
      onChanged: (v) => _set('highlight', v),
    ),
    NpChoice(
      label: 'Page animation',
      options: const {'slide': 'Slide', 'fade': 'Fade', 'none': 'None'},
      value: now.turn,
      onChanged: (v) => _set('turn', v),
    ),
    NpChoice(
      label: 'The line under the page',
      options: const {
        'page': 'Page',
        'chapter': 'Time left in chapter',
        'book': 'Time left in book',
        'percent': 'Percent',
        'none': 'Nothing',
      },
      value: now.status,
      onChanged: (v) => _set('status', v),
    ),
    Column(
      children: [
        NpSwitchRow(
          label: 'Reading ruler',
          value: now.ruler,
          onChanged: (v) => _set('ruler', v),
        ),
        NpSwitchRow(
          label: 'Turn pages with the voice',
          value: now.follow,
          onChanged: (v) => _set('follow', v),
        ),
        NpSwitchRow(
          label: 'Volume keys turn pages',
          subtitle: 'While the voice reads they change its volume.',
          value: now.volumeKeys,
          onChanged: (v) => _set('volumeKeys', v),
        ),
      ],
    ),
  ];
}

/// A name and what there is to choose from, as one group for ears.
class _Group extends StatelessWidget {
  const _Group({required this.label, required this.children});
  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: label,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(child: NpFieldLabel(label)),
        Wrap(spacing: 8, runSpacing: 8, children: children),
      ],
    ),
  );
}

/// A page colour to tap: its ground, its ink, its name.
class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.name,
    required this.background,
    required this.text,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final String background;
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final radius = s.radiusMedium.clamp(4.0, 12.0);
    return NpPressable(
      onTap: onTap,
      selected: selected,
      focusRadius: radius,
      builder: (context, pressed, focused) => SizedBox(
        width: 88,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: parseCssColor(background),
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(
                  color: selected ? s.selectedLine : s.control,
                  width: selected ? 3 : 1.5,
                ),
              ),
              child: selected
                  ? Icon(Icons.check_rounded, color: parseCssColor(text))
                  : ExcludeSemantics(
                      child: Text(
                        'Aa',
                        textScaler: TextScaler.noScaling,
                        style: s.fonts.body(18, parseCssColor(text)),
                      ),
                    ),
            ),
            const SizedBox(height: 6),
            Text(
              name,
              textAlign: TextAlign.center,
              style: s.fonts.body(14, s.text, height: 1.2),
            ),
          ],
        ),
      ),
    );
  }
}
