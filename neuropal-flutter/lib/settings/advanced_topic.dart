// The server, what is kept on this phone, the demo library, the licences.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/settings_controller.dart';
import '../library/document_facts.dart';
import '../library/library_controller.dart';
import '../services.dart';
import '../shell/page.dart';
import '../theme/np_style.dart';
import '../widgets/announce.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import 'server_editor.dart';

class AdvancedTopic extends StatefulWidget {
  const AdvancedTopic({super.key});

  @override
  State<AdvancedTopic> createState() => _AdvancedTopicState();
}

class _AdvancedTopicState extends State<AdvancedTopic> {
  @override
  void initState() {
    super.initState();
    unawaited(context.read<LibraryController>().lookSaved());
  }

  Future<void> _clear() async {
    final library = context.read<LibraryController>();
    await context.read<AppServices>().shelf?.clearDocuments();
    await library.lookSaved();
    announce('Nothing is kept on this phone now.');
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final settings = context.watch<SettingsController>();
    final saved = context.select<LibraryController, Iterable<int>>(
      (l) => [for (final d in l.saved.values) d.bytes],
    );
    final size = saved.fold(0, (a, b) => a + b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const NpSection(title: 'Server', first: true, children: [ServerEditor()]),
        NpSection(
          title: 'On this phone',
          children: [
            NpSwitchRow(
              label: 'Keep what I read',
              subtitle: 'The last documents open without a connection.',
              value: settings.keepDocuments,
              onChanged: settings.setKeepDocuments,
            ),
            if (saved.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '${counted(saved.length, 'document')}, ${megabytes(size)}',
                style: s.second,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Transform.translate(
                  offset: const Offset(-8, 0),
                  child: NpButton(
                    label: 'Remove them from this phone',
                    kind: NpButtonKind.plain,
                    onPressed: () => unawaited(_clear()),
                  ),
                ),
              ),
            ],
          ],
        ),
        NpSection(
          title: 'About the app',
          children: [
            NpSwitchRow(
              label: 'Demo library',
              subtitle: 'Two sample documents instead of your own. Works '
                  'without a server.',
              value: settings.demoMode,
              onChanged: settings.setDemoMode,
            ),
            NpRow(
              title: 'Open-source licences',
              chevron: true,
              onTap: () =>
                  showLicensePage(context: context, applicationName: 'NeuroPal'),
            ),
          ],
        ),
      ],
    );
  }
}
