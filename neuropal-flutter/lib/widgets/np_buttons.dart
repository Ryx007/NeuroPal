// Buttons and chips for both skins, built on NpPressable.

import 'package:flutter/material.dart';

import '../theme/np_style.dart';
import 'np_panel.dart';
import 'np_pressable.dart';

/// primary: the one thing to do next, in the full accent, once per screen.
/// ghost: outlined. plain: only words.
enum NpButtonKind { primary, ghost, plain }

/// A labelled button.
class NpButton extends StatelessWidget {
  const NpButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.kind = NpButtonKind.primary,
    this.calm = false,
    this.semanticLabel,
    this.expand = false,
    this.minHeight,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final NpButtonKind kind;

  /// The way to the calming steps: always in their own colour.
  final bool calm;
  final String? semanticLabel;

  /// Fill the available width.
  final bool expand;

  /// Overrides the default height of 48 (the smallest touch target the app
  /// uses, both kinds); only ever taller.
  final double? minHeight;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final primary = kind == NpButtonKind.primary;
    final radius = s.isSignal ? s.radiusMedium : s.radiusControl;
    final plain = kind == NpButtonKind.plain;
    final fg = primary
        ? (calm ? s.calmInk : s.accentInk)
        : calm
        ? s.calm
        : plain
        ? s.accentText
        : s.text;
    final height = minHeight ?? kNpTarget;

    return NpPressable(
      onTap: onPressed,
      semanticLabel: semanticLabel,
      focusRadius: radius.clamp(0, 24),
      minSize: Size(kNpTarget, height),
      builder: (context, pressed, focused) {
        final content = Padding(
          padding: EdgeInsets.symmetric(horizontal: plain ? 8 : 18, vertical: 10),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 19, color: fg),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: s.fonts.body(16, fg, weight: FontWeight.w600, height: 1.25),
                ),
              ),
            ],
          ),
        );

        final decoration = BoxDecoration(
          color: primary
              ? (calm ? s.calm : s.accentFill)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(radius),
          border: primary
              ? (s.isSignal && s.borderWidth > 0 && !calm
                    ? Border.all(color: s.shadow, width: s.borderWidth)
                    : null)
              : plain
              ? null
              : Border.all(color: calm ? s.calm : s.control, width: 1.5),
        );

        Widget button = ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: DecoratedBox(decoration: decoration, child: content),
        );

        // Signal: a hard shadow in the deep accent; pressing sinks the
        // button into it (unless nothing may move).
        if (primary && !calm && s.isSignal && s.shadowOffset > 0) {
          final sunk = pressed && !s.still;
          button = CustomPaint(
            painter: sunk
                ? null
                : HardShadowPainter(
                    color: s.accentDeep,
                    offset: s.shadowOffset,
                    radius: radius,
                  ),
            child: Transform.translate(
              offset: sunk ? Offset(s.shadowOffset, s.shadowOffset) : Offset.zero,
              child: button,
            ),
          );
        }
        return Opacity(opacity: onPressed == null ? 0.42 : 1, child: button);
      },
    );
  }
}

/// A square/round icon-only button. Always needs a [semanticLabel].
class NpIconButton extends StatelessWidget {
  const NpIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.size = kNpTarget,
    this.iconSize = 22,
    this.outlined = false,
    this.color,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;

  final bool outlined;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final radius = s.isSignal ? s.radiusMedium : size / 2;
    return NpPressable(
      onTap: onPressed,
      semanticLabel: semanticLabel,
      tooltip: semanticLabel,
      focusRadius: radius,
      minSize: Size(size, size),
      builder: (context, pressed, focused) {
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: pressed ? s.selected : null,
            borderRadius: BorderRadius.circular(radius),
            border: outlined ? Border.all(color: s.control, width: 1.5) : null,
          ),
          child: Icon(
            icon,
            size: iconSize,
            color: onPressed == null
                ? s.textFaint
                : color ?? s.text,
          ),
        );
      },
    );
  }
}

/// One word of several to choose from. The chosen one has a tick and a tint.
class NpChip extends StatelessWidget {
  const NpChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.semanticLabel,
    this.labelStyle,
    this.leading,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final String? semanticLabel;

  /// Lets a chip preview its own font (the reader's font picker).
  final TextStyle? labelStyle;

  /// A sign before the word (a state's shape, a colour).
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final radius = s.radiusChip.clamp(0.0, 24.0);
    final fg = selected ? s.selectedInk : s.text;
    return NpPressable(
      onTap: onTap,
      selected: selected,
      semanticLabel: semanticLabel,
      focusRadius: radius,
      builder: (context, pressed, focused) => Container(
        constraints: const BoxConstraints(minHeight: kNpTarget),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected || pressed ? s.selected : null,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: selected ? s.selectedLine : s.control,
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check_rounded, size: 18, color: fg),
              const SizedBox(width: 6),
            ] else if (leading != null) ...[
              leading!,
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                style:
                    (labelStyle ?? s.fonts.body(15, fg, weight: FontWeight.w600))
                        .copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
