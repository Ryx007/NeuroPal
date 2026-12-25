// A round-cornered box to tick, a thin line of progress, and a text field
// with its button inside.

import 'package:flutter/material.dart';

import '../theme/np_style.dart';
import 'np_pressable.dart';
import 'text_limit.dart';

/// A line to tick off: the box and the words are one target.
class NpTickRow extends StatelessWidget {
  const NpTickRow({
    super.key,
    required this.title,
    required this.ticked,
    required this.onTap,
    this.subtitle = '',
    this.strike = true,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final bool ticked;
  final VoidCallback onTap;

  /// Done things are crossed out.
  final bool strike;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final row = Semantics(
      checked: ticked,
      child: NpPressable(
        onTap: onTap,
        semanticLabel: subtitle.isEmpty ? title : '$title, $subtitle',
        stretch: true,
        minSize: const Size(kNpTarget, 56),
        builder: (context, pressed, focused) => Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          color: pressed ? s.selected : null,
          child: Row(
            children: [
              NpTickBox(ticked: ticked),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: s.bodyText.copyWith(
                        color: ticked && strike ? s.textMuted : s.text,
                        decoration: ticked && strike
                            ? TextDecoration.lineThrough
                            : null,
                        decorationColor: s.textMuted,
                      ),
                    ),
                    if (subtitle.isNotEmpty) Text(subtitle, style: s.second),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: s.line)),
      ),
      child: trailing == null
          ? row
          : Row(children: [Expanded(child: row), trailing!]),
    );
  }
}

class NpTickBox extends StatelessWidget {
  const NpTickBox({super.key, required this.ticked});
  final bool ticked;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: ticked ? s.accentFill : null,
        borderRadius: BorderRadius.circular(s.radiusMedium.clamp(2, 7)),
        border: Border.all(color: ticked ? s.accentFill : s.control, width: 2),
      ),
      child: ticked
          ? Icon(Icons.check_rounded, size: 18, color: s.accentInk)
          : null,
    );
  }
}

/// How far: a thin line. What it means is said by the words beside it.
class NpProgress extends StatelessWidget {
  const NpProgress({super.key, required this.value, this.label});
  final double value;

  /// Null: only for eyes.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final line = ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: LinearProgressIndicator(
        value: value.clamp(0, 1),
        minHeight: 4,
        color: s.accentText,
        backgroundColor: s.line,
      ),
    );
    return label == null
        ? ExcludeSemantics(child: line)
        : Semantics(
            label: label,
            value: '${(value * 100).round()}%',
            child: ExcludeSemantics(child: line),
          );
  }
}

/// Something short to write, sent with the button inside or the keyboard.
class NpQuickField extends StatefulWidget {
  const NpQuickField({
    super.key,
    required this.label,
    required this.action,
    required this.icon,
    required this.onSubmit,
    this.max = 200,
    this.lines = 1,
  });

  final String label;

  /// What the button does ("Add it").
  final String action;
  final IconData icon;

  /// True: taken, the field empties.
  final bool Function(String text) onSubmit;
  final int max;

  /// It grows to this many.
  final int lines;

  @override
  State<NpQuickField> createState() => _NpQuickFieldState();
}

class _NpQuickFieldState extends State<NpQuickField> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final text = _text.text.trim();
    if (text.isEmpty || !widget.onSubmit(text)) return;
    _text.clear();
    setState(() {});
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final empty = _text.text.trim().isEmpty;
    return TextField(
      controller: _text,
      focusNode: _focus,
      maxLength: widget.max,
      inputFormatters: [TextLimit(widget.max)],
      minLines: 1,
      maxLines: widget.lines,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.done,
      style: s.bodyText,
      decoration: InputDecoration(
        labelText: widget.label,
        counterText: '',
        suffixIcon: IconButton(
          icon: Icon(widget.icon),
          tooltip: widget.action,
          color: s.accentText,
          onPressed: empty ? null : _send,
        ),
      ),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _send(),
    );
  }
}
