// The reader: the page, and around it only what is needed now
// (docs/READER-UX.md). reader_session.dart decides what happens; this puts it
// on the screen and passes on what the person does.
//
// The frame has the same three parts in every size of window: a slot above,
// the stage with a slot beside it, a slot below. A phone leaves the slots
// empty and lays its bars over the stage, so the reading page (a web view)
// keeps its place in the tree when the phone is turned.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_routes.dart';
import '../ask/ask_panel.dart';
import '../platform/phone.dart';
import '../services.dart';
import '../study/study_panel.dart';
import '../theme/css_color.dart';
import '../theme/np_style.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import '../widgets/np_sheet.dart';
import '../widgets/size_reporter.dart';
import 'core/reader_core.dart';
import 'original_pages.dart';
import 'panels/contents_panel.dart';
import 'panels/display_panel.dart';
import 'panels/small_panels.dart';
import 'reader_bars.dart';
import 'reader_host.dart';
import 'reader_look.dart';
import 'reader_session.dart';
import 'reader_states.dart';
import 'reading_page.dart';
import 'selection_bar.dart';

/// Below this height the bars are one slim row.
const double _low = 480;

/// From this width a panel stands beside the page.
const double _roomForPanel = 840;
const double _panelWidth = 400;

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key});

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  late final ReaderHost _host = context.read<ReaderHost>();
  late final AppServices _services = context.read<AppServices>();
  late final ReaderSession? _session = _host.session;
  final FocusNode _focus = FocusNode(debugLabel: 'Reader');

  /// The panel beside the page.
  final ValueNotifier<ReaderPanel?> _beside = ValueNotifier(null);

  /// The highlight whose note is open.
  String? _noteOn;
  bool _wide = false;
  bool _mouse = false;

  // How tall what lies over the stage is.
  double _zone = 64;
  double _skimTop = 64;
  double _skimBottom = 150;

  @override
  void initState() {
    super.initState();
    final r = _session;
    if (r == null) return;
    r
      ..onOpen = _openNamed
      ..onLink = _follow;
    _services.settings.addListener(_setPhone);
    r.voice.addListener(_setPhone);
    _setPhone();
    final tracker = RendererBinding.instance.mouseTracker;
    _mouse = tracker.mouseIsConnected;
    tracker.addListener(_lookForMouse);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final asked = _host.takeAsked();
      if (mounted && asked != null) _openNamed(asked);
    });
  }

  @override
  void dispose() {
    final r = _session;
    if (r != null) {
      r
        ..onOpen = null
        ..onLink = null;
      r.voice.removeListener(_setPhone);
      _services.settings.removeListener(_setPhone);
      RendererBinding.instance.mouseTracker.removeListener(_lookForMouse);
      unawaited(const Phone().setBrightness(null));
      unawaited(const Phone().takeVolumeKeys(null));
      // The voice goes on in the other screens; a book that is only open
      // is closed.
      scheduleMicrotask(() {
        if (identical(_host.session, r) && !r.voice.value.on) _host.close();
      });
    }
    _beside.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _lookForMouse() {
    final now = RendererBinding.instance.mouseTracker.mouseIsConnected;
    if (now != _mouse && mounted) setState(() => _mouse = now);
  }

  double? _brightness;
  bool _keys = false;

  /// The brightness and the volume keys are the reader's while it is open.
  void _setPhone() {
    final settings = _services.settings;
    if (settings.brightness != _brightness) {
      _brightness = settings.brightness;
      unawaited(const Phone().setBrightness(_brightness));
    }
    // While the voice reads they change how loud it is.
    final keys = settings.reader.volumeKeys && !_session!.isSpeaking;
    if (keys != _keys) {
      _keys = keys;
      unawaited(const Phone().takeVolumeKeys(keys ? _session.turn : null));
    }
  }

  // ---- what opens ----------------------------------------------------------------------

  void _openNamed(String name) {
    if (!mounted) return;
    if (name == 'calm') return _calm();
    if (name == 'note') {
      _noteOn = _session!.noteTarget();
      if (_noteOn == null) return;
    }
    _open(ReaderPanel.values.byName(name));
  }

  void _open(ReaderPanel panel) {
    if (_wide && panel.beside) {
      _beside.value = _beside.value == panel ? null : panel;
      return;
    }
    unawaited(
      showNpSheet<void>(
        context,
        title: panel.title,
        heightFactor: panel.height,
        dim: panel != ReaderPanel.display,
        builder: (sheet) => _WithToast(
          session: _session!,
          child: _panel(
            panel,
            done: () {
              if (sheet.mounted) Navigator.of(sheet).pop();
            },
            gone: () {
              if (sheet.mounted) Navigator.of(sheet).pop();
            },
          ),
        ),
      ),
    );
  }

  /// [done] closes the panel; [gone]: the page moved, so a panel over it
  /// closes and one beside it stays.
  Widget _panel(
    ReaderPanel panel, {
    required VoidCallback done,
    required VoidCallback gone,
  }) {
    final r = _session!;
    Future<bool> cite(source) async {
      final found = await r.cite(source);
      if (found) gone();
      return found;
    }

    return switch (panel) {
      ReaderPanel.more => MorePanel(
        session: r,
        open: (next) {
          done();
          _open(next);
        },
        onCalm: () {
          done();
          _calm();
        },
        onDone: done,
      ),
      ReaderPanel.contents => ContentsPanel(session: r, onGo: gone),
      ReaderPanel.search => SearchPanel(session: r, onGo: gone),
      ReaderPanel.display => DisplayPanel(
        session: r,
        dress: _dress(NpStyle.of(context)),
      ),
      ReaderPanel.ask => AskPanel(id: r.id, source: r.source, onCite: cite),
      ReaderPanel.study => StudyPanel(
        id: r.id,
        source: r.source,
        shelf: r.shelf,
        sentenceHere: r.sentenceHere,
        onCite: cite,
      ),
      ReaderPanel.recap => RecapPanel(session: r, onGo: gone),
      ReaderPanel.about => AboutPanel(session: r),
      ReaderPanel.goTo => GoToPanel(session: r, onGo: done),
      ReaderPanel.note => NotePanel(session: r, mark: _noteOn!, onDone: done),
      ReaderPanel.speed => SpeedPanel(session: r),
      ReaderPanel.sleep => SleepPanel(session: r, onDone: done),
      ReaderPanel.voice => VoicePanel(session: r, onDone: done),
    };
  }

  void _calm() {
    _session!.pause();
    unawaited(Navigator.of(context).pushNamed(AppRoutes.calm));
  }

  void _follow(Uri link) =>
      unawaited(launchUrl(link, mode: LaunchMode.externalApplication));

  void _leave() => unawaited(Navigator.of(context).maybePop());

  /// Out of the reader, whatever is open in it.
  void _toLibrary() => Navigator.of(context).pop();

  /// Closes the innermost thing that is open. False when nothing is.
  bool _back() {
    if (_session!.selection.value == null && _beside.value != null) {
      _beside.value = null;
      return true;
    }
    return _session.escape();
  }

  // ---- keys ----------------------------------------------------------------------------------

  static final Map<LogicalKeyboardKey, String> _named = {
    LogicalKeyboardKey.arrowLeft: 'ArrowLeft',
    LogicalKeyboardKey.arrowRight: 'ArrowRight',
    LogicalKeyboardKey.arrowUp: 'ArrowUp',
    LogicalKeyboardKey.arrowDown: 'ArrowDown',
    LogicalKeyboardKey.pageUp: 'PageUp',
    LogicalKeyboardKey.pageDown: 'PageDown',
    LogicalKeyboardKey.home: 'Home',
    LogicalKeyboardKey.end: 'End',
    LogicalKeyboardKey.enter: 'Enter',
    LogicalKeyboardKey.space: ' ',
    LogicalKeyboardKey.escape: 'Escape',
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final board = HardwareKeyboard.instance;
    if (board.isControlPressed || board.isAltPressed || board.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final focused = FocusManager.instance.primaryFocus?.context?.widget;
    if (focused is EditableText) return KeyEventResult.ignored;
    final named = _named[e.logicalKey];
    // A focused button keeps Space, Enter and the arrows.
    if (named != null &&
        named != 'Escape' &&
        !named.startsWith('Page') &&
        !_focus.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    if (named == 'Escape') {
      return _back() ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    final key = named ?? e.character;
    if (key == null || (key.length == 1 && key != ' ' && e is KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    return _session!.key(key, shift: board.isShiftPressed)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  // ---- the look --------------------------------------------------------------------------------

  static PageDress _dress(NpStyle s) => PageDress(
    background: s.palette.surface,
    text: s.palette.onSurface,
    dim: s.palette.onSurfaceVariant,
    link: s.palette.accentText,
    accent: s.palette.accentFill,
    accentInk: s.palette.accentInk,
    desk: s.palette.surfaceHigh,
    dark: s.dark,
    signal: s.isSignal,
    still: s.still,
  );

  /// The session hears of the window after the frame: what it changes may
  /// repaint this one.
  void _tellWindow({
    required PageDress dress,
    required double width,
    required bool barsBeside,
    required bool screenReader,
    required double top,
    required double bottom,
  }) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    _session!
      ..setWindow(barsBeside: barsBeside, screenReader: screenReader)
      ..setInsets(top, bottom)
      ..setSkimBars(_skimTop + 12, _skimBottom + 12)
      ..setDress(dress, width);
  });

  @override
  Widget build(BuildContext context) {
    final r = _session;
    final s = NpStyle.of(context);
    if (r == null) {
      return Scaffold(
        backgroundColor: s.surface,
        body: NpMessage(
          text: 'No document is open.',
          actions: [NpButton(label: 'Back', onPressed: _leave)],
        ),
      );
    }
    return Watch(
      of: [r.selection, r.finished, r.original, r.skim, _beside],
      builder: (context) {
        final open =
            _beside.value != null ||
            r.selection.value != null ||
            r.finished.value ||
            r.original.value != null ||
            r.skim.value;
        return PopScope(
          canPop: !open,
          onPopInvokedWithResult: (left, _) {
            if (!left) _back();
          },
          child: Focus(
            focusNode: _focus,
            autofocus: true,
            onKeyEvent: _onKey,
            child: Watch(
              of: [
                r.phase,
                r.book,
                r.voice,
                r.bars,
                _services.settings,
              ],
              builder: (context) => LayoutBuilder(
                builder: (context, box) => _frame(context, r, s, box),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _frame(
    BuildContext context,
    ReaderSession r,
    NpStyle s,
    BoxConstraints box,
  ) {
    final media = MediaQuery.of(context);
    final low = box.maxHeight < _low;
    final screenReader = media.accessibleNavigation;
    final barsBeside =
        screenReader || (box.maxWidth >= 1024 && !low && _mouse);
    _wide = box.maxWidth >= _roomForPanel;

    final phase = r.phase.value;
    final reading = phase == ReadingPhase.open;
    final original = r.original.value != null;
    final finished = r.finished.value && !original;
    final covered = !reading || original || finished;
    final skim = r.skim.value && !covered;
    final bars = barsBeside && (r.bars.value || covered);
    final panel = _wide ? _beside.value : null;
    final listening = r.voice.value.on;

    // The page's own colours, for what lies on it.
    final dress = _dress(s);
    final settings = _services.settings.reader;
    final colours = pageColours(settings, dress);
    final warmth = warmthNow(settings, _services.clock());
    Color page(String css) => parseCssColor(warmColor(css, warmth));
    final ground = page(colours.background);
    final ink = page(colours.text);
    final dim = page(colours.dim);

    final pad = media.padding;
    final zoned = !covered && (listening || !bars);
    final stageWidth =
        box.maxWidth - pad.horizontal - (panel == null ? 0 : _panelWidth);
    _tellWindow(
      dress: dress,
      width: stageWidth,
      barsBeside: barsBeside,
      screenReader: screenReader,
      top: bars ? 16 : pad.top + 10,
      bottom: zoned ? _zone : 12 + (bars ? 0 : pad.bottom),
    );

    // Above a page that isn't one (its pictures, a problem) stands the bar
    // that leads back.
    Widget under(Widget child) => Column(
      children: [
        if (!bars) ReaderTopBar(session: r, open: _open, onBack: _leave),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: child,
          ),
        ),
      ],
    );

    final stage = MediaQuery.removePadding(
      context: context,
      removeLeft: true,
      removeRight: true,
      removeTop: bars,
      removeBottom: bars && !original,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            key: const ValueKey('page'),
            excluding: covered,
            child: IgnorePointer(
              ignoring: covered,
              child: context.read<ReadingPageBuilder>()(r, ground),
            ),
          ),
          if (!covered && !barsBeside && !skim)
            Align(
              alignment: Alignment.topLeft,
              child: Semantics(
                button: true,
                label: 'Show controls',
                onTap: r.toggleBars,
                child: const SizedBox.square(dimension: 48),
              ),
            ),
          if (!covered) _PreparingLine(session: r, ground: ground, ink: dim),
          if (zoned)
            Align(
              alignment: Alignment.bottomCenter,
              child: Visibility(
                visible: !skim,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: SizeReporter(
                  onChange: (size) => _measured(() => _zone = size.height),
                  child: ReaderZone(session: r, open: _open, ink: dim),
                ),
              ),
            ),
          if (!covered && !skim) SelectionBar(session: r, open: _open),
          if (phase == ReadingPhase.opening && !original)
            OpeningPage(ground: ground, ink: dim, onLeave: _toLibrary),
          if (phase == ReadingPhase.preparing && !original)
            under(PreparingPage(session: r, onLeave: _toLibrary)),
          if (phase == ReadingPhase.problem && !original)
            under(ProblemPage(session: r, onLeave: _toLibrary)),
          if (original) under(OriginalPages(session: r)),
          if (finished)
            EndPage(
              session: r,
              ground: ground,
              ink: ink,
              onStudy: () => _open(ReaderPanel.study),
              onLeave: _toLibrary,
            ),
          if (skim) ...[
            Align(
              alignment: Alignment.topCenter,
              child: SizeReporter(
                onChange: (size) => _measured(() => _skimTop = size.height),
                child: ReaderTopBar(session: r, open: _open, onBack: _toLibrary),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: SizeReporter(
                onChange: (size) => _measured(() => _skimBottom = size.height),
                child: SkimPanel(session: r, open: _open, slim: low),
              ),
            ),
          ],
          _PinchSize(session: r),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                12 +
                    (skim
                        ? _skimBottom
                        : zoned
                        ? _zone
                        : pad.bottom),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (listening && r.voice.value.away && !covered)
                    ReaderChip(
                      icon: Icons.graphic_eq_rounded,
                      label: 'Back to the voice',
                      onTap: r.backToVoice,
                    ),
                  ToastView(session: r),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    final darkAbove = covered || skim || bars ? s.dark : colours.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: darkAbove ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: skim ? s.surfaceHigh : ground,
        // The keyboard belongs to a panel; the page isn't laid out for it.
        resizeToAvoidBottomInset: false,
        body: Column(
          children: [
            if (bars)
              ReaderTopBar(session: r, open: _open, onBack: _leave)
            else
              const SizedBox.shrink(),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: pad.left,
                        right: panel == null ? pad.right : 0,
                      ),
                      child: stage,
                    ),
                  ),
                  if (panel != null)
                    _SidePanel(
                      panel: panel,
                      onClose: () => _beside.value = null,
                      underBar: bars,
                      child: _panel(
                        panel,
                        done: () => _beside.value = null,
                        gone: () {},
                      ),
                    ),
                ],
              ),
            ),
            if (bars && !covered)
              SkimPanel(
                session: r,
                open: _open,
                slim: true,
                turnButtons: true,
              )
            else
              const SizedBox.shrink(),
          ],
        ),
      ),
    );
  }

  void _measured(VoidCallback change) {
    if (mounted) setState(change);
  }
}

extension on ReaderPanel {
  /// Stands beside the page where there is room.
  bool get beside => switch (this) {
    ReaderPanel.contents ||
    ReaderPanel.search ||
    ReaderPanel.display ||
    ReaderPanel.ask ||
    ReaderPanel.study ||
    ReaderPanel.recap ||
    ReaderPanel.about ||
    ReaderPanel.voice => true,
    _ => false,
  };

  /// How much of the screen its sheet takes; null = as much as it needs.
  double? get height => switch (this) {
    ReaderPanel.contents || ReaderPanel.search => 0.9,
    ReaderPanel.ask || ReaderPanel.study => 0.94,
    ReaderPanel.recap || ReaderPanel.voice => 0.8,
    // The page stays in view.
    ReaderPanel.display => 0.56,
    _ => null,
  };
}

class _SidePanel extends StatelessWidget {
  const _SidePanel({
    required this.panel,
    required this.onClose,
    required this.underBar,
    required this.child,
  });

  final ReaderPanel panel;
  final VoidCallback onClose;
  final bool underBar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Container(
      width: _panelWidth,
      decoration: BoxDecoration(
        color: s.surfaceLow,
        border: Border(left: BorderSide(color: s.line)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          left: false,
          top: !underBar,
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            namesRoute: true,
            label: panel.title,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NpPanelTitle(title: panel.title, onClose: onClose),
                Expanded(
                  child: KeyedSubtree(key: ValueKey(panel), child: child),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The document is read while the server still works on it.
class _PreparingLine extends StatelessWidget {
  const _PreparingLine({
    required this.session,
    required this.ground,
    required this.ink,
  });
  final ReaderSession session;
  final Color ground;
  final Color ink;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.doc,
    builder: (context, doc, _) => !doc.isProcessing
        ? const SizedBox.shrink()
        : Align(
            alignment: Alignment.topCenter,
            child: SafeArea(
              child: ColoredBox(
                color: ground,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    'Preparing: ${(doc.ingestProgress * 100).round()}%',
                    style: NpStyle.of(context).fonts.body(13, ink),
                  ),
                ),
              ),
            ),
          ),
  );
}

/// The size of the type while two fingers change it.
class _PinchSize extends StatelessWidget {
  const _PinchSize({required this.session});
  final ReaderSession session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.pinching,
    builder: (context, size, _) {
      if (size == null) return const SizedBox.shrink();
      final s = NpStyle.of(context);
      return Center(
        child: ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            decoration: BoxDecoration(
              color: s.text,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              '$size',
              textScaler: TextScaler.noScaling,
              style: s.fonts.title(30, 36, s.surface),
            ),
          ),
        ),
      );
    },
  );
}

/// What just happened, with Undo where there is a way back.
class ToastView extends StatelessWidget {
  const ToastView({super.key, required this.session});
  final ReaderSession session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.toast,
    builder: (context, toast, _) {
      if (toast == null) return const SizedBox.shrink();
      final s = NpStyle.of(context);
      return Container(
        margin: const EdgeInsets.only(top: 8),
        constraints: const BoxConstraints(maxWidth: 480, minHeight: 48),
        padding: const EdgeInsets.only(left: 16, right: 6),
        decoration: BoxDecoration(
          color: s.text,
          borderRadius: BorderRadius.circular(s.radiusMedium.clamp(4, 14)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(toast.text, style: s.fonts.body(15, s.surface)),
              ),
            ),
            if (toast.undo != null)
              TextButton(
                onPressed: session.undo,
                style: TextButton.styleFrom(
                  foregroundColor: s.surface,
                  minimumSize: const Size(64, 48),
                ),
                child: Text(
                  'Undo',
                  style: s.fonts
                      .body(15, s.surface, weight: FontWeight.w700)
                      .copyWith(
                        decoration: TextDecoration.underline,
                        decorationColor: s.surface,
                      ),
                ),
              )
            else
              const SizedBox(width: 10),
          ],
        ),
      );
    },
  );
}

/// A sheet covers the page's own messages, so it shows them itself.
class _WithToast extends StatelessWidget {
  const _WithToast({required this.session, required this.child});
  final ReaderSession session;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      Positioned(
        left: 16,
        right: 16,
        bottom: math.max(12, MediaQuery.paddingOf(context).bottom),
        child: Center(child: ToastView(session: session)),
      ),
    ],
  );
}
