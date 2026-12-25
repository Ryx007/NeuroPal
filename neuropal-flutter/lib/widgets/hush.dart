// A page that is covered is nothing a screen reader can reach. Left alone,
// Flutter (3.47) still keeps its semantics up to date and gives up in the
// middle when something changes in it that is scrolled out of sight:
// PipelineOwner.flushSemantics throws, and from then on TalkBack finds only
// the beginning of a page. So a covered page leaves the semantics tree as a
// whole, and comes back whole.

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

class Hush extends StatelessWidget {
  const Hush({super.key, this.covered = false, required this.child});

  /// Covered by something other than a page or a sheet over its own.
  final bool covered;
  final Widget child;

  @override
  Widget build(BuildContext context) => _Hush(
    on: covered || !(ModalRoute.isCurrentOf(context) ?? true),
    child: child,
  );
}

class _Hush extends SingleChildRenderObjectWidget {
  const _Hush({required this.on, required super.child});
  final bool on;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderHush(on);

  @override
  void updateRenderObject(BuildContext context, _RenderHush renderObject) =>
      renderObject.on = on;
}

class _RenderHush extends RenderProxyBox {
  _RenderHush(this._on);

  bool _on;
  set on(bool on) {
    if (on == _on) return;
    _on = on;
    if (on) child?.clearSemantics();
    markNeedsSemanticsUpdate();
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (!_on) super.visitChildrenForSemantics(visitor);
  }
}
