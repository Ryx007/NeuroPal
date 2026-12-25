// The small controls every screen and sheet is made of: rows with hairlines,
// a choice of words, a stepper, tabs, a switch, a message with a way out.
// What is chosen has a tick and a tint, never the full accent.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/np_style.dart';
import 'np_buttons.dart';
import 'np_pressable.dart';

/// Rebuilds for any of [of].
class Watch extends StatelessWidget {
  const Watch({super.key, required this.of, required this.builder});

  final List<Listenable> of;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(of),
    builder: (context, _) => builder(context),
  );
}

/// A line of a list: an icon, words, what it stands at now, a chevron.
class NpRow extends StatelessWidget {
  const NpRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.value,
    this.trailing,
    this.onTap,
    this.chevron = false,
    this.selected,
    this.semanticLabel,
    this.padding = const EdgeInsets.symmetric(vertical: 10),
    this.line = true,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? leading;

  /// The current setting, at the right.
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;
  final bool? selected;
  final String? semanticLabel;
  final EdgeInsets padding;

  /// A hairline under it.
  final bool line;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final on = selected ?? false;
    final ink = on ? s.selectedInk : s.text;
    // At a large text size the value goes under the title.
    final below = MediaQuery.textScalerOf(context).scale(16) > 23;
    final row = Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: padding,
      decoration: BoxDecoration(
        color: on ? s.selected : null,
        borderRadius: on ? BorderRadius.circular(s.radiusMedium) : null,
        border: line && !on ? Border(bottom: BorderSide(color: s.line)) : null,
      ),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            if (icon != null) ...[
              Icon(icon, size: 22, color: ink),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: s.bodyText.copyWith(color: ink)),
                  if (subtitle != null) Text(subtitle!, style: s.second),
                  if (value != null && below) Text(value!, style: s.second),
                ],
              ),
            ),
            if (value != null && !below) ...[
              const SizedBox(width: 12),
              // As wide as it is, up to two thirds of the row.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * 0.62),
                child: Text(
                  value!,
                  textAlign: TextAlign.end,
                  // One long word (an address) is cut, not broken.
                  maxLines: value!.contains(' ') ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: s.second,
                ),
              ),
            ],
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            if (chevron) ...[
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 22, color: s.textMuted),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return MergeSemantics(child: row);
    return NpPressable(
      onTap: onTap,
      selected: selected,
      semanticLabel: semanticLabel,
      stretch: true,
      builder: (context, pressed, focused) => row,
    );
  }
}

/// A name above a group of controls.
class NpFieldLabel extends StatelessWidget {
  const NpFieldLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: s.fonts.body(15, s.text, weight: FontWeight.w600),
      ),
    );
  }
}

/// One of a few, as words. All are visible at once.
class NpChoice<T> extends StatelessWidget {
  const NpChoice({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
    this.showLabel = true,
  });

  final String label;

  /// value → what it is called.
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool showLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: label,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showLabel) ExcludeSemantics(child: NpFieldLabel(label)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final MapEntry(:key, value: name) in options.entries)
              NpChip(
                label: name,
                selected: key == value,
                onTap: () => onChanged(key),
              ),
          ],
        ),
      ],
    ),
  );
}

