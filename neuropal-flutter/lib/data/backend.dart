// The connection to the NeuroPal server (Node/Express).
//
// ONE SERVER AT A TIME: the one this build knows ([kDefaultServer]) or the
// one the person typed. The app never moves to another by itself: another
// server is another account and another day, and an address that happens to
// answer on this network may be anybody's.
//
// SIGN-IN: every request carries `Authorization: Bearer <token>` with the
// session saved for THAT server (session_store.dart); a token never goes to
// another address. A 401 from a data route is reported through
// [Backend.onUnauthorized] (lib/auth/auth_controller.dart listens), except
// for a background request (day sync): that 401 goes to its caller only.
// A single-user LOCAL_MODE server simply needs no token.
//
// ONLINE OR NOT is what the last request found. A failed one asks /healthz
// before the app calls itself offline, and [watch] asks again while it is.

import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException, TlsException;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'server_address.dart';
import 'session_store.dart';

enum BackendState { checking, online, offline }

/// Any failed backend call. [unreachable] = no response at all (network),
/// as opposed to the backend answering with an error.
class ApiException implements Exception {
  const ApiException(
    this.message, {
    this.status,
    this.unreachable = false,
    this.retryAfterSec,
    this.timedOut = false,
  });

  final String message;
  final int? status;
  final bool unreachable;

  /// From a 429 answer: seconds until the server takes another try.
  final int? retryAfterSec;

  /// No answer in time (always [unreachable] too): the server may be there
  /// but slow, which Pal words differently from "offline".
  final bool timedOut;

  @override
  String toString() => message;
}

/// An upload stopped by its own cancel trigger (the person tapped Cancel,
/// or the session ended): not a failure to report.
class UploadCancelled implements Exception {
  const UploadCancelled();

  @override
  String toString() => 'The upload was cancelled.';
}

class Backend extends ChangeNotifier {
  Backend({
    required this.prefs,
    http.Client? client,
    this.defaultServer = kDefaultServer,
    this.probeTimeout = const Duration(seconds: 6),
    SessionStore? sessions,
  }) : _client = client ?? http.Client(),
       sessions = sessions ?? SessionStore.memory() {
    final saved = prefs.getString(_kCustom);
    if (saved != null) _custom = parseServerAddress(saved).base;
  }

  static const _kCustom = 'np.backend.override';

  final SharedPreferences prefs;
  final http.Client _client;
  final String defaultServer;
  final Duration probeTimeout;

  /// The sign-in token saved per server (sent with every request to it).
  final SessionStore sessions;

  /// Called when a server answers 401 to a data request: the session is
  /// over, or there never was one. [token] is the one the request carried
  /// (null = none). The sign-in calls under /api/auth/ report their own
  /// 401s ("wrong password") to their caller and never come here.
  void Function(String server, String? token)? onUnauthorized;

  String? _custom;
  BackendState _state = BackendState.checking;
  String? _problem;
  Future<void>? _probing;
  Timer? _again;
  int _misses = 0;
  bool _watching = false;
  bool _disposed = false;

  BackendState get state => _state;
  bool get isOnline => _state == BackendState.online;

  /// The base address every request goes to.
  String get server => _custom ?? defaultServer;

  /// The address the person typed, or null.
  String? get customServer => _custom;

  /// Why the server didn't answer, in words ("timed out").
  String? get problem => _problem;

  /// Uses another server from now on (null or empty: this build's own).
  /// Returns a sentence when the address can't be used.
  Future<String?> setServer(String? raw) async {
    String? next;
    if (raw != null && raw.trim().isNotEmpty) {
      final parsed = parseServerAddress(raw);
      if (parsed.base == null) return parsed.problem;
      next = parsed.base == defaultServer ? null : parsed.base;
    }
    if (next != _custom) {
      _custom = next;
      _state = BackendState.checking;
      _problem = null;
      _notify();
      if (next == null) {
        await prefs.remove(_kCustom);
      } else {
        await prefs.setString(_kCustom, next);
      }
    }
    await probe();
    return null;
  }

  /// Asks the server whether it is there. Concurrent calls share one check;
  /// when the address changed meanwhile, the new one is asked too.
  Future<void> probe() => _probing ??= _probe().whenComplete(() {
    _probing = null;
  });

  /// The person asks (Try again): shows that it is being looked at.
  Future<void> retry() {
    if (_state == BackendState.offline) _settle(BackendState.checking, null);
    return probe();
  }

  Future<void> _probe() async {
    _again?.cancel();
    while (!_disposed) {
      final asked = server;
      final problem = await _ask(asked);
      if (asked != server) continue;
      if (problem == null) {
        _found(asked);
      } else {
        _misses += 1;
        _settle(BackendState.offline, problem);
        _askAgain();
      }
      return;
    }
  }

