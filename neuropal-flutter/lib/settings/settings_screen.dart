// Settings: topics with what is set now at the right. On a phone each opens
// its page; from 700 its panel shows beside the list.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../data/server_address.dart';
import '../data/settings_controller.dart';
import '../day/day_sync.dart';
import '../services.dart';
import '../shell/app_shell.dart' show kRailFrom, kSidebarFrom;
import '../shell/page.dart';
import '../shell/places.dart';
import '../theme/appearance_controller.dart';
import '../theme/np_style.dart';
import '../widgets/np_controls.dart';
import 'account_topic.dart';
import 'advanced_topic.dart';
import 'look_topic.dart';
import 'pal_topic.dart';
import 'voice_settings.dart';

enum SettingsTopic {
  look('Look', Icons.palette_outlined),
  pal('Your Pal', Icons.face_outlined),
  reading('Reading voice', Icons.record_voice_over_outlined),
  day('Sync your day', Icons.sync_rounded),
  account('Account', Icons.person_outline_rounded),
  advanced('Advanced', Icons.dns_outlined);

  const SettingsTopic(this.title, this.icon);
  final String title;
  final IconData icon;

  Widget body() => switch (this) {
    look => const LookTopic(),
    pal => const PalTopic(),
    reading => const _Reading(),
    day => const _DaySync(),
    account => const AccountTopic(),
    advanced => const AdvancedTopic(),
  };
}

/// One topic as a page (from Pal's pencil, too).
void openSettings(BuildContext context, SettingsTopic topic) =>
    context.read<Shell>().open(
      Place.settings,
      (_) => NpPage(
        title: topic.title,
        children: [const SizedBox(height: 8), topic.body()],
      ),
    );

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  SettingsTopic _chosen = SettingsTopic.look;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final beside = width >= kRailFrom;
    final a = context.watch<AppearanceController>().appearance;
    final wpm = context.select<SettingsController, int>((v) => v.wpm);
    final syncing = context.select<DaySync, bool>((v) => v.enabled);
    final auth = context.watch<AuthController>();
    String value(SettingsTopic t) => switch (t) {
      SettingsTopic.look =>
        a.isSignal
            ? 'Signal, ${a.signal.base}'
            : 'Classic, ${themeName(a.classic.theme)}',
      SettingsTopic.pal => a.pal.name,
      SettingsTopic.reading => '$wpm words/min',
      SettingsTopic.day => syncing ? 'On' : 'Only here',
      SettingsTopic.account => auth.status == AuthStatus.signedIn
          ? auth.user?.email ?? 'Signed in'
          : 'No account',
      SettingsTopic.advanced => serverName(auth.server),
    };

    final list = NpPage(
      title: 'Settings',
      children: [
        for (final t in SettingsTopic.values)
          NpRow(
            icon: t.icon,
            title: t.title,
            value: beside ? null : value(t),
            chevron: !beside,
            selected: beside ? t == _chosen : null,
            padding: beside
                ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
                : const EdgeInsets.symmetric(vertical: 10),
            onTap: () => beside
                ? setState(() => _chosen = t)
                : openSettings(context, t),
          ),
      ],
    );
    if (!beside) return list;
    // Each side scrolls on its own, so a topic always starts at its top.
    return ColoredBox(
      color: NpStyle.of(context).surface,
      child: Row(
        children: [
          SizedBox(width: width < kSidebarFrom ? 304 : 384, child: list),
          Expanded(
            child: NpPage(
              key: ValueKey(_chosen),
              title: _chosen.title,
              small: true,
              width: 640,
              children: [const SizedBox(height: 8), _chosen.body()],
            ),
          ),
        ],
      ),
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading();

  @override
  Widget build(BuildContext context) {
    final services = context.read<AppServices>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SpeedSettings(settings: services.settings),
        const SizedBox(height: 24),
        VoiceSettings(services: services, lang: 'en'),
      ],
    );
  }
}

class _DaySync extends StatelessWidget {
  const _DaySync();

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final sync = context.watch<DaySync>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NpSwitchRow(
          label: 'Keep my day in sync',
          subtitle: 'Check-ins, anchors, minimum day and the brain dump, '
              'through your own server.',
          value: sync.enabled,
          onChanged: sync.setEnabled,
        ),
        const SizedBox(height: 12),
        // Not read out by itself: it changes every few minutes.
        Text(
          daySyncStatusText(
            sync.phase,
            syncedAt: sync.syncedAt,
            now: sync.store.now(),
            signal: s.isSignal,
          ),
          style: s.second,
        ),
      ],
    );
  }
}
