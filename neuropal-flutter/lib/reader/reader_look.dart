// How the page looks for a reader setting: its colours in this skin, the
// face it is set in, and the style sheets that carry the fonts.

import 'package:flutter/services.dart';

import 'core/reader_core.dart';
import 'reader_state.dart';

typedef ReaderFont = ({String id, String label, String family, String? preview});

/// The faces to choose from. [family] is the page's name for it, [preview]
/// the app's own (the picker shows each in its own face).
const List<ReaderFont> kReaderFonts = [
  (
    id: 'atkinson',
    label: 'Atkinson Hyperlegible',
    family: '"NP Atkinson", system-ui, sans-serif',
    preview: 'Atkinson Hyperlegible',
  ),
  (
    id: 'inter',
    label: 'Inter',
    family: '"NP Inter", system-ui, sans-serif',
    preview: 'Inter',
  ),
  (
    id: 'serif',
    label: 'Lora',
    family: '"NP Lora", Georgia, serif',
    preview: 'Lora',
  ),
  (
    id: 'mono',
    label: 'Hyperlegible Mono',
    family: '"NP Mono", ui-monospace, monospace',
    preview: 'Atkinson Hyperlegible Mono',
  ),
  (
    id: 'dyslexic',
    label: 'OpenDyslexic',
    family: '"NP OpenDyslexic", system-ui, sans-serif',
    preview: null,
  ),
];

/// The face for a setting; null = the book's own.
ReaderFont? fontFor(
  ReaderSettings settings, {
  required bool signal,
  required bool epub,
}) {
  if (settings.font == 'book' && epub) return null;
  final id = switch (settings.font) {
    'skin' || 'book' => signal ? 'atkinson' : 'inter',
    final own => own,
  };
  return kReaderFonts.firstWhere((f) => f.id == id);
}

/// The style sheet with a face inside it, for the chapter's own page.
Future<String> fontCss(ReaderFont font) =>
    rootBundle.loadString('assets/reader/font-${font.id}.css');

/// What draws the equations: a script of 270 KB and its style sheet with the
/// fonts, read once.
Future<({String script, String css})> mathKit() async => (
  script: await rootBundle.loadString('assets/reader/math.js'),
  css: await rootBundle.loadString('assets/reader/math.css'),
);

typedef PageColours = ({
  String background,
  String text,
  String dim,
  String link,
  bool dark,
});

/// The page's own colours, before the night's warmth.
PageColours pageColours(ReaderSettings settings, PageDress dress) {
  final own = kPageColours.firstWhere((c) => c.name == settings.page);
  final text = own.text;
  return (
    background: own.background ?? dress.background,
    text: text ?? dress.text,
    dim: own.dim ?? dress.dim,
    link: text ?? dress.link,
    dark: own.dark ?? dress.dark,
  );
}

double warmthNow(ReaderSettings settings, DateTime now) =>
    pageWarmth(settings.warmth, now.hour * 60 + now.minute);

/// The `look` of a `style` command.
Map<String, Object?> pageLook(
  ReaderSettings settings,
  PageDress dress, {
  required bool epub,
  required DateTime now,
}) {
  final c = pageColours(settings, dress);
  return {
    'colours': {
      'background': c.background,
      'text': c.text,
      'dim': c.dim,
      'link': c.link,
      'accent': dress.accent,
      'accentInk': dress.accentInk,
      'desk': dress.desk,
    },
    'dark': c.dark,
    'warmth': warmthNow(settings, now),
    'fontFamily': fontFor(settings, signal: dress.signal, epub: epub)?.family,
    'reduceMotion': dress.still,
  };
}
