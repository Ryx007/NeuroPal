// A sheet: from below on a phone (a grip, a title, Close), a dialog from 700
// px on. A tap beside it closes it, and Back does.

import 'package:flutter/material.dart';

import '../theme/np_style.dart';
import 'np_buttons.dart';

/// Shows [builder] in a sheet. [heightFactor] fixes its height, as a share of
/// the screen, for content that scrolls; [dim] false leaves what is behind it
/// bright, so that a change of the look shows at once.
Future<T?> showNpSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  double? heightFactor,
  bool dim = true,
}) {
  final s = NpStyle.of(context);
  final barrier = s.shadow.withValues(alpha: dim ? 0.5 : 0);
  if (MediaQuery.sizeOf(context).width >= 700) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close “$title”',
      barrierColor: barrier,
      transitionDuration: s.still
          ? Duration.zero
          : const Duration(milliseconds: 150),
      transitionBuilder: (context, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, _, _) => Center(
        child: NpSheetFrame(
          title: title,
          heightFactor: heightFactor,
          dialog: true,
          child: builder(context),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true, // over the bar, as the dialog is
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: barrier,
    barrierLabel: 'Close “$title”',
    elevation: 0,
    sheetAnimationStyle: s.still
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: Duration(milliseconds: 200),
            reverseDuration: Duration(milliseconds: 150),
          ),
    builder: (context) => NpSheetFrame(
      title: title,
      heightFactor: heightFactor,
      child: builder(context),
    ),
  );
}

class NpSheetFrame extends StatelessWidget {
  const NpSheetFrame({
    super.key,
    required this.title,
    required this.child,
    this.heightFactor,
    this.dialog = false,
  });

  final String title;
  final Widget child;
  final double? heightFactor;
  final bool dialog;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final media = MediaQuery.of(context);
    final radius = Radius.circular(s.isSignal ? s.radius : 28);
    final full = heightFactor != null;
    final height = media.size.height - media.viewInsets.bottom;

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!dialog)
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 8),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: s.control,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        NpPanelTitle(
          title: title,
          onClose: () => Navigator.of(context).maybePop(),
        ),
        if (full) Expanded(child: child) else Flexible(child: child),
      ],
    );

    return Padding(
      // Above the keyboard.
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          width: dialog ? 560 : null,
          height: full ? height * heightFactor! : null,
          constraints: BoxConstraints(maxHeight: height * (dialog ? 0.86 : 0.94)),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: s.surfaceLow,
            borderRadius: dialog
                ? BorderRadius.all(radius)
                : BorderRadius.vertical(top: radius),
            border: Border.all(color: s.line),
          ),
          child: SafeArea(top: false, child: body),
        ),
      ),
    );
  }
}

/// The first line of a sheet or a side panel.
class NpPanelTitle extends StatelessWidget {
  const NpPanelTitle({super.key, required this.title, required this.onClose});

  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: s.sectionTitle),
            ),
          ),
          NpIconButton(
            icon: Icons.close_rounded,
            semanticLabel: 'Close',
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}
