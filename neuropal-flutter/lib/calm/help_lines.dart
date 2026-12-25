// People to call. No connection needed: the phone's own dialler opens with
// the number in it. Shown in the calming steps and with every answer to a
// message that sounds like a crisis.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/np_style.dart';
import '../widgets/announce.dart';
import '../widgets/np_pressable.dart';

class HelpLine {
  const HelpLine({
    required this.number,
    required this.dial,
    required this.name,
    required this.note,
  });

  /// As written ("02 2327 2327").
  final String number;

  /// What to dial from anywhere ("+390223272327").
  final String dial;
  final String name;
  final String note;
}

/// As in packages/care.
const List<HelpLine> kHelpLines = [
  HelpLine(
    number: '112',
    dial: '112',
    name: 'Emergency',
    note: 'All of the EU, day and night',
  ),
  HelpLine(
    number: '02 2327 2327',
    dial: '+390223272327',
    name: 'Telefono Amico Italia',
    note: 'Someone to listen, every day',
  ),
];

/// Opens the phone app on a number. The app uses the system's; tests hand
/// in their own through the widget tree (a `PhoneDialer` provided above
/// the app).
abstract class PhoneDialer {
  const PhoneDialer();

  /// True when the phone app opened.
  Future<bool> dial(String number);

  static PhoneDialer of(BuildContext context) =>
      Provider.of<PhoneDialer?>(context, listen: false) ?? const SystemPhoneDialer();
}

class SystemPhoneDialer extends PhoneDialer {
  const SystemPhoneDialer();

  @override
  Future<bool> dial(String number) async {
    try {
      return await launchUrl(
        Uri(scheme: 'tel', path: number),
        mode: LaunchMode.externalApplication,
      );
    } on Object catch (e) {
      // A tablet without a phone app, a missing handler: say so on screen.
      debugPrint('Couldn’t open the phone app (${e.runtimeType})');
      return false;
    }
  }
}

class HelpLines extends StatefulWidget {
  const HelpLines({super.key});

  @override
  State<HelpLines> createState() => _HelpLinesState();
}

class _HelpLinesState extends State<HelpLines> {
  /// The number this device couldn't call.
  HelpLine? _stuck;

  Future<void> _call(HelpLine line) async {
    final opened = await PhoneDialer.of(context).dial(line.dial);
    if (!mounted || opened) return;
    setState(() => _stuck = line);
    announce(_words(line), now: true);
  }

  static String _words(HelpLine line) =>
      'This device can’t make calls. Dial ${line.number} on another phone.';

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final radius = s.isSignal ? s.radiusMedium : 20.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'If you’re in danger, or you might act on thoughts of hurting '
          'yourself, call now or go to someone you trust.',
          style: s.bodyText,
        ),
        for (final line in kHelpLines)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: NpPressable(
              onTap: () => unawaited(_call(line)),
              semanticLabel: 'Call ${line.number}, ${line.name}. ${line.note}',
              focusRadius: radius,
              stretch: true,
              builder: (context, pressed, focused) => Container(
                constraints: const BoxConstraints(minHeight: 72),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: pressed ? s.calm.withValues(alpha: 0.2) : null,
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(color: s.calm, width: 1.5),
                ),
                child: Row(
                  children: [
                    Icon(Icons.call_rounded, size: 26, color: s.calm),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            line.number,
                            style: s.fonts.title(22, 28, s.calm),
                          ),
                          Text(line.name, style: s.bodyStrong),
                          Text(line.note, style: s.second),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_stuck != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_words(_stuck!), style: s.bodyText),
          ),
        const SizedBox(height: 12),
        Text(
          'Somewhere else? Call your local emergency number.',
          style: s.second,
        ),
      ],
    );
  }
}
