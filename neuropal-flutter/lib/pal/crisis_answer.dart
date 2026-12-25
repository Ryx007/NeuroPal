// The careful answer to a message that sounds like a crisis: the same words
// every time, the people to call, and the calming steps. Nothing was sent
// anywhere.

import 'package:flutter/material.dart';

import '../calm/help_lines.dart';
import '../shell/places.dart';
import '../theme/np_style.dart';
import '../widgets/np_buttons.dart';

class CrisisAnswer extends StatelessWidget {
  const CrisisAnswer({super.key, required this.reply});

  /// Null: it is on the screen already.
  final String? reply;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (reply != null) ...[
        Text(reply!, style: NpStyle.of(context).bodyText),
        const SizedBox(height: 16),
      ],
      const HelpLines(),
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerLeft,
        child: NpButton(
          label: 'Open the calming steps',
          icon: Icons.spa_rounded,
          calm: true,
          onPressed: () => openCalm(context),
        ),
      ),
    ],
  );
}
