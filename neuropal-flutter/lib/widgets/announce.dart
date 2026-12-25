import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Has a screen reader say something that isn't a control of its own: a page
/// was turned, a bookmark is there. Polite: it waits for its turn.
void announce(String message) {
  final view = WidgetsBinding.instance.platformDispatcher.implicitView;
  if (view == null || message.isEmpty) return;
  unawaited(
    SemanticsService.sendAnnouncement(view, message, TextDirection.ltr),
  );
}
