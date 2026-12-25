// One next step for this moment, with a reason, and "Something else". Home
// shows it when no anchor is left today, Pal under "What now?". It is made
// on the phone: nothing is sent anywhere.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../day/day_models.dart';
import '../day/day_store.dart';
import '../home/home_logic.dart' show checkinToday;
import '../library/library_controller.dart';
import '../shell/places.dart';
import '../theme/appearance_controller.dart';
import '../theme/np_style.dart';
import '../theme/pal.dart';
import '../widgets/announce.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_panel.dart';
import 'pal_controller.dart';
import 'pal_logic.dart';

class SuggestionPanel extends StatefulWidget {
  const SuggestionPanel({super.key, this.heading, this.now});

  /// A line above it ("Pal suggests").
  final String? heading;

  /// The moment it is for; the parent looks again every minute.
  final DateTime? now;

  @override
  State<SuggestionPanel> createState() => _SuggestionPanelState();
}

class _SuggestionPanelState extends State<SuggestionPanel> {
  NervousState? _forState;
  int _index = 0;

  /// The suggestion that was taken and needs nothing more.
  String? _taken;

  PalSettings get _pal =>
      context.read<AppearanceController>().appearance.pal;

  void _sit(int minutes, String label, {String? taskId, String? anchorId}) {
    context.read<PalController>().startSit(
      minutes: minutes,
      label: label,
      taskId: taskId,
      anchorId: anchorId,
    );
    announce('${_pal.name}: ${palSay(_pal, 'sitStart')}');
  }

  void _doIt(Suggestion s) {
    final shell = context.read<Shell>();
    switch (s.action) {
      case CalmAction():
        openCalm(context);
      case OpenToolAction(:final tool):
        shell.goPal(tool);
      case AckAction():
        setState(() => _taken = s.id);
        announce('${_pal.name}: ${palSay(_pal, 'ack')}');
      case SitAction(:final minutes, :final label, :final taskId, :final anchorId):
        _sit(minutes, label, taskId: taskId, anchorId: anchorId);
        shell.goPal(PalTool.sit);
      case ReadAction(:final document, :final minutes, :final label):
        _sit(minutes, label);
        openReader(context, document);
    }
  }

  String _what(SuggestionAction action, String pal) => switch (action) {
    CalmAction() => 'open the calming steps',
    OpenToolAction(tool: PalTool.dump) => 'open the brain dump',
    OpenToolAction() => 'open Break it down',
    AckAction() => 'okay',
    SitAction(:final minutes) => 'start $minutes minutes with $pal',
    ReadAction(:final minutes) => 'read for $minutes minutes with $pal',
  };

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final store = context.watch<DayStore>();
    final docs = context.select<LibraryController, List<DocumentSummary>>(
      (l) => l.documents,
    );
    final pal = context.watch<AppearanceController>().appearance.pal;
    final now = widget.now ?? store.now();
    final state = checkinToday(store.checkins, now)?.state;
    if (state != _forState) {
      // Another check-in starts the list over.
      _forState = state;
      _index = 0;
      _taken = null;
    }
    final list = suggestionsFor(
      state: state,
      now: now,
      today: store.today,
      anchors: store.anchors,
      tasks: store.tasks,
      pal: pal,
      signal: s.isSignal,
      reading: unfinishedReading(docs),
    );
    final next = list[_index % list.length];
    final calm = next.action is CalmAction;
    return NpPanel(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.heading != null) Text(widget.heading!, style: s.second),
          Semantics(
            liveRegion: true,
            container: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(next.title, style: s.sectionTitle),
                const SizedBox(height: 6),
                Text(
                  next.why,
                  style: s.bodyText.copyWith(color: s.textMuted),
                ),
              ],
            ),
          ),
          if (_taken == next.id)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(palSay(pal, 'ack'), style: s.bodyStrong),
            ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              if (_taken != next.id)
                NpButton(
                  label: calm ? 'Open the calming steps' : 'Do it',
                  icon: calm ? Icons.spa_rounded : null,
                  calm: calm,
                  semanticLabel: calm
                      ? null
                      : 'Do it: ${_what(next.action, pal.name)}',
                  onPressed: () => _doIt(next),
                ),
              NpButton(
                label: 'Something else',
                kind: NpButtonKind.ghost,
                onPressed: () => setState(() {
                  _taken = null;
                  _index += 1;
                }),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
