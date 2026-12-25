// What just happened, at the bottom for six seconds, with Undo where there is
// a way back. It is read out, too.

import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/np_style.dart';
import '../widgets/announce.dart';

typedef Toast = ({String text, VoidCallback? undo});

class Toasts extends ChangeNotifier {
  Toast? _now;
  Timer? _timer;
  Toast? get now => _now;

  void show(String text, {VoidCallback? undo}) {
    _now = (text: text, undo: undo);
    announce(undo == null ? text : '$text Undo is available.');
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 6), clear);
    notifyListeners();
  }

  void undo() {
    final undo = _now?.undo;
    clear();
    undo?.call();
  }

  void clear() {
    _timer?.cancel();
    if (_now == null) return;
    _now = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// The message there is now, if any.
class ToastView extends StatelessWidget {
  const ToastView({super.key, required this.toasts});
  final Toasts toasts;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: toasts,
    builder: (context, _) => switch (toasts.now) {
      null => const SizedBox.shrink(),
      final toast => _Card(toast: toast, onUndo: toasts.undo),
    },
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.toast, required this.onUndo});
  final Toast toast;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      constraints: const BoxConstraints(maxWidth: 480, minHeight: 48),
      padding: const EdgeInsets.only(left: 16, right: 6),
      decoration: BoxDecoration(
        color: s.text,
        borderRadius: BorderRadius.circular(s.radiusMedium.clamp(4, 14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(toast.text, style: s.fonts.body(15, s.surface)),
            ),
          ),
          if (toast.undo != null)
            TextButton(
              onPressed: onUndo,
              style: TextButton.styleFrom(
                foregroundColor: s.surface,
                minimumSize: const Size(64, 48),
              ),
              child: Text(
                'Undo',
                style: s.fonts
                    .body(15, s.surface, weight: FontWeight.w700)
                    .copyWith(
                      decoration: TextDecoration.underline,
                      decorationColor: s.surface,
                    ),
              ),
            )
          else
            const SizedBox(width: 10),
        ],
      ),
    );
  }
}
