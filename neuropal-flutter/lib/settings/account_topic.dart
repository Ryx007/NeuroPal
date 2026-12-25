// The account on this server: who is signed in, signing out, and deleting it
// with everything in it.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../data/server_address.dart';
import '../day/day_store.dart';
import '../day/day_sync.dart' show accountKey;
import '../reader/reader_host.dart';
import '../services.dart';
import '../theme/np_style.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import '../widgets/np_fields.dart';
import '../widgets/np_sheet.dart';

class AccountTopic extends StatelessWidget {
  const AccountTopic({super.key});

  /// The open document sends its place while the session still works; then
  /// what the person reads leaves this phone.
  static Future<void> _signOut(BuildContext context) async {
    final services = context.read<AppServices>();
    final shelf = services.shelf;
    context.read<ReaderHost>().close();
    await services.auth.signOut();
    await shelf?.leave();
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final auth = context.watch<AuthController>();
    final user = auth.user;
    final where = serverName(auth.server);
    if (auth.status != AuthStatus.signedIn) {
      return Text(
        switch (auth.status) {
          AuthStatus.open =>
            '$where is for one person and has no accounts. There is nothing '
                'to sign in to or out of.',
          // Only seen with the demo library on.
          AuthStatus.signedOut =>
            'You are not signed in. Turn off the demo library under Advanced '
                'to sign in to $where.',
          _ => 'Your account shows here once your server answers.',
        },
        style: s.bodyText,
      );
    }
    final name = user?.name;
    final email = user?.email;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          [?name, ?email].firstOrNull ?? 'Signed in',
          style: s.bodyStrong,
        ),
        Text(
          name != null && email != null ? '$email on $where' : 'On $where',
          style: s.second,
        ),
        const SizedBox(height: 16),
        NpRow(
          title: 'Sign out',
          subtitle: 'What you read leaves this phone. Your day stays, for the '
              'next time you sign in.',
          onTap: () => unawaited(_signOut(context)),
        ),
        NpRow(
          title: 'Delete account',
          subtitle: 'Your documents, highlights and everything else on the '
              'server.',
          onTap: () => showNpSheet<void>(
            context,
            title: 'Delete account',
            builder: (_) => const _DeleteAccount(),
          ),
        ),
      ],
    );
  }
}

class _DeleteAccount extends StatefulWidget {
  const _DeleteAccount();

  @override
  State<_DeleteAccount> createState() => _DeleteAccountState();
}

class _DeleteAccountState extends State<_DeleteAccount> {
  final _password = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _password.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy) return;
    if (_password.text.isEmpty) {
      setState(() => _problem = 'Type your password first.');
      _focus.requestFocus();
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    final services = context.read<AppServices>();
    final reader = context.read<ReaderHost>();
    final day = context.read<DayStore>();
    final shelf = services.shelf;
    final who = services.auth.user?.id;
    final key = who == null ? null : accountKey(who);
    final failure = await services.auth.deleteAccount(_password.text);
    if (failure == null) {
      reader.close();
      await shelf?.erase();
      if (key != null) day.forget(key);
      return; // the sign-in screen is up
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = failure.message;
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Your documents, places, highlights, questions and your day are '
            'deleted from the server and from this phone. There is no way '
            'back.',
            style: s.bodyText,
          ),
          const SizedBox(height: 20),
          NpPasswordField(
            label: 'Your password',
            controller: _password,
            focusNode: _focus,
            problem: _problem,
            action: TextInputAction.done,
            onChanged: (_) {
              if (_problem != null) setState(() => _problem = null);
            },
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              NpButton(
                label: _busy ? 'Deleting…' : 'Delete my account',
                onPressed: _busy ? null : _delete,
              ),
              NpButton(
                label: 'Keep it',
                kind: NpButtonKind.ghost,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
