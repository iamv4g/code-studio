import 'package:dextmate/src/regex/expression.dart';
import 'package:dextmate/src/regex/next_mask.dart';
import 'package:test/test.dart';

/// The letters of [text] that [mask] has.
String _in(NextMask mask, String text) => [
  for (final unit in text.codeUnits)
    if (mask.has(unit)) unit,
].map(String.fromCharCode).join();

/// The places where [pattern] can match, with the search beginning there or not.
(Set<Place>, Set<Place>) _placesOf(String pattern) {
  final expression = Expression(pattern);
  Set<Place> places({required bool isStart}) => {
    for (final place in Place.values)
      if (expression.canMatchAt(place, isStart: isStart)) place,
  };
  return (places(isStart: false), places(isStart: true));
}

const _kAll = {...Place.values};
const _kLineStart = {Place.lineStart};
const _kNotInWord = {Place.lineStart, Place.elsewhere};

bool _isPossible(String pattern, String text) {
  final present = NextMask.none();
  text.codeUnits.forEach(present.addUnit);
  return Expression(pattern).isPossibleIn(1, present);
}

void main() {
  test('the characters of words and blanks', () {
    final ascii = String.fromCharCodes([for (var i = 0; i < 128; i++) i]);
    expect(
      _in(kWordMask, ascii),
      '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz',
    );
    expect(_in(kBlankMask, ascii), '\t ');
  });

  test('one that is not valid', () {
    expect(() => Expression('('), throwsFormatException);
  });

  test('with what a match begins, and what is behind a word or blanks', () {
    final call = Expression(r'\w+\(');
    expect(_in(call.first, 'a_1( '), 'a_1');
    expect(_in(call.behindWord, 'a_1( ='), '(');
    final assignment = Expression(r'\s*=');
    expect(_in(assignment.first, 'a \t='), ' \t=');
    expect(_in(assignment.behindBlanks, 'a \t=('), '=');
    expect(_in(assignment.behindWord, 'a=('), '=');
    // What is in the middle of a word can end before the word does.
    expect(_in(Expression('ab?').behindWord, 'a(='), 'a(=');
  });

  test('where a match can begin', () {
    for (final (pattern, places, atStart) in [
      ('a', _kAll, _kAll),
      ('^a', _kLineStart, _kLineStart),
      (r'\Aa', _kLineStart, _kLineStart),
      (r'\Ga', <Place>{}, _kAll),
      (r'\ba', _kNotInWord, _kNotInWord),
      (r'\Ba', _kAll, _kAll),
      ('(?:^|b)a', _kAll, _kAll),
      (r'(?:^|\b)a', _kNotInWord, _kNotInWord),
      ('(^)*a', _kAll, _kAll),
      ('(?:^b)+a', _kLineStart, _kLineStart),
      ('(?>^)a', _kLineStart, _kLineStart),
      ('(^)a', _kLineStart, _kLineStart),
      (r'(^){0}\g<1>a', _kLineStart, _kLineStart),
      ('(?=^)a', _kLineStart, _kLineStart),
      ('(?!^)a', _kAll, _kAll),
      ('a^', _kAll, _kAll),
      (r'\s^a', _kAll, _kAll),
      ('(?=a)^', _kLineStart, _kLineStart),
      ('(?:)^', _kLineStart, _kLineStart),
      (r'\K^a', _kLineStart, _kLineStart),
      ('.*a', _kLineStart, _kAll),
      (r'(?<=\w)a', {Place.inWord, Place.elsewhere}, null),
      (r'(?<!\w)a', _kNotInWord, _kNotInWord),
      (r'(?<=\n)a', _kNotInWord, _kNotInWord),
      (r'(?<!\s)a', {Place.inWord, Place.elsewhere, Place.lineStart}, _kAll),
      ('(?<=ab)a', _kAll, _kAll),
    ]) {
      final (actual, actualAtStart) = _placesOf(pattern);
      expect(actual, places, reason: pattern);
      expect(actualAtStart, atStart ?? places, reason: '$pattern at the start');
    }
  });

  test('groups that call each other twice do not take twice the time', () {
    final groups = [
      for (var i = 1; i < 16; i++) '(\\g<${i + 1}>|\\g<${i + 1}>){0}',
    ].join();
    expect(_placesOf('$groups(^)\\g<1>a').$1, _kLineStart);
  });

  test('whether a match depends on where the search begins', () {
    for (final (pattern, looksBack) in [
      ('a', false),
      (r'\Ga', false),
      (r'(?=\G)a', false),
      (r'(?<=\G)a', true),
      (r'(?:b|((?<!\Ga)))*a', true),
      (r'(?>(?=(?<=\G)))a', true),
      (r'(?<=b)\Ga', false),
      (r'(?((?<=\G))a|b)', true),
      (r'(?(a)(?<=\G)|b)', true),
      (r'(?(a)b|(?<=\G))', true),
      (r'(?(a)b|c)', false),
      (r'(?~b)', true),
      (r'(?~|b)a', true),
      (r'(\G){0}(?<=\g<1>)a', true),
      (r'(\G){0}\g<1>a', false),
    ]) {
      final expression = Expression(pattern);
      expect(expression.looksBackAtStart, looksBack, reason: pattern);
    }
  });

  test('characters that a text has to have', () {
    for (final (pattern, text, isPossible) in [
      ('ab', 'b_a', true),
      ('ab', 'a', false),
      ('ab', 'b', false),
      ('[bc]', 'a', false),
      ('[bc]', 'ac', true),
      ('a|b', 'c', false),
      ('a|b', 'b', true),
      ('a|', 'c', true),
      ('(?:ab|cd)', 'ad', true),
      ('(?:ab|cd)', 'xy', false),
      // Of two that a line has as seldom, the first one.
      ('(?:ab|cd)', 'bd', false),
      ('(?:a b|c)', 'x y', false),
      ('b*', '', true),
      ('b+', 'a', false),
      ('b{0,2}', 'a', true),
      ('(b)', 'a', false),
      ('(?>b)', 'a', false),
      ('(?=b)', 'a', false),
      ('(?!b)', 'a', true),
      ('(?<=b)', 'a', false),
      ('(?i)b', 'B', true),
      ('(?i)b', 'a', false),
      ('(?i)k', '\u212a', true),
      ('(?i)ss', 'ß', true),
      ('(?i)ß', 'ss', true),
      ('é', 'è', true),
      ('é', 'e', false),
      // Nearly every line has a blank, and the line break always is there.
      ('a ', 'a', true),
      (r'a\n', 'a', true),
      (r'\w', '-', true),
      // Only the three that a line has most seldom.
      ('abcd', 'ab', false),
      ('abcd', 'abc', true),
      ('abc=', 'abc', false),
      ('=abc', 'abc', false),
      ('ab=c', 'abc', false),
      // A set with too much does not count: 4 for each of a word, 20 for what is
      // not in ASCII, 3 for the others, and 120 at most.
      ('[a-zA-D]', '-', false),
      ('[a-zA-E]', '-', true),
      (r'[a-z\-+*%]', '(', false),
      (r'[a-zA-B\-+*]', '(', true),
      ('[a-yé]', '-', false),
      ('[a-zé]', '-', true),
    ]) {
      expect(_isPossible(pattern, text), isPossible, reason: '$pattern, $text');
    }
  });

  test('what a line has is asked once for a line', () {
    final expression = Expression('b');
    final present = NextMask.none();
    expect(expression.isPossibleIn(1, present), isFalse);
    present.addUnit(0x62);
    expect(expression.isPossibleIn(1, present), isFalse);
    expect(expression.isPossibleIn(2, present), isTrue);
  });
}
