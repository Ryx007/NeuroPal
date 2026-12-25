// The server the app talks to: which one, whether it answers, and a field to
// type another. Shown under Settings, Advanced, and from the sign-in screen
// ("Change").

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../data/server_address.dart';
import '../theme/np_style.dart';
import '../widgets/np_buttons.dart';
import 'settings_section.dart';

class BackendSection extends StatelessWidget {
  const BackendSection({super.key});

  @override
  Widget build(BuildContext context) =>
      const SettingsSection(title: 'Server', children: [ServerEditor()]);
}

class ServerEditor extends StatefulWidget {
  const ServerEditor({super.key, this.onSaved});

  /// Another server is in use now.
  final VoidCallback? onSaved;

  @override
  State<ServerEditor> createState() => _ServerEditorState();
}

class _ServerEditorState extends State<ServerEditor> {
  late final TextEditingController _address = TextEditingController(
    text: context.read<Backend>().customServer ?? '',
  );
  String? _problem;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _use(String? address) async {
    final backend = context.read<Backend>();
    final before = backend.server;
    final problem = await backend.setServer(address);
    if (!mounted) return;
    setState(() => _problem = problem);
    if (problem != null) return;
    _address.text = backend.customServer ?? '';
    if (backend.server != before && backend.isOnline) widget.onSaved?.call();
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final backend = context.watch<Backend>();
    final name = serverName(backend.server);
    final typed = _address.text.trim();
    final plain =
        typed.isNotEmpty && !isEncrypted(parseServerAddress(typed).base ?? 's');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Row(
            children: [
              Icon(
                switch (backend.state) {
                  BackendState.online => Icons.check_circle_outline_rounded,
                  BackendState.checking => Icons.more_horiz_rounded,
                  BackendState.offline => Icons.cloud_off_rounded,
                },
                size: 22,
                color: s.textMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  switch (backend.state) {
                    BackendState.online => 'Connected to $name',
                    BackendState.checking => 'Looking for $name…',
                    BackendState.offline => backend.offlineMessage(),
                  },
                  style: s.fonts.body(16, s.text),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _address,
          keyboardType: TextInputType.url,
          autocorrect: false,
          enableSuggestions: false,
          style: s.fonts.body(16, s.text),
          decoration: InputDecoration(
            labelText: 'Another server',
            hintText: 'https://',
            errorText: _problem,
            errorMaxLines: 3,
          ),
          onChanged: (_) => setState(() => _problem = null),
          onSubmitted: _use,
        ),
        if (plain) ...[
          const SizedBox(height: 8),
          Text(
            'This address isn’t encrypted. Fine at home or over Tailscale, '
            'not on a network you share with strangers.',
            style: s.fonts.body(14, s.textMuted),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            NpButton(
              label: 'Use this server',
              onPressed: typed.isEmpty
                  ? null
                  : () => unawaited(_use(_address.text)),
            ),
            if (backend.customServer != null)
              NpButton(
                label: 'Use ${serverName(backend.defaultServer)}',
                kind: NpButtonKind.ghost,
                onPressed: () => unawaited(_use(null)),
              ),
            if (backend.state == BackendState.offline)
              NpButton(
                label: 'Try again',
                kind: NpButtonKind.ghost,
                onPressed: () => unawaited(backend.retry()),
              ),
          ],
        ),
      ],
    );
  }
}
