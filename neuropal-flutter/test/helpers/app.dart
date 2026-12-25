// The whole app on a phone (or a window of another size) with a small
// library on a fake server, and what a person or a screen reader does with
// it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/app.dart';
import 'package:neuropal/calm/help_lines.dart';
import 'package:neuropal/library/document_picker.dart';
import 'package:neuropal/reader/reading_page.dart';
import 'package:neuropal/services.dart';
import 'package:neuropal/shell/page.dart';
import 'package:neuropal/shell/places.dart';
import 'package:neuropal/widgets/np_fields.dart';
import 'package:provider/provider.dart';

import 'fakes.dart';
import 'library.dart';
import 'reading.dart';

const phone = Size(412, 915);
const small = Size(360, 640);
const lying = Size(915, 412);
const tablet = Size(1024, 768);
const wide = Size(1280, 800);

const signalLook =
    '{"v":1,"skin":"signal","signal":{"acc":"#FF3D2E","base":"Graphite","motion":"Lively","field":"Chladni","brutality":2,"corners":"Soft","texture":"Grain","type":"Wide"}}';
const lightLook =
    '{"v":1,"skin":"classic","classic":{"theme":"light","accent":"cyan"}}';

class App {
  App(this.tester, this.library, this.services);
  final WidgetTester tester;
  final FakeLibrary library;
  final AppServices services;
  final FakePhoneDialer dialer = FakePhoneDialer();
  final FakeDocumentPicker picker = FakeDocumentPicker();

  static Future<App> open(
    WidgetTester tester, {
    Size size = phone,
    double text = 1,
    bool screenReader = false,
    String? look,
    void Function(FakeLibrary library)? arrange,
    void Function(AppServices services)? before,
    ReadingPageBuilder? page,
  }) async {
    dress(tester, size: size, text: text, screenReader: screenReader);
    final library = FakeLibrary();
    if (look != null) library.prefs = {'np.appearance': look};
    arrange?.call(library);
    final services = (await tester.runAsync(library.services))!;
    before?.call(services);
    final app = App(tester, library, services);
    await app.start(page: page);
    return app;
  }

  /// The window, and what the phone is set to.
  static void dress(
    WidgetTester tester, {
    required Size size,
    double text = 1,
    bool screenReader = false,
  }) {
    quietPhone(tester, size: size);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(
          disableAnimations: true,
          accessibleNavigation: screenReader,
        );
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> start({ReadingPageBuilder? page}) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<PhoneDialer>.value(value: dialer),
          Provider<DocumentPicker>.value(value: picker),
        ],
        child: NeuroPalApp(
          services: services,
          readingPage:
              page ?? (session, _) => FakeReadingPage(session: session),
        ),
      ),
    );
    await settle();
  }

  BuildContext get context => tester.element(find.byType(Scaffold).first);
  Shell get shell => context.read<Shell>();

  Future<void> settle() async {
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
  }

  /// What scrolls the page that is open.
  Finder get page => find
      .descendant(
        of: find.byType(NpPage).last,
        matching: find.byType(Scrollable),
      )
      .first;

  /// Scrolls the page until [what] is there.
  Future<void> reach(Finder what) async {
    if (what.evaluate().isEmpty) {
      await tester.scrollUntilVisible(what, 200, scrollable: page);
    }
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
  }

  Future<void> tap(Finder what) async {
    await reach(what);
    await tester.tap(what);
    await settle();
  }

  Future<void> type(Finder field, String text) async {
    await tester.enterText(field, text);
    await settle();
  }

  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await settle();
  }

  Future<void> go(Place place) async {
    shell.go(place);
    await settle();
  }

  Future<void> later(Duration time) async {
    library.now = library.now.add(time);
    await tester.pump(time);
    await settle();
  }
}

/// By its name for a screen reader.
Finder named(Pattern label) => find.bySemanticsLabel(label);

/// The text field under this name.
Finder field(String label) => find.descendant(
  of: find.byWidgetPredicate((w) => w is NpTextField && w.label == label),
  matching: find.byType(TextField),
);

/// A test that takes the app down at its end: nothing may be left ticking.
void screenTest(String what, Future<void> Function(WidgetTester tester) body) =>
    testWidgets(what, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
