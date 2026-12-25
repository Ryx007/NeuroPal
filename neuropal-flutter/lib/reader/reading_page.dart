// The reading page on the screen: assets/reader/page.html in one web view.
// It only carries messages: commands of the session in, events of the page
// out (packages/reader/page/host.js lists them).
//
// The page is on a short lead: no way to navigate, no files, no zoom, no
// inspection. When Android ends the process that draws it (memory, in the
// background), a new one is made and opens at the place.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../platform/phone.dart';
import '../platform/trace.dart';
import 'reader_session.dart';

/// Makes the widget that shows a session's page. Tests put their own in its
/// place: a web view can't run in them.
typedef ReadingPageBuilder =
    Widget Function(ReaderSession session, Color background);

Widget webReadingPage(ReaderSession session, Color background) =>
    WebReadingPage(session: session, background: background);

class WebReadingPage extends StatefulWidget {
  const WebReadingPage({
    super.key,
    required this.session,
    required this.background,
  });

  final ReaderSession session;

  /// The page's colour: what shows until there is text.
  final Color background;

  @override
  State<WebReadingPage> createState() => _WebReadingPageState();
}

class _WebReadingPageState extends State<WebReadingPage> implements ReaderPage {
  WebViewController? _web;
  bool _hello = false;

  /// A new number for every web view, so that a dead one's widget goes.
  int _life = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void didUpdateWidget(WebReadingPage old) {
    super.didUpdateWidget(old);
    if (old.background != widget.background) {
      unawaited(_web?.setBackgroundColor(widget.background));
    }
    if (!identical(old.session, widget.session)) {
      old.session.detach(this);
      if (_hello) widget.session.attach(this);
    }
  }

  @override
  void dispose() {
    widget.session.detach(this);
    super.dispose();
  }

  Future<void> _open() async {
    final life = ++_life;
    _hello = false;
    final web = WebViewController();
    await web.setJavaScriptMode(JavaScriptMode.unrestricted);
    await web.setBackgroundColor(widget.background);
    await web.enableZoom(false);
    await web.addJavaScriptChannel(
      'NP',
      onMessageReceived: (m) {
        if (life == _life) _event(m.message);
      },
    );
    final platform = web.platform;
    if (platform is AndroidWebViewController) {
      await AndroidWebViewController.enableDebugging(kDebugMode);
      await platform.setAllowFileAccess(false);
      await platform.setAllowContentAccess(false);
      await platform.setGeolocationEnabled(false);
      // The type size is the reader's own setting.
      await platform.setTextZoom(100);
      await platform.setOverScrollMode(WebViewOverScrollMode.never);
      await platform.setVerticalScrollBarEnabled(false);
      await platform.setHorizontalScrollBarEnabled(false);
      await const Phone().guardPage(platform.webViewIdentifier, () {
        if (mounted && life == _life) unawaited(_open());
      });
    }
    await web.loadFlutterAsset('assets/reader/page.html');
    if (mounted && life == _life) setState(() => _web = web);
  }

  void _event(String message) {
    final Object? m;
    try {
      m = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (!mounted || m is! Map) return;
    final event = m.cast<String, Object?>();
    trace(() => 'page: ${shortMessage(event)}');
    switch (event['type']) {
      case 'hello':
        _hello = true;
        widget.session.attach(this);
      case 'fault':
        debugPrint(
          'Reading page: ${event['message']} (line ${event['line']})',
        );
      default:
        widget.session.onPage(event);
    }
  }

  @override
  void send(PageMessage command) {
    final web = _web;
    if (web == null || !_hello) return;
    trace(() => 'to the page: ${shortMessage(command)}');
    unawaited(
      web.runJavaScript('npReceive(${jsonEncode(command)})').catchError((
        Object e,
      ) {
        debugPrint('Reading page: ${e.runtimeType} at ${command['type']}');
      }),
    );
  }

  /// Every touch on the page is the page's: it knows a tap from a swipe and
  /// a long press.
  static final Set<Factory<OneSequenceGestureRecognizer>> _touches = {
    Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
  };

  /// On Android the web view is a real view in the window, not a picture of
  /// one: swipes, selection and the screen reader are the system's own.
  static PlatformWebViewWidgetCreationParams _params(WebViewController web) =>
      web.platform is AndroidWebViewController
      ? AndroidWebViewWidgetCreationParams(
          controller: web.platform,
          gestureRecognizers: _touches,
          displayWithHybridComposition: true,
        )
      : PlatformWebViewWidgetCreationParams(
          controller: web.platform,
          gestureRecognizers: _touches,
        );

  @override
  Widget build(BuildContext context) {
    final web = _web;
    return ColoredBox(
      color: widget.background,
      child: web == null
          ? const SizedBox.expand()
          : WebViewWidget.fromPlatformCreationParams(
              key: ValueKey(_life),
              params: _params(web),
            ),
    );
  }
}
