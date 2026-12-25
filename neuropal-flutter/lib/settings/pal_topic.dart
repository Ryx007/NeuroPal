// Pal: what he is called, how he looks, and how he talks.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../pal/pal_avatar.dart';
import '../shell/page.dart';
import '../theme/appearance_controller.dart';
import '../theme/np_style.dart';
import '../theme/pal.dart';
import '../theme/tokens.g.dart';
import '../widgets/np_controls.dart';
import '../widgets/np_fields.dart';
import '../widgets/text_limit.dart';

class PalTopic extends StatefulWidget {
  const PalTopic({super.key});

  @override
  State<PalTopic> createState() => _PalTopicState();
}

class _PalTopicState extends State<PalTopic> {
  late final _name = TextEditingController(
    text: context.read<AppearanceController>().appearance.pal.name,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final look = context.watch<AppearanceController>();
    final pal = look.appearance.pal;
    final now = pal.toJson();
    Widget choice(String key, String label, Iterable<String> options) => Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: NpChoice<Object>(
        label: label,
        options: {for (final o in options) o: o},
        value: now[key]!,
        onChanged: (v) => look.change(pal: {key: v}),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            PalAvatar(
              pal: pal,
              size: 120,
              semanticLabel: PalAvatar.describe(pal),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(palSay(pal, 'helloOkay'), style: s.bodyText),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        NpTextField(
          label: 'Name',
          controller: _name,
          hint: kPalDefault['name']! as String,
          capitalization: TextCapitalization.words,
          formatters: const [TextLimit(14)],
          onChanged: (v) => look.change(pal: {'name': v}),
        ),
        NpSection(
          title: 'How he talks',
          children: [
            choice('talk', 'Way of talking', kPalTalk.keys),
          ],
        ),
        NpSection(
          title: 'How he looks',
          children: [
            choice('shape', 'Shape', kPalShapes.keys),
            choice('colour', 'Colour', kPalColours.keys),
            choice('eyes', 'Eyes', kPalEyes),
            choice('mouth', 'Mouth', kPalMouths),
            choice('extra', 'Extra', kPalExtras),
          ],
        ),
      ],
    );
  }
}
