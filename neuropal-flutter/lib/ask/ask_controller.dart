// Ask: questions about a document, answered by the server from the document
// itself, with the passages it used. One conversation for each document; it
// lives outside the panel, so closing Ask to read on keeps what was typed
// and lets an answer arrive.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../data/backend.dart';
import '../data/document_source.dart';
import '../data/models.dart';
import '../pal/crisis.dart';
import '../widgets/announce.dart';
import 'answer_text.dart';

class AskMessage {
  const AskMessage.question(this.text, {this.error}) : answer = null;
  const AskMessage.answer(AskAnswer this.answer) : text = '', error = null;

  /// The question.
  final String text;

  /// Null: this is a question.
  final AskAnswer? answer;

  /// Why a question wasn't answered.
  final String? error;

  bool get isQuestion => answer == null;
}

class AskThread {
  List<AskMessage> messages = const [];
  bool waiting = false;
  String draft = '';

  /// Words from the page the next question is about.
  String? quote;

  /// Why the earlier questions couldn't be loaded.
  String? historyError;
  bool historyLoading = false;
  bool _historyAsked = false;
}

class AskController extends ChangeNotifier {
  final Map<String, AskThread> _threads = {};
  bool _disposed = false;

  AskThread of(String id) => _threads[id] ??= AskThread();

  /// "Ask" on selected words: the next question is about them.
  void quote(String id, String? words) {
    final w = words?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    of(id).quote = w.isEmpty
        ? null
        : w.length > 1200
        ? '${w.substring(0, 1200)}…'
        : w;
    _notify();
  }

  /// Earlier questions, once.
  Future<void> loadHistory(
    DocumentSource source,
    String id, {
    bool again = false,
  }) async {
    final t = of(id);
    if (t.historyLoading || (t._historyAsked && !again)) return;
    t
      .._historyAsked = true
      ..historyLoading = true
      ..historyError = null;
    _notify();
    try {
      final lines = await source.chat(id);
      t.messages = [
        for (final l in lines)
          l.question
              ? AskMessage.question(l.answer.answer)
              : AskMessage.answer(l.answer),
        ...t.messages,
      ];
    } on ApiException catch (e) {
      t.historyError = e.message;
    }
    t.historyLoading = false;
    _notify();
  }

  /// False when it couldn't go yet: what was typed stays.
  bool send(DocumentSource source, String id, String text) {
    final t = of(id);
    final question = text.trim();
    if (question.isEmpty || t.waiting) return false;
    final about = t.quote;
    t
      ..draft = ''
      ..quote = null;
    _ask(
      source,
      t,
      id,
      about == null ? question : '$question\n\n“$about”',
      t.messages,
    );
    return true;
  }

  /// One of the unanswered questions once more.
  void again(DocumentSource source, String id, AskMessage message) {
    final t = of(id);
    if (t.waiting) return;
    _ask(source, t, id, message.text, [
      for (final m in t.messages)
        if (!identical(m, message)) m,
    ]);
  }

  Future<void> _ask(
    DocumentSource source,
    AskThread t,
    String id,
    String question,
    List<AskMessage> before,
  ) async {
    final asked = AskMessage.question(question);
    t.messages = [...before, asked];
    // About the person, not about the document: it never leaves this phone.
    if (looksLikeOwnCrisis(question)) {
      t.messages = [
        ...t.messages,
        const AskMessage.answer(AskAnswer(answer: kCrisisReply, crisis: true)),
      ];
      _notify();
      announce(kCrisisReply);
      return;
    }
    t.waiting = true;
    _notify();
    try {
      final answer = await source.ask(id, question);
      t.messages = [...t.messages, AskMessage.answer(answer)];
      final words = plainText(answer.answer);
      announce('Answer ready. ${words.substring(0, math.min(220, words.length))}');
    } on ApiException catch (e) {
      final why = failureOf(e);
      t.messages = [
        for (final m in t.messages)
          identical(m, asked) ? AskMessage.question(question, error: why) : m,
      ];
      announce('Not answered. $why');
    }
    t.waiting = false;
    _notify();
  }

  static String failureOf(ApiException e) => switch (e) {
    ApiException(timedOut: true) =>
      'The answer took too long. Try again, or ask a shorter question.',
    ApiException(status: 429, :final retryAfterSec?) =>
      'Too many questions at once. Wait $retryAfterSec s and ask again.',
    ApiException(status: 409) =>
      'This document is still being prepared. Ask again when it’s ready.',
    _ => e.message,
  };

  /// Forgets every conversation (the session ended).
  void clear() {
    _threads.clear();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
