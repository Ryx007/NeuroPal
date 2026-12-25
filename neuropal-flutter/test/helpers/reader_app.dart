// The whole app with a document open in the reader, its page a stand-in.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/app.dart';
import 'package:neuropal/app_routes.dart';
import 'package:neuropal/reader/reader_host.dart';
import 'package:neuropal/reader/reader_session.dart';
import 'package:neuropal/services.dart';
import 'package:provider/provider.dart';

import 'fakes.dart';
import 'library.dart';
import 'reading.dart';

const phone = Size(412, 915);
const small = Size(360, 640);
const lying = Size(915, 412);
const tablet = Size(1280, 800);

class Reading {
  Reading(this.tester, this.library, this.services);
  final WidgetTester tester;
  final FakeLibrary library;
  final AppServices services;
  late FakePage page;

  ReaderHost get host =>
      tester.element(find.byType(Scaffold).first).read<ReaderHost>();
  ReaderSession get r => host.session!;

  static Future<Reading> open(
    WidgetTester tester, {
    String id = textId,
    Size size = phone,
    double text = 1,
    bool screenReader = false,
    void Function(FakeLibrary library)? arrange,
  }) async {
    quietPhone(tester, size: size);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(
          disableAnimations: true,
          accessibleNavigation: screenReader,
        );
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final library = FakeLibrary();
    arrange?.call(library);
    final services = await tester.runAsync(library.services);
    final reading = Reading(tester, library, services!);
    await tester.pumpWidget(
      NeuroPalApp(
        services: services,
        readingPage: (session, _) =>
            FakeReadingPage(session: session, onPage: (p) => reading.page = p),
      ),
    );
    await tester.pumpAndSettle();
    reading.host.open(library.doc(id));
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .pushNamed(AppRoutes.reader);
    await reading.settle();
    return reading;
  }

  Future<void> settle() async {
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
  }

  Future<void> tapMiddle() async {
    page.tap();
    await settle();
  }

  Future<void> tap(Finder what) async {
    await tester.tap(what);
    await settle();
  }

  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await settle();
  }
}

Finder named(String label) => find.bySemanticsLabel(label);

/// A test that takes the app down at its end: nothing may be left ticking.
void screenTest(String what, Future<void> Function(WidgetTester tester) body) =>
    testWidgets(what, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
