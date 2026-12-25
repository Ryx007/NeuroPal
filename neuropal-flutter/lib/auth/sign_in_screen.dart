// Sign in to the server, or make an account where it takes new ones. Shown
// instead of the app while the server wants a sign-in and there is none;
// never for a server without accounts, and never only because the network is
// down. What went wrong stands under the field it is about.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../data/server_address.dart';
import '../data/settings_controller.dart';
import '../settings/server_editor.dart';
import '../shell/places.dart';
import '../theme/np_style.dart';
import '../widgets/announce.dart';
import '../widgets/hush.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_fields.dart';
import '../widgets/np_sheet.dart';
import 'auth_controller.dart';

final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+$');

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  late final Map<AuthField, TextEditingController> _text = {
    for (final f in AuthField.values) f: TextEditingController(),
  };
  late final Map<AuthField, FocusNode> _focus = {
    for (final f in AuthField.values) f: FocusNode(),
  };

  bool _create = false;
  bool _busy = false;
  Map<AuthField, String> _problems = const {};

  /// The server's answer when it isn't about one field.
  String? _failure;

  @override
  void initState() {
    super.initState();
    // After a session ended: the same account, most likely.
    final email = context.read<AuthController>().lastEmail;
    if (email != null) _text[AuthField.email]!.text = email;
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  String _typed(AuthField f) => _text[f]!.text;

  Map<AuthField, String> _check({required bool create, required bool invite}) {
    final email = _typed(AuthField.email).trim();
    final password = _typed(AuthField.password);
    return {
      if (email.isEmpty)
        AuthField.email: 'Type your email address.'
      else if (!_emailPattern.hasMatch(email))
        AuthField.email: 'That doesn’t look like an email address.',
      if (password.isEmpty)
        AuthField.password: create
            ? 'Choose a password.'
            : 'Type your password.'
      else if (create && password.length < 8)
        AuthField.password: 'Use at least 8 characters.'
      else if (password.length > 200)
        AuthField.password: 'Use at most 200 characters.',
      if (create && invite && _typed(AuthField.inviteCode).trim().isEmpty)
        AuthField.inviteCode: 'Type the invite code you were given.',
    };
  }

  void _say(AuthField field, String problem) {
    _focus[field]!.requestFocus();
    announce(problem);
  }

  Future<void> _submit() async {
    if (_busy) return;
    final auth = context.read<AuthController>();
    final config = auth.config;
    final create = _create && (config?.canRegister ?? true);
    final problems = _check(
      create: create,
      invite: config?.needsInvite ?? false,
    );
    setState(() {
      _problems = problems;
      _failure = null;
    });
    if (problems.isNotEmpty) {
      // From the top, so the first problem on the screen gets the focus.
      final first = AuthField.values.firstWhere(problems.containsKey);
      _say(first, problems[first]!);
      return;
    }

    setState(() => _busy = true);
    final failure = create
        ? await auth.register(
            email: _typed(AuthField.email),
            password: _typed(AuthField.password),
            name: _typed(AuthField.name),
            inviteCode: _typed(AuthField.inviteCode),
          )
        : await auth.signIn(
            email: _typed(AuthField.email),
            password: _typed(AuthField.password),
          );
    if (!mounted) return;
    if (failure == null) {
      // The app takes over from this screen; the phone may offer to save the
      // password.
      TextInput.finishAutofillContext();
      setState(() => _busy = false);
      return;
    }
    final field = switch (failure.field) {
      AuthField.name || AuthField.inviteCode when !create => null,
      final f => f,
    };
    final wait = failure.retryAfter;
    final words = wait == null
        ? failure.message
        : '${failure.message} You can try again at '
              '${TimeOfDay.fromDateTime(DateTime.now().add(wait)).format(context)}.';
    setState(() {
      _busy = false;
      if (field == null) {
        _failure = words;
      } else {
        _problems = {field: words};
      }
    });
    if (field != null) _say(field, words);
    // Refused sign-up: the server's rules may have changed.
    if (create && field != AuthField.email) unawaited(auth.check());
  }

  void _turn() => setState(() {
    _create = !_create;
    _problems = const {};
    _failure = null;
  });

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final auth = context.watch<AuthController>();
    final config = auth.config;
    final canCreate = config?.canRegister ?? true;
    final create = _create && canCreate;
    // An older server says nothing about codes: the field shows, optional.
    final withCode = create && (config == null || config.needsInvite);

    NpTextField field(
      AuthField f,
      String label, {
      AuthField? next,
      String? hint,
      TextInputType? keyboard,
      Iterable<String>? autofill,
      TextCapitalization capitalization = TextCapitalization.none,
    }) => NpTextField(
      key: ValueKey(f),
      label: label,
      controller: _text[f]!,
      focusNode: _focus[f],
      hint: hint,
      keyboard: keyboard,
      autofill: autofill,
      capitalization: capitalization,
      corrects: f == AuthField.name,
      problem: _problems[f],
      action: next == null ? TextInputAction.done : TextInputAction.next,
      onChanged: (_) => _forget(f),
      onSubmitted: (_) =>
          next == null ? unawaited(_submit()) : _focus[next]!.requestFocus(),
    );

    final form = <Widget>[
      if (create)
        field(
          AuthField.name,
          'Name',
          hint: 'What Pal calls you',
          next: AuthField.email,
          autofill: const [AutofillHints.name],
          capitalization: TextCapitalization.words,
        ),
      field(
        AuthField.email,
        'Email',
        next: AuthField.password,
        keyboard: TextInputType.emailAddress,
        autofill: const [AutofillHints.email, AutofillHints.username],
      ),
      NpPasswordField(
        key: const ValueKey(AuthField.password),
        controller: _text[AuthField.password]!,
        focusNode: _focus[AuthField.password],
        isNew: create,
        helper: create ? 'At least 8 characters' : null,
        problem: _problems[AuthField.password],
        action: withCode ? TextInputAction.next : TextInputAction.done,
        onChanged: (_) => _forget(AuthField.password),
        onSubmitted: (_) => withCode
            ? _focus[AuthField.inviteCode]!.requestFocus()
            : unawaited(_submit()),
      ),
      if (withCode)
        field(
          AuthField.inviteCode,
          config == null ? 'Invite code, if you were given one' : 'Invite code',
        ),
      if (_failure != null)
        Semantics(
          liveRegion: true,
          child: Text(_failure!, style: s.bodyText.copyWith(color: s.error)),
        ),
    ];

    return FrontPage(
      child: AutofillGroup(
        // Only a sign-in that worked offers to save the password.
        onDisposeAction: AutofillContextAction.cancel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('NeuroPal', style: s.second),
            Semantics(
              header: true,
              child: Text(
                create ? 'Create an account' : 'Sign in',
                style: s.pageTitle,
              ),
            ),
            if (auth.notice != null && !create)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(auth.notice!, style: s.bodyText),
              ),
            const SizedBox(height: 24),
            for (final f in form) ...[f, const SizedBox(height: 20)],
            NpButton(
              label: _busy
                  ? (create ? 'Creating your account…' : 'Signing in…')
                  : (create ? 'Create account' : 'Sign in'),
              expand: true,
              onPressed: _busy ? null : _submit,
            ),
            const SizedBox(height: 4),
            if (canCreate)
              NpButton(
                label: create ? 'I have an account' : 'Create an account',
                kind: NpButtonKind.plain,
                onPressed: _busy ? null : _turn,
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'This server takes no new accounts.',
                  textAlign: TextAlign.center,
                  style: s.second,
                ),
              ),
            const SizedBox(height: 20),
            const _ServerLine(),
            Align(
              alignment: Alignment.centerLeft,
              child: Transform.translate(
                offset: const Offset(-8, 0),
                child: NpButton(
                  label: 'Look around without a server',
                  kind: NpButtonKind.plain,
                  onPressed: () =>
                      context.read<SettingsController>().setDemoMode(true),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _forget(AuthField f) {
    if (!_problems.containsKey(f)) return;
    setState(() => _problems = {..._problems}..remove(f));
  }
}

/// Before the app: one narrow column, and the calming steps, which need no
/// account and no network.
class FrontPage extends StatelessWidget {
  const FrontPage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (s.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      child: Hush(
        child: Scaffold(
          backgroundColor: s.surface,
          body: SafeArea(
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
                    child: NpButton(
                      label: 'Calm',
                      icon: Icons.spa_rounded,
                      kind: NpButtonKind.plain,
                      calm: true,
                      semanticLabel: 'Calm, open the calming steps',
                      onPressed: () => openCalm(context),
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 400),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ServerLine extends StatelessWidget {
  const _ServerLine();

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final backend = context.watch<Backend>();
    final name = serverName(backend.server);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(switch (backend.state) {
              BackendState.checking => 'Looking for $name…',
              BackendState.online => 'Server: $name',
              BackendState.offline => '$name can’t be reached.',
            }, style: s.second),
          ),
        ),
        NpButton(
          label: 'Change',
          kind: NpButtonKind.plain,
          semanticLabel: 'Change the server',
          onPressed: () => showNpSheet<void>(
            context,
            title: 'Server',
            builder: (sheet) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: ServerEditor(onSaved: () => Navigator.of(sheet).pop()),
            ),
          ),
        ),
      ],
    );
  }
}
