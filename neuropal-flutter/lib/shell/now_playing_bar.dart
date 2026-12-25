// While the voice of an open document reads on, its line at the bottom of
// the other screens: pause and go on, and the way back to the page.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../reader/reader_bars.dart';
import '../reader/reader_host.dart';
import '../theme/np_style.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import '../widgets/np_pressable.dart';
import 'places.dart';

class NowPlayingBar extends StatelessWidget {
  const NowPlayingBar({super.key});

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
            child: Watch(
              of: [session.position, session.book],
              builder: (context) {
                final title = session.doc.value.title;
                final place =
                    session.book.value?.pages.textAt(session.position.value) ??
                    '';
                return NpPressable(
                  onTap: () => openReader(context, session.doc.value),
                  semanticLabel: 'Back to “$title”. $place',
                  stretch: true,
                  builder: (context, pressed, focused) => Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: s.bodyStrong,
                      ),
                      Text(
                        place,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: s.second,
                      ),
                    ],
                  ),
                );
              },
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
