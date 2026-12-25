// A page of a place: its title in large words, then its sections, scrolling
// together. Nothing lies behind the words, and nothing scrolls under the
// phone's clock.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/np_style.dart';
import '../widgets/hush.dart';
import '../widgets/np_buttons.dart';
import 'app_shell.dart' show kRailFrom, kShortWindow;

class NpPage extends StatelessWidget {
  const NpPage({
    super.key,
    required this.title,
    this.actions = const [],
    this.children = const [],
    this.slivers = const [],
    this.header,
    this.lead,
    this.under,
    this.width = 720,
    this.small = false,
    this.onRefresh,
  });

  final String title;
  final List<Widget> actions;

  /// Above the title (Home's strip).
  final Widget? header;

  /// Beside it (Pal's face).
  final Widget? lead;

  /// Right below it, in the same column (the date, what Pal says).
  final Widget? under;

  /// Below it, one under the other.
  final List<Widget> children;

  /// Below those: long lists and grids.
  final List<Widget> slivers;

  /// How wide the content may get.
  final double width;

  /// Beside a page that has the large title.
  final bool small;
  final Future<void> Function()? onRefresh;

  static bool isShort(BuildContext context) =>
      MediaQuery.sizeOf(context).height < kShortWindow;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final pad = MediaQuery.paddingOf(context);
    final short = isShort(context);
    final back = Navigator.of(context).canPop();
    final edge = MediaQuery.sizeOf(context).width < kRailFrom ? 20.0 : 32.0;

    final top = Row(
      children: [
        if (back)
          Transform.translate(
            offset: const Offset(-12, 0),
            child: NpIconButton(
              icon: Icons.arrow_back_rounded,
              semanticLabel: 'Back',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ?lead,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: short || small ? s.sectionTitle : s.pageTitle,
                ),
              ),
              ?under,
            ],
          ),
        ),
        ...actions,
      ],
    );

    return Hush(
      child: LayoutBuilder(
        builder: (context, box) {
          final side = math.max(
            math.max(edge, (box.maxWidth - width) / 2),
            math.max(pad.left, pad.right),
          );
          final sides = EdgeInsets.symmetric(horizontal: side);
          Widget page = CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: onRefresh == null
                ? null
                : const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: sides.copyWith(top: short ? 4 : 16),
                // All of it is there at once: what scrolled away can be scrolled
                // to, and a screen reader finds each thing by itself.
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ?header,
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: top,
                      ),
                      ...children,
                    ],
                  ),
                ),
              ),
              for (final sliver in slivers)
                SliverPadding(padding: sides, sliver: sliver),
              const SliverToBoxAdapter(child: SizedBox(height: 40)),
            ],
          );
          if (onRefresh != null) {
            page = RefreshIndicator(
              onRefresh: onRefresh!,
              color: s.accentText,
              backgroundColor: s.panelSolid,
              child: page,
            );
          }
          return ColoredBox(
            color: s.surface,
            child: Padding(
              padding: EdgeInsets.only(top: pad.top),
              child: page,
            ),
          );
        },
      ),
    );
  }
}

/// A part of a page: space sets it apart, not a box.
class NpSection extends StatelessWidget {
  const NpSection({
    super.key,
    required this.title,
    required this.children,
    this.action,
    this.first = false,
  });

  final String title;

  /// Words at the right of the title.
  final Widget? action;
  final List<Widget> children;

  /// Right under the page's title, or where the space is there already.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: s.sectionTitle),
                  ),
                ),
                ?action,
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}
