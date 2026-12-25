// What a screen reader finds on the screen: Flutter's semantics tree as
// Android hands it on, without what is hidden and what is merged into its
// parent.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/widgets/np_pressable.dart';

typedef Heard = ({String words, SemanticsData data, List<String> inside});

String _plain(String s) =>
    s.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

/// Every stop with words or something to do, in the order a swipe takes.
List<Heard> heard(WidgetTester tester) {
  final out = <Heard>[];
  List<String> walk(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.flagsCollection.isHidden || node.isInvisible) return const [];
    final words = [
      data.label, data.value, data.hint, data.tooltip, //
    ].where((s) => s.isNotEmpty).join('\n');
    final at = out.length;
    final inside = <String>[];
    if (!node.mergeAllDescendantsIntoThisNode) {
      for (final child in node.debugListChildrenInOrder(
        DebugSemanticsDumpOrder.traversalOrder,
      )) {
        inside.addAll(walk(child));
      }
    }
    if (words.isNotEmpty || data.hasAction(SemanticsAction.tap)) {
      out.insert(at, (words: words, data: data, inside: inside));
    }
    return [if (words.isNotEmpty) words, ...inside];
  }

  walk(
    tester.binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return out;
}

/// Everything that is wrong for a screen reader or a finger on this screen.
/// [silent] are words that are only for eyes.
List<String> obstacles(WidgetTester tester, {List<String> silent = const []}) {
  final stops = heard(tester);
  final said = _plain(stops.map((s) => s.words).join(' '));
  final unsaid = [
    for (final e in find.byType(RichText).evaluate())
      if (e.widget case RichText(:final text)
          when text.style?.fontFamily != 'MaterialIcons')
        if (_plain(text.toPlainText()) case final t
            when t.isNotEmpty && !said.contains(t) && !silent.contains(t))
          if (_seen(tester, e)) 'nobody says “$t”',
  ];
  return [
    ...unsaid,
    for (final s in stops) ...[
      // Words of several things in one go, with those things inside.
      if (s.data.label.contains('\n') &&
          s.inside.isNotEmpty &&
          !s.data.flagsCollection.isTextField)
        'one stop for many things: “${s.data.label.replaceAll('\n', ' / ')}”',
      if (s.words.isEmpty) 'a control without a name at ${s.data.rect}',
    ],
    for (final e in find.byType(NpPressable).evaluate())
      if (e.renderObject case final RenderBox box
          when box.hasSize && box.size.shortestSide < 48)
        'a target of only ${box.size}: ${_name(e)}',
  ];
}

/// It is on the screen: not scrolled away, covered, or a hint that a field
/// keeps while something is typed.
bool _seen(WidgetTester tester, Element e) {
  final box = e.renderObject! as RenderBox;
  if (!box.hasSize || box.size.isEmpty) return false;
  final hit = tester.hitTestOnBinding(
    box.localToGlobal(box.size.center(Offset.zero)),
  );
  if (!hit.path.any((h) => h.target == box)) return false;
  var shown = true;
  e.visitAncestorElements((a) {
    if (a.renderObject case RenderAnimatedOpacity(:final opacity)) {
      shown = opacity.value > 0;
    }
    return shown;
  });
  return shown;
}

String _name(Element e) {
  final own = (e.widget as NpPressable).semanticLabel;
  if (own != null) return own;
  String? words;
  void look(Element c) {
    if (words != null) return;
    c.widget is Text ? words = (c.widget as Text).data : c.visitChildren(look);
  }

  e.visitChildren(look);
  return words ?? 'without words';
}