/// − value +
class NpStepper extends StatelessWidget {
  const NpStepper({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.show,
    required this.onChanged,
    this.say,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final double step;
  final String Function(double v) show;

  /// What a screen reader says, when it is more than what is shown.
  final String Function(double v)? say;
  final ValueChanged<double> onChanged;

  double _next(int dir) => ((value + dir * step) / step).roundToDouble() * step;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    void go(int dir) => onChanged(_next(dir).clamp(min, max));
    final less = value > min + 1e-6;
    final more = value < max - 1e-6;
    final said = say ?? show;
    return Semantics(
      container: true,
      label: label,
      value: said(value),
      increasedValue: more ? said(_next(1).clamp(min, max)) : null,
      decreasedValue: less ? said(_next(-1).clamp(min, max)) : null,
      onIncrease: more ? () => go(1) : null,
      onDecrease: less ? () => go(-1) : null,
      child: Row(
        children: [
          Expanded(
            child: ExcludeSemantics(child: Text(label, style: s.bodyText)),
          ),
          NpIconButton(
            icon: Icons.remove_rounded,
            semanticLabel: '$label: less',
            onPressed: less ? () => go(-1) : null,
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64),
            child: ExcludeSemantics(
              child: Text(
                show(value),
                textAlign: TextAlign.center,
                style: s.bodyStrong,
              ),
            ),
          ),
          NpIconButton(
            icon: Icons.add_rounded,
            semanticLabel: '$label: more',
            onPressed: more ? () => go(1) : null,
          ),
        ],
      ),
    );
  }
}

/// A switch with its words; the whole line turns it.
class NpSwitchRow extends StatelessWidget {
  const NpSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.line = true,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool line;

  @override
  Widget build(BuildContext context) => NpPressable(
    onTap: () => onChanged(!value),
    toggled: value,
    semanticLabel: subtitle == null ? label : '$label. $subtitle',
    stretch: true,
    builder: (context, pressed, focused) => NpRow(
      title: label,
      subtitle: subtitle,
      line: line,
      trailing: ExcludeSemantics(
        child: IgnorePointer(
          child: Switch(value: value, onChanged: (_) {}),
        ),
      ),
    ),
  );
}

/// Tabs as words with the tint on the open one.
class NpTabs extends StatelessWidget {
  const NpTabs({
    super.key,
    required this.tabs,
    required this.index,
    required this.onChanged,
  });

  final List<String> tabs;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final style = s.fonts.body(15, s.text, weight: FontWeight.w600);
    final scaler = MediaQuery.textScalerOf(context);
    double wide(String word) {
      final p = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final width = p.width;
      p.dispose();
      return width;
    }

    final widest = tabs.map(wide).reduce(math.max) + 16;
    return LayoutBuilder(
      builder: (context, box) => widest * tabs.length <= box.maxWidth
          ? Row(
              children: [
                for (var i = 0; i < tabs.length; i++)
                  Expanded(child: _tab(s, i, stretch: true)),
              ],
            )
          // Words that don't fit side by side go below each other: none is
          // broken in the middle.
          : Wrap(
              spacing: 4,
              children: [
                for (var i = 0; i < tabs.length; i++)
                  _tab(s, i, stretch: false),
              ],
            ),
    );
  }

  Widget _tab(NpStyle s, int i, {required bool stretch}) => NpPressable(
    onTap: () => onChanged(i),
    selected: i == index,
    stretch: stretch,
    focusRadius: s.radiusChip.clamp(0, 24),
    builder: (context, pressed, focused) => Container(
      constraints: const BoxConstraints(minHeight: kNpTarget),
      padding: EdgeInsets.symmetric(horizontal: stretch ? 6 : 16, vertical: 6),
      decoration: BoxDecoration(
        color: i == index ? s.selected : null,
        borderRadius: BorderRadius.circular(s.radiusChip.clamp(0, 24)),
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          tabs[i],
          textAlign: TextAlign.center,
          style: s.fonts.body(
            15,
            i == index ? s.selectedInk : s.textMuted,
            weight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}

/// What happened or what to do, in the middle of an empty place, and the one
/// button for it.
class NpMessage extends StatelessWidget {
  const NpMessage({
    super.key,
    required this.text,
    this.title,
    this.detail,
    this.actions = const [],
  });

  final String? title;
  final String text;
  final String? detail;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Semantics(
            liveRegion: true,
            container: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(title!, style: s.sectionTitle),
                  const SizedBox(height: 8),
                ],
                Text(text, style: s.bodyText),
                if (detail != null) ...[
                  const SizedBox(height: 8),
                  Text(detail!, style: s.second),
                ],
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Wrap(spacing: 10, runSpacing: 10, children: actions),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
