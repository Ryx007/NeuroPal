// "in 35 min" stays true: what is inside is built again every half minute.

import 'dart:async';

import 'package:flutter/widgets.dart';

class EveryMinute extends StatefulWidget {
  const EveryMinute({super.key, required this.builder});
  final WidgetBuilder builder;

  @override
  State<EveryMinute> createState() => _EveryMinuteState();
}

class _EveryMinuteState extends State<EveryMinute> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(
      const Duration(seconds: 30),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
