import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/words_in_line.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';

/// Hides that it is an expression.
class _Other(final RegExp _definition) implements Pattern {
  @override
  Iterable<Match> allMatches(String input, [int start = 0]) =>
      _definition.allMatches(input, start);

  @override
  Match? matchAsPrefix(String input, [int start = 0]) =>
      _definition.matchAsPrefix(input, start);
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  List<String> words(Pattern definition, String line) {
    final words = WordFinder(definition).wordsIn(line);
    final result = <String>[];
    while (words.moveNext()) {
      if (words.word.isEmpty) continue;
      result.add('${words.start}${words.word}');
    }
    return result;
  }

  test('the words of a line, without numbers', () {
    const line = 'a 1 0x1F b1 1e3 -2.5 c';
    expect(words(RegExp(r'[^\s]+'), line), ['0a', '9b1', '21c']);
    expect(words(kDefaultWordRegExp, line), ['0a', '9b1', '21c']);
    // It would go on forever, or find nothing but empty words.
    expect(words(RegExp('x*'), 'ab'), isEmpty);
    expect(words(RegExp('x*'), 'xa x'), ['0x']);
  });

  test('a line goes on after many signs', () {
    expect(words(kDefaultWordRegExp, '${';' * 200}ab'), ['200ab']);
  });

  test('a definition with the first sign after ASCII', () {
    final definition = RegExp('(-?\\d*\\.\\d\\w*)|([^\u0080\\s]+)');
    expect(words(definition, 'a\u0080b'), ['0a', '2b']);
  });

  test('what JavaScript reads as a number', () {
    for (final word in [
      ...['0', '12', '1.', '.5', '+1', '-1.5e-3', 'Infinity', '-Infinity'],
      ...['0xfF', '0b01', '0o17', '9e9', ' 12 ', '\u00a05', ' '],
    ]) {
      expect(isNumber(word), isTrue, reason: word);
    }
    for (final word in [
      'a',
      '1a',
      '.',
      '-',
      '+',
      'I',
      '0x',
      '0b2',
      '/',
      ':',
      '1:',
    ]) {
      expect(isNumber(word), isFalse, reason: word);
    }
  });

  test('the usual definitions find what their expression finds', () {
    const number = r'(-?\d*\.\d\w*)|';
    final definitions = [
      kDefaultWordRegExp,
      // That of TypeScript.
      RegExp(
        number + r'''([^\`\~\!\@\%\^\&\*\(\)\-\=\+\[\{\]\}\\\|\;\:\'\"\,\.\<\>/\?\s]+)''',
      ),
      // A point and a minus can be in a word.
      RegExp(number + r'([^\s]+)'),
      RegExp(number + r'([^\-\s]+)'),
      RegExp(number + r'([^.\s]+)'),
      // These have another form.
      RegExp(number + r'([^\s]+)', caseSensitive: false, unicode: true),
      RegExp(number + r'([^\s]+)', unicode: true),
      RegExp(number + r'([^\s]+)', caseSensitive: false),
      RegExp(number + r'([^a\s]+)'),
      RegExp(number + r'([^+-/\s]+)'),
      RegExp(number + r'([^。\s]+)'),
      RegExp(number + r'([^\d\s]+)'),
      RegExp(number + r'([^\-]+)'),
    ];
    final parts = [
      ...'aAzZ_09.-+/:@[`{~ \t\n\v\f\r\x08\x0e\x00\x7f\x80'.split(''),
      ...['\u00a0', '\u1680', '\u180e', '\u1fff', '\u2000', '\u200a'],
      ...['\u200b', '\u2027', '\u2028', '\u2029', '\u202e', '\u202f'],
      ...['\u205e', '\u205f', '\u3000', '\u3001', '\ufeff', '\ufefe'],
      ...[
        '\u017f',
        '\u212a',
        '1.5\u017f',
        'é',
        '。',
        '😀',
        'foo',
        '.5',
        '-1.5',
        '1.2.3',
        '1..2',
        '-.x',
      ],
    ];
    final random = Random(1);
    final lines = [
      ...parts,
      for (final part in parts) 'a${part}b',
      for (var i = 0; i < 2000; i++)
        [
          for (var n = random.nextInt(12); n >= 0; n--)
            parts[random.nextInt(parts.length)],
        ].join(),
    ];
    for (final definition in definitions) {
      for (final line in lines) {
        expect(
          words(definition, line),
          words(_Other(definition), line),
          reason: '${definition.pattern} in "$line"',
        );
      }
    }
  });
}
