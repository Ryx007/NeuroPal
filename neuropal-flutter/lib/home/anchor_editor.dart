// One anchor: its name, its time, how far it may move, and its kind.
// Deleting has Undo.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../day/day_models.dart';
import '../day/day_rules.dart';
import '../day/day_store.dart';
import '../shell/toasts.dart';
import '../theme/np_style.dart';
import '../widgets/announce.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import '../widgets/np_fields.dart';
import '../widgets/np_sheet.dart';
import '../widgets/text_limit.dart';

/// [anchor] null: a new one.
Future<void> showAnchorEditor(BuildContext context, [DayAnchor? anchor]) =>
    showNpSheet<void>(
      context,
      title: anchor == null ? 'New anchor' : 'Edit anchor',
      builder: (_) => AnchorEditor(anchor: anchor),
    );

class AnchorEditor extends StatefulWidget {
  const AnchorEditor({super.key, this.anchor});
  final DayAnchor? anchor;

  @override
  State<AnchorEditor> createState() => _AnchorEditorState();
}

class _AnchorEditorState extends State<AnchorEditor> {
  late final _title = TextEditingController(text: widget.anchor?.title);
  late final _details = TextEditingController(text: widget.anchor?.subtitle);
  final _titleFocus = FocusNode();
  late int _hour;
  late int _minute;
  late int _flex;
  late AnchorCategory _kind;
  String? _problem;

  /// A window that is none of the choices (another client's) shows as the
  /// nearest one, and is kept to the minute unless it is changed.
  static int _nearest(int minutes) => kFlexChoices.reduce(
    (a, b) => (b - minutes).abs() < (a - minutes).abs() ? b : a,
  );

  @override
  void initState() {
    super.initState();
    final a = widget.anchor;
    _hour = a?.hour ?? (context.read<DayStore>().now().hour + 1) % 24;
    _minute = a?.minute ?? 0;
    _flex = _nearest(a?.flex ?? kDefaultFlex);
    _kind = a?.kind ?? AnchorCategory.other;
  }

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  void _save() {
    final title = cleanText(_title.text, kTitleMax);
    if (title.isEmpty) {
      setState(() => _problem = 'Give the anchor a name.');
      _titleFocus.requestFocus();
      announce(_problem!);
      return;
    }
    final a = widget.anchor;
    final input = AnchorInput(
      title: title,
      subtitle: _details.text,
      hour: _hour,
      minute: _minute,
      flexMinutes: a != null && _flex == _nearest(a.flex) ? a.flex : _flex,
      category: _kind,
    );
    final store = context.read<DayStore>();
    a == null ? store.addAnchor(input) : store.updateAnchor(a.id, input);
    final clock = clockText(
      _hour,
      _minute,
      signal: NpStyle.of(context).isSignal,
    );
    context.read<Toasts>().show('“$title” is at $clock.');
    Navigator.of(context).pop();
  }

  void _delete() {
    final store = context.read<DayStore>();
    final gone = store.removeAnchor(widget.anchor!.id);
    if (gone != null) {
      context.read<Toasts>().show(
        '“${gone.title}” is deleted.',
        undo: () => store.restoreAnchor(gone),
      );
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.anchor;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NpTextField(
            label: 'Name',
            hint: 'Evening meds',
            controller: _title,
            focusNode: _titleFocus,
            problem: _problem,
            capitalization: TextCapitalization.sentences,
            formatters: const [TextLimit(kTitleMax)],
            onChanged: (_) {
              if (_problem != null) setState(() => _problem = null);
            },
          ),
          const SizedBox(height: 20),
          NpTextField(
            label: 'Details, if you like',
            hint: 'With water',
            controller: _details,
            capitalization: TextCapitalization.sentences,
            formatters: const [TextLimit(kAnchorSubtitleMax)],
          ),
          const SizedBox(height: 20),
          const NpFieldLabel('Time'),
          _TimePicker(
            hour: _hour,
            minute: _minute,
            onChanged: (h, m) => setState(() {
              _hour = h;
              _minute = m;
            }),
          ),
          const SizedBox(height: 20),
          NpChoice(
            label: 'How far it may move',
            options: {for (final m in kFlexChoices) m: flexChoiceLabel(m)},
            value: _flex,
            onChanged: (m) => setState(() => _flex = m),
          ),
          const SizedBox(height: 20),
          NpChoice(
            label: 'Kind',
            options: {for (final c in AnchorCategory.values) c: c.label},
            value: _kind,
            onChanged: (c) => setState(() => _kind = c),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              NpButton(label: 'Save', onPressed: _save),
              if (a != null)
                NpButton(
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  kind: NpButtonKind.ghost,
                  semanticLabel: 'Delete ${a.title}',
                  onPressed: _delete,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Hours one by one, minutes in steps of five; each is one thing to a
/// screen reader, turned with a swipe up or down, and has its buttons.
class _TimePicker extends StatelessWidget {
  const _TimePicker({
    required this.hour,
    required this.minute,
    required this.onChanged,
  });

  final int hour;
  final int minute;
  final void Function(int hour, int minute) onChanged;

  @override
  Widget build(BuildContext context) {
    final signal = NpStyle.of(context).isSignal;
    String pad(int n) => n.toString().padLeft(2, '0');
    String hourText(int h) => signal
        ? pad(h)
        : '${h % 12 == 0 ? 12 : h % 12} ${h >= 12 ? 'PM' : 'AM'}';
    final later = (minute ~/ 5 + 1) * 5 % 60;
    final earlier = ((minute + 4) ~/ 5 * 5 + 55) % 60;
    return Wrap(
      spacing: 24,
      runSpacing: 10,
      children: [
        _Turner(
          name: 'Hour',
          shown: hourText(hour),
          up: hourText((hour + 1) % 24),
          down: hourText((hour + 23) % 24),
          less: 'Earlier hour',
          more: 'Later hour',
          onUp: () => onChanged((hour + 1) % 24, minute),
          onDown: () => onChanged((hour + 23) % 24, minute),
        ),
        _Turner(
          name: 'Minute',
          shown: pad(minute),
          up: pad(later),
          down: pad(earlier),
          less: '5 minutes earlier',
          more: '5 minutes later',
          onUp: () => onChanged(hour, later),
          onDown: () => onChanged(hour, earlier),
        ),
      ],
    );
  }
}

class _Turner extends StatelessWidget {
  const _Turner({
    required this.name,
    required this.shown,
    required this.up,
    required this.down,
    required this.less,
    required this.more,
    required this.onUp,
    required this.onDown,
  });

  final String name;
  final String shown;
  final String up;
  final String down;
  final String less;
  final String more;
  final VoidCallback onUp;
  final VoidCallback onDown;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        NpIconButton(
          icon: Icons.remove_rounded,
          semanticLabel: less,
          onPressed: onDown,
        ),
        Flexible(
          child: Semantics(
            container: true,
            slider: true,
            label: name,
            value: shown,
            increasedValue: up,
            decreasedValue: down,
            onIncrease: onUp,
            onDecrease: onDown,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 64, minHeight: 48),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    shown,
                    textAlign: TextAlign.center,
                    style: s.sectionTitle.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        NpIconButton(
          icon: Icons.add_rounded,
          semanticLabel: more,
          onPressed: onUp,
        ),
      ],
    );
  }
}
