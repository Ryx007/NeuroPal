// The whole app with a document open in the reader, its page a stand-in.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/reader/reader_host.dart';
import 'package:neuropal/reader/reader_session.dart';
import 'package:neuropal/services.dart';
import 'package:neuropal/shell/places.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'library.dart';
import 'reading.dart';

export 'app.dart';

class Reading {
  Reading(this.app, this.page);
  final App app;
  final FakePage page;

  WidgetTester get tester => app.tester;
  FakeLibrary get library => app.library;
  AppServices get services => app.services;
  ReaderHost get host => app.context.read<ReaderHost>();
  ReaderSession get r => host.session!;

  static Future<Reading> open(
    WidgetTester tester, {
    String id = textId,
    Size size = phone,
    double text = 1,
    bool screenReader = false,
    void Function(FakeLibrary library)? arrange,
  }) async {
    late FakePage page;
    final app = await App.open(
      tester,
      size: size,
      text: text,
      screenReader: screenReader,
      arrange: arrange,
      page: (session, _) =>
          FakeReadingPage(session: session, onPage: (p) => page = p),
    );
    openReader(app.context, app.library.doc(id));
    await app.settle();
    return Reading(app, page);
  }

  /// The page's own state: another one is another web view.
  State get pageState =>
      tester.state(find.byType(FakeReadingPage, skipOffstage: false));

  Future<void> settle() => app.settle();
  Future<void> back() => app.back();

  Future<void> tap(Finder what) async {
    await tester.tap(what);
    await settle();
  }

  Future<void> tapMiddle() async {
    page.tap();
    await settle();
  }
}
