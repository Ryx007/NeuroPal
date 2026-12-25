// What an AI wrote, as text on the screen: Markdown, equations in readable
// signs, "[1]" as a way to the source it names. Nothing in it may make the
// phone load an address (a document could have told the model to put one
// there), so pictures are left out and links open only when they are tapped.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import '../reader/core/reader_text.dart';
import '../theme/np_style.dart';
import '../widgets/announce.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_pressable.dart';

/// Goes to a source in the text. False when it can't be found there.
typedef Cite = Future<bool> Function(Citation source);

String citationLabel(Citation c, int n) => [
  c.page != null ? 'Page ${c.page}' : 'Source $n',
  ?c.section,
].join(', ');

class AnswerText extends StatelessWidget {
  const AnswerText(
    this.markdown, {
    super.key,
    this.citations = const [],
    this.onCite,
  });

  final String markdown;
  final List<Citation> citations;
  final Cite? onCite;

  static const _source = 'np-source:';

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final body = s.bodyText;
    return MarkdownBody(
      data: _prepared(),
      selectable: true,
      imageBuilder: (_, _, alt) => Text(alt ?? '', style: body),
      onTapLink: (_, href, _) => unawaited(_follow(href)),
      styleSheet: MarkdownStyleSheet(
        p: body,
        a: body.copyWith(
          color: s.accentText,
          decoration: TextDecoration.underline,
          decorationColor: s.accentText,
        ),
        strong: s.bodyStrong,
        em: body.copyWith(fontStyle: FontStyle.italic),
        listBullet: body,
        h1: s.sectionTitle,
        h2: s.sectionTitle,
        h3: s.bodyStrong,
        h4: s.bodyStrong,
        code: s.fonts.mono(15, s.text),
        codeblockPadding: const EdgeInsets.all(12),
        codeblockDecoration: BoxDecoration(
          color: s.panelSolid,
          borderRadius: BorderRadius.circular(s.radiusMedium.clamp(0, 12)),
          border: Border.all(color: s.line),
        ),
        blockquote: body.copyWith(color: s.textMuted),
        blockquotePadding: const EdgeInsets.only(left: 12),
        blockquoteDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: s.line, width: 3)),
        ),
        horizontalRuleDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: s.line)),
        ),
        tableBody: body,
        tableHead: s.bodyStrong,
        tableBorder: TableBorder.all(color: s.line),
        blockSpacing: 12,
      ),
    );
  }

  Future<void> _follow(String? href) async {
    if (href == null) return;
    if (href.startsWith(_source)) {
      final n = int.tryParse(href.substring(_source.length));
      if (n != null) await onCite?.call(citations[n - 1]);
      return;
    }
    final uri = Uri.tryParse(href);
    if (uri != null && (uri.isScheme('https') || uri.isScheme('http'))) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  /// Equations as text, and "[2]" as a link to the second source.
  String _prepared() => markdown
      .replaceAllMapped(_math, (m) {
        final block = m[1];
        final text = _plain(equationText(block ?? m[2]!));
        return block != null ? '\n\n$text\n\n' : text;
      })
      .replaceAllMapped(_marker, (m) {
        final n = int.parse(m[1]!);
        return onCite == null || n < 1 || n > citations.length
            ? m[0]!
            : '[\\[$n\\]]($_source$n)';
      });

  static final _math = RegExp(r'\$\$([\s\S]+?)\$\$|\$([^$\n]+)\$');
  static final _marker = RegExp(r'\[(\d{1,2})\](?![(:])');

  /// `_` and `*` left in an equation aren't emphasis.
  static String _plain(String s) =>
      s.replaceAllMapped(RegExp(r'[\\_*`\[\]]'), (m) => '\\${m[0]}');
}

/// Where an answer comes from: one button for each source.
class Sources extends StatefulWidget {
  const Sources({super.key, required this.citations, required this.onCite});

  final List<Citation> citations;
  final Cite onCite;

  @override
  State<Sources> createState() => _SourcesState();
}

class _SourcesState extends State<Sources> {
  String? _note;

  Future<void> _go(Citation c) async {
    final found = await widget.onCite(c);
    if (!mounted) return;
    setState(
      () => _note = found
          ? null
          : 'That passage couldn’t be found in the text.',
    );
    if (!found) announce(_note!);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.citations.isEmpty) return const SizedBox.shrink();
    final s = NpStyle.of(context);
    final seen = <String>{};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text('Sources', style: s.second),
        for (final (i, c) in widget.citations.indexed)
          if (seen.add('${citationLabel(c, i + 1)}|${c.excerpt}'))
            NpPressable(
              onTap: () => unawaited(_go(c)),
              stretch: true,
              semanticLabel:
                  'Source ${i + 1}: ${citationLabel(c, i + 1)}. ${c.excerpt}',
              builder: (context, pressed, focused) => Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: s.line)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 28,
                      child: Text(
                        '${i + 1}',
                        style: s.second.copyWith(color: s.accentText),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            citationLabel(c, i + 1),
                            style: s.fonts.body(
                              15,
                              s.accentText,
                              weight: FontWeight.w600,
                            ),
                          ),
                          if (c.excerpt.isNotEmpty)
                            Text(
                              c.excerpt,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: s.second,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        if (_note != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_note!, style: s.second),
          ),
      ],
    );
  }
}

/// Copies what was made, without its Markdown signs.
class CopyButton extends StatelessWidget {
  const CopyButton({super.key, required this.text, required this.what});

  final String text;

  /// What it is, in small letters: "answer", "cheat sheet".
  final String what;

  @override
  Widget build(BuildContext context) => NpButton(
    label: 'Copy',
    icon: Icons.copy_rounded,
    kind: NpButtonKind.plain,
    semanticLabel: 'Copy the $what',
    onPressed: () async {
      await Clipboard.setData(ClipboardData(text: plainText(text)));
      announce('Copied.');
    },
  );
}

/// Markdown as plain words.
String plainText(String markdown) => markdown
    .replaceAllMapped(
      RegExp(r'\$\$([\s\S]+?)\$\$|\$([^$\n]+)\$'),
      (m) => equationText(m[1] ?? m[2]!),
    )
    .replaceAll(RegExp(r'^\s{0,3}(#{1,6}\s+|>\s?)', multiLine: true), '')
    .replaceAll(RegExp(r'^\s*(-{3,}|\*{3,})\s*$', multiLine: true), '')
    .replaceAll(RegExp(r'^```.*$', multiLine: true), '')
    .replaceAllMapped(
      RegExp(r'^(\s*)[*+]\s+', multiLine: true),
      (m) => '${m[1]}- ',
    )
    .replaceAllMapped(RegExp(r'!?\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
    .replaceAllMapped(
      RegExp(r'(\*\*|__|`)(.+?)\1'),
      (m) => m[2]!,
    )
    .replaceAllMapped(RegExp(r'(?<!\w)[*_](.+?)[*_](?!\w)'), (m) => m[1]!)
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();
