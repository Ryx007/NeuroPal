// The look follows the account, both ways, by the rules of the web and Expo
// apps (GET/PUT /api/me/appearance):
//   * a session starts: the server's copy is taken when it is newer, or when
//     this phone's was never changed; otherwise this phone's goes up;
//   * a change while signed in goes up about a second later;
//   * 409 (the server holds a newer copy): that copy is taken;
//   * offline, or a server without the route: this phone's copy stays, and
//     goes up when the server is back.
// Nothing is sent before the server's copy has been read: the object holds
// the look, Pal and Home together, and what wasn't changed here is taken
// from the copy that was read (mergeLook).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../auth/auth_controller.dart';
import '../data/backend.dart';
import 'appearance.dart';
import 'appearance_controller.dart';

/// [local] with every part that wasn't changed here since [base] (what the
/// server had last; the defaults on a new phone) taken from [remote].
Appearance mergeLook(Appearance local, Appearance remote, Appearance? base) {
  final from = (base ?? Appearance.initial()).toJson();
  final mine = local.toJson();
  final theirs = remote.toJson();
  return normalizeAppearance({
    for (final key in mine.keys)
      key: key != 'updatedAt' && deepEquals(mine[key], from[key])
          ? theirs[key]
          : mine[key],
  });
}

/// Compares decoded JSON.
bool deepEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && deepEquals(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

class LookSync {
  LookSync({required this.look, required this.backend, required this.auth});

  static const _path = '/api/me/appearance';

  final AppearanceController look;
  final Backend backend;
  final AuthController auth;

  /// The copy last seen on the server, for this account.
  Appearance? _base;
  String? _account;
  Appearance? _seen;
  Timer? _soon;
  Future<void>? _running;
  bool _again = false;
  bool _pending = false;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    _seen = look.appearance;
    look.addListener(_onLook);
    auth.addListener(_onAccount);
    backend.addListener(_onBackend);
    _onAccount();
  }

  void stop() {
    if (!_started) return;
    _started = false;
    _soon?.cancel();
    look.removeListener(_onLook);
    auth.removeListener(_onAccount);
    backend.removeListener(_onBackend);
  }

  String? get _who {
    final id = auth.hasAccess ? auth.user?.id : null;
    return id == null ? null : '${auth.server}|$id';
  }

  void _onAccount() {
    final who = _who;
    if (who == _account) return;
    _account = who;
    _base = null;
    _pending = who != null;
    if (who != null) unawaited(sync());
  }

  void _onBackend() {
    if (_pending && backend.isOnline) unawaited(sync());
  }

  void _onLook() {
    if (identical(look.appearance, _seen)) return; // what sync just took
    _seen = look.appearance;
    if (_account == null) return;
    _pending = true;
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 1), () => unawaited(sync()));
  }

  Future<void> sync() {
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _run().whenComplete(() {
      _running = null;
      if (_again && _started) {
        _again = false;
        unawaited(sync());
      }
    });
  }

  Future<void> _run() async {
    final who = _account;
    if (who == null) return;
    final server = auth.server;
    bool live() => _started && _account == who;
    try {
      final remote = _copy(await backend.getJson(_path, server: server));
      if (!live()) return;
      final local = look.appearance;
      if (remote != null && !_newer(local, remote)) {
        _take(remote);
        return;
      }
      if (local.updatedAt == null) {
        _base = remote; // never changed here: nothing to send
        _pending = false;
        return;
      }
      final body = remote == null ? local : mergeLook(local, remote, _base);
      Object? answer;
      try {
        answer = await backend.putJson(_path, {
          'appearance': body.toJson(),
        }, server: server);
      } on ApiException catch (e) {
        if (e.status != 409) rethrow;
        _again = true; // another device was faster: read that one first
        return;
      }
      if (!live()) return;
      final saved = _copy(answer) ?? body;
      if (identical(look.appearance, local)) {
        _take(saved);
      } else {
        _base = saved; // changed again meanwhile: that goes up next
        _again = true;
      }
    } on ApiException catch (e) {
      // A server without the route has nothing to follow.
      if (e.status == 404) _pending = false;
    }
  }

  static Appearance? _copy(Object? json) {
    final a = json is Map ? json['appearance'] : null;
    return a is Map ? normalizeAppearance(a) : null;
  }

  static bool _newer(Appearance local, Appearance remote) {
    final mine = DateTime.tryParse(local.updatedAt ?? '');
    final theirs = DateTime.tryParse(remote.updatedAt ?? '');
    return mine != null && (theirs == null || mine.isAfter(theirs));
  }

  void _take(Appearance copy) {
    _base = copy;
    _pending = false;
    look.adopt(copy);
    _seen = look.appearance;
  }

  @visibleForTesting
  bool get pending => _pending;
}