  /// Null when a NeuroPal server answers at [base], else why not.
  Future<String?> _ask(String base) async {
    try {
      final res = await _client
          .get(Uri.parse('$base/healthz'))
          .timeout(probeTimeout);
      if (res.statusCode != 200) return 'answered HTTP ${res.statusCode}';
      final body = jsonDecode(res.body);
      return body is Map && body['status'] == 'ok'
          ? null
          : 'not a NeuroPal server';
    } on TimeoutException {
      return 'timed out';
    } on FormatException {
      return 'not a NeuroPal server';
    } on Object catch (e) {
      return describeNetworkError(e, host: Uri.tryParse(base)?.host);
    }
  }

  void _found(String base) {
    if (base != server) return;
    _misses = 0;
    _again?.cancel();
    _settle(BackendState.online, null);
  }

  void _settle(BackendState state, String? problem) {
    if (state == _state && problem == _problem) return;
    _state = state;
    _problem = problem;
    _notify();
  }

  /// While the app is in front: look for the server again until it answers.
  void watch(bool on) {
    _watching = on;
    if (on) {
      if (_state != BackendState.online) unawaited(probe());
    } else {
      _again?.cancel();
    }
  }

  void _askAgain() {
    if (!_watching || _disposed) return;
    final seconds = math.min(60, 5 * math.pow(2, math.min(_misses, 5) - 1));
    _again = Timer(Duration(seconds: seconds.toInt()), () => probe());
  }

  /// A short human description of a low-level network error. [host] (the
  /// address tried) picks the hint for a name that can't be found.
  static String describeNetworkError(Object e, {String? host}) {
    if (e is TlsException) return 'secure connection failed';
    final text = switch (e) {
      SocketException(:final osError, :final message) =>
        osError?.message ?? message,
      http.ClientException(:final message) => message,
      FormatException() => 'unexpected response',
      _ => e.toString(),
    };
    final lower = text.toLowerCase();
    if (lower.contains('refused')) return 'connection refused';
    if (lower.contains('failed host lookup') ||
        lower.contains('no address associated')) {
      // Only a Tailscale name needs Tailscale; any other name needs internet.
      return host == null || host.endsWith('.ts.net')
          ? 'name not found (is Tailscale on?)'
          : 'name not found (is the phone online?)';
    }
    if (lower.contains('unreachable')) return 'network unreachable';
    if (lower.contains('timed out')) return 'timed out';
    return text.isEmpty ? 'no response' : text;
  }

  // ---- requests ---------------------------------------------------------
  //
  // [server] pins a request to that base address (whoever holds a session,
  // a document or an upload of one server must go on talking to it);
  // without it the current one is used.

  Future<Object?> getJson(String path, {Duration? timeout, String? server}) =>
      _send('GET', path, timeout: timeout, server: server);

  /// [background]: a request the person didn't make (day sync). Its 401 is
  /// only thrown to the caller, never reported to [onUnauthorized]: a
  /// background request never signs anyone out by itself.
  Future<Object?> postJson(
    String path,
    Object? body, {
    Duration? timeout,
    String? server,
    bool background = false,
  }) => _send(
    'POST',
    path,
    body: body,
    timeout: timeout,
    server: server,
    background: background,
  );

  Future<Object?> patchJson(
    String path,
    Object? body, {
    Duration? timeout,
    String? server,
  }) => _send('PATCH', path, body: body, timeout: timeout, server: server);

  Future<Object?> putJson(
    String path,
    Object? body, {
    Duration? timeout,
    String? server,
  }) => _send('PUT', path, body: body, timeout: timeout, server: server);

  Future<Object?> deleteJson(
    String path, {
    Duration? timeout,
    String? server,
  }) => _send('DELETE', path, timeout: timeout, server: server);

  /// A file (a page picture, a cover, a book's chapter) as it is.
  Future<({Uint8List bytes, String type})> getBytes(
    String path, {
    Duration? timeout,
    String? server,
  }) async {
    final base = server ?? this.server;
    final token = sessions.tokenFor(base);
    final res = await _request('GET', path, base, token, timeout: timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _answer(res, base, token, path);
    }
    return (bytes: res.bodyBytes, type: res.headers['content-type'] ?? '');
  }

  Future<Object?> _send(
    String method,
    String path, {
    Object? body,
    Duration? timeout,
    String? server,
    bool background = false,
  }) async {
    final base = server ?? this.server;
    // This server's own session, never another server's.
    final token = sessions.tokenFor(base);
    final res = await _request(
      method,
      path,
      base,
      token,
      body: body,
      timeout: timeout,
    );
    return _answer(res, base, token, path, background: background);
  }

