// Pal's safety net (packages/care) must answer here as it does in the
// JavaScript it was generated from: the same sentences, in the same three
// lists. A missed one would go to a model.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/pal/crisis.dart';

void main() {
  final fixture = jsonDecode(
    File('test/fixtures/crisis_sentences.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  List<String> list(String key) => (fixture[key] as List).cast<String>();

  test('about the person: caught everywhere', () {
    expect(list('own').length, greaterThan(40));
    for (final s in list('own')) {
      expect(looksLikeCrisis(s), isTrue, reason: s);
      expect(looksLikeOwnCrisis(s), isTrue, reason: s);
    }
  });

  test('the subject of a paper: caught in Talk, answered in Ask', () {
    for (final s in list('topic')) {
      expect(looksLikeCrisis(s), isTrue, reason: s);
      expect(looksLikeOwnCrisis(s), isFalse, reason: s);
    }
  });

  test('everyday talk is not a crisis', () {
    for (final s in list('neither')) {
      expect(looksLikeCrisis(s), isFalse, reason: s);
      expect(looksLikeOwnCrisis(s), isFalse, reason: s);
    }
  });

  test('however it was typed', () {
    for (final s in [
      'I want to  die',
      'kill\tmyself',
      'I want to\r\nend my life',
      'voglio\u00a0morire',
      'want to\u3000die',
      '  \t I WANT TO DIE \n ',
      'I don\u2019t want to live',
      'I don\u2018t want to exist',
    ]) {
      expect(looksLikeCrisis(s), isTrue, reason: jsonEncode(s));
    }
    // Dart's trim() also strips U+0085; the server's doesn't.
    expect(normalizeForCrisis('\u0085kms'), '\u0085kms');
  });
}
