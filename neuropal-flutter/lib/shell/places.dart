// The ways around: four places in a bar that is always there, each with its
// own stack of pages, and two things that take the whole window over
// whatever is open: the reader, and Calm.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../pal/pal_logic.dart' show PalTool;
import '../reader/reader_host.dart';

enum Place { home, library, pal, settings }

abstract final class Routes {
  static const reader = '/reader';
  static const calm = '/calm';
}

class Shell extends ChangeNotifier {
  Place _place = Place.home;
  Place get place => _place;

  final Map<Place, GlobalKey<NavigatorState>> pages = {
    for (final p in Place.values) p: GlobalKey<NavigatorState>(),
  };

  /// The place one is in already: back to its first page.
  void go(Place place) {
    if (place == _place) {
      pages[place]!.currentState?.popUntil((r) => r.isFirst);
      return;
    }
    _place = place;
    notifyListeners();
  }

  /// The tool Pal's page opens with, when it was asked for one.
  PalTool? _palTool;
  PalTool? takePalTool() {
    final tool = _palTool;
    _palTool = null;
    return tool;
  }

  void goPal([PalTool? tool]) {
    _palTool = tool;
    go(Place.pal);
    if (tool != null) notifyListeners();
  }

  /// Opens a page inside a place.
  void open(Place place, WidgetBuilder page) {
    if (place != _place) go(place);
    void push() => pages[place]!.currentState?.push(
      MaterialPageRoute<void>(builder: page),
    );
    // A place that was never seen gets its pages with the next frame.
    if (pages[place]!.currentState != null) {
      push();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => push());
    }
  }

  /// Back: out of what is open in this place, else home.
  Future<void> back() async {
    final open = pages[_place]!.currentState;
    if (open != null && await open.maybePop()) return;
    go(Place.home);
  }

  /// Another person signs in: at the beginning.
  void reset() {
    for (final p in pages.values) {
      p.currentState?.popUntil((r) => r.isFirst);
    }
    _place = Place.home;
    notifyListeners();
  }
}

/// The calming steps, from anywhere. A voice that is reading waits.
void openCalm(BuildContext context) {
  context.read<ReaderHost?>()?.session?.pause();
  final root = Navigator.of(context, rootNavigator: true);
  root.popUntil((r) => r is PageRoute); // the sheet it was asked for in
  root.pushNamed(Routes.calm);
}

void openReader(
  BuildContext context,
  DocumentSummary doc, {
  bool ask = false,
  bool listen = false,
}) {
  context.read<ReaderHost>().open(doc, ask: ask, listen: listen);
  Navigator.of(context, rootNavigator: true).pushNamed(Routes.reader);
}
