// While the voice of an open document reads on, its line at the bottom of
// the other screens: pause and go on, and the way back to the page.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_routes.dart';
import '../reader/reader_bars.dart';
import '../reader/reader_host.dart';
import '../theme/np_style.dart';
import 'np_buttons.dart';
import 'np_controls.dart';
import 'np_pressable.dart';

class NowPlayingBar extends StatelessWidget {
  const NowPlayingBar({super.key, required this.from});

  /// The route it stands on.
  final String from;

  @override
  Widget build(BuildContext context) {
    final host = context.watch<ReaderHost>();
    final session = host.session;
    if (session == null || !host.listening) return const SizedBox.shrink();
    final s = NpStyle.of(context);
    return Container(
      decoration: BoxDecoration(
        color: s.panelSolid,
        border: Border(top: BorderSide(color: s.line)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      child: Row(
        children: [
          ListenButton(session: session, size: 48),
          const SizedBox(width: 12),
          Expanded(
            child: NpPressable(
              onTap: () => goToRoute(context, AppRoutes.reader, from: from),
              semanticLabel: 'Back to “${session.doc.value.title}”',
              stretch: true,
              builder: (context, pressed, focused) => Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    session.doc.value.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: s.bodyStrong,
                  ),
                  Watch(
                    of: [session.position, session.book],
                    builder: (context) => Text(
                      session.book.value?.pages.textAt(
                            session.position.value,
                          ) ??
                          '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: s.second,
                    ),
                  ),
                ],
              ),
            ),
          ),
          NpIconButton(
            icon: Icons.close_rounded,
            semanticLabel: 'Stop listening',
            onPressed: session.stopVoice,
          ),
        ],
      ),
    );
  }
}