  Future<http.Response> _request(
    String method,
    String path,
    String base,
    String? token, {
    Object? body,
    Duration? timeout,
  }) async {
    final limit = timeout ?? const Duration(seconds: 20);
    final request = http.Request(method, Uri.parse('$base$path'))
      ..headers['Accept'] = 'application/json';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      final streamed = await _client.send(request).timeout(limit);
      final res = await http.Response.fromStream(streamed).timeout(limit);
      // (a 5xx can come from what stands in front of the server)
      if (res.statusCode < 500) _found(base);
      return res;
    } on Object catch (e) {
      // No answer at all: find out whether the server is there.
      if (base == this.server) unawaited(probe());
      throw _unreachable(base, e, limit);
    }
  }

  ApiException _unreachable(String base, Object e, Duration limit) {
    final late = e is TimeoutException;
    final why = late
        ? 'no answer in ${limit.inSeconds} s'
        : describeNetworkError(e, host: Uri.tryParse(base)?.host);
    return ApiException(
      'Can’t reach ${serverName(base)} ($why).',
      unreachable: true,
      timedOut: late,
    );
  }

  /// Sends one file as multipart/form-data (field [field], plus [fields])
  /// to POST [path] and returns the decoded answer, like [postJson]: the
  /// same session header and the same 401 rule.
  ///
  /// [onProgress] hears the bytes handed to the connection so far. The
  /// request is aborted when [cancel] completes ([UploadCancelled]), and
  /// when nothing moves for [stall] (a timed-out [ApiException]): a big
  /// book over a slow line can take many minutes, so there is no overall
  /// limit, only one on silence. [server] pins it to that address and its
  /// session (the account that started it).
  Future<Object?> uploadFile(
    String path, {
    required String field,
    required String filename,
    required int length,
    required Stream<List<int>> bytes,
    Map<String, String> fields = const {},
    void Function(int sent, int total)? onProgress,
    Future<void>? cancel,
    String? server,
    Duration stall = const Duration(seconds: 60),
  }) async {
    final base = server ?? this.server;
    final abort = Completer<void>();
    var cancelled = false;
    var stalled = false;
    Timer? stallTimer;
    void stop() {
      if (!abort.isCompleted) abort.complete();
    }

    unawaited(
      cancel?.then((_) {
        cancelled = true;
        stop();
      }),
    );
    void armStall() {
      stallTimer?.cancel();
      stallTimer = Timer(stall, () {
        stalled = true;
        stop();
      });
    }

    var sent = 0;
    // Reading the file itself can fail too (it moved, or the app it came
    // from took it back): that is the caller's error, not the network's.
    Object? readError;
    final counted = bytes.transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (chunk, sink) {
          sent += chunk.length;
          armStall();
          onProgress?.call(sent, length);
          sink.add(chunk);
        },
        handleError: (error, stackTrace, sink) {
          readError ??= error;
          sink.addError(error, stackTrace);
        },
      ),
    );
    final request =
        http.AbortableMultipartRequest(
            'POST',
            Uri.parse('$base$path'),
            abortTrigger: abort.future,
          )
          ..headers['Accept'] = 'application/json'
          ..fields.addAll(fields)
          ..files.add(
            http.MultipartFile(field, counted, length, filename: filename),
          );
    final token = sessions.tokenFor(base);
    if (token != null) request.headers['Authorization'] = 'Bearer $token';

    final http.Response res;
    try {
      if (cancelled) throw const UploadCancelled();
      armStall();
      final streamed = await _client.send(request);
      // The whole file is out; the server answers once it has stored it.
      armStall();
      res = await http.Response.fromStream(streamed);
    } on Object catch (e) {
      if (cancelled) throw const UploadCancelled();
      final failedRead = readError;
      if (failedRead != null) throw failedRead;
      if (base == this.server) unawaited(probe());
      throw _unreachable(base, stalled ? TimeoutException(null) : e, stall);
    } finally {
      stallTimer?.cancel();
    }
    return _answer(res, base, token, path);
  }

  /// A response → its decoded JSON, or an [ApiException] in words (and the
  /// 401 rule: a refused data request ends the session, unless it was a
  /// [background] one).
  Object? _answer(
    http.Response res,
    String base,
    String? token,
    String path, {
    bool background = false,
  }) {
    // Decode the bytes as UTF-8 ourselves (big documents, non-Latin text).
    final hasBody = res.bodyBytes.isNotEmpty;
    Object? decoded;
    if (hasBody) {
      try {
        decoded = jsonDecode(utf8.decode(res.bodyBytes));
      } on FormatException {
        decoded = null;
      }
    }
    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (hasBody && decoded == null) {
        throw ApiException(
          'The server sent an unreadable reply.',
          status: res.statusCode,
        );
      }
      return decoded;
    }
    if (res.statusCode == 401 && !background && !path.startsWith('/api/auth/')) {
      onUnauthorized?.call(base, token);
    }
    final error = decoded is Map ? decoded : const {};
    final message = error['error'] is String
        ? error['error'] as String
        : 'The server answered HTTP ${res.statusCode}.';
    final retry = error['retryAfterSec'];
    throw ApiException(
      message,
      status: res.statusCode,
      retryAfterSec: retry is num
          ? retry.ceil()
          : int.tryParse(res.headers['retry-after'] ?? ''),
    );
  }

  /// One sentence for banners.
  String offlineMessage() {
    final why = _problem;
    return 'Can’t reach ${serverName(server)}${why == null ? '' : ' ($why)'}.';
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _again?.cancel();
    _client.close();
    super.dispose();
  }
}
