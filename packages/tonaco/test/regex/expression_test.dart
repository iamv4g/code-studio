import 'package:test/test.dart';
import 'package:tonaco/src/regex/expression.dart';
import 'package:tonaco/src/regex/next_mask.dart';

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

const _all = {...Place.values};
const _lineStart = {Place.lineStart};
const _notInWord = {Place.lineStart, Place.elsewhere};

bool _isPossible(String pattern, String text) {
  final present = NextMask.none();
  text.codeUnits.forEach(present.addUnit);
  return Expression(pattern).isPossibleIn(1, present);
}

void main() {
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
      ('a', _all, _all),
      ('^a', _lineStart, _lineStart),
      (r'\Aa', _lineStart, _lineStart),
      (r'\Ga', <Place>{}, _all),
      (r'\ba', _notInWord, _notInWord),
      (r'\Ba', _all, _all),
      ('(?:^|b)a', _all, _all),
      (r'(?:^|\b)a', _notInWord, _notInWord),
      ('(^)*a', _all, _all),
      ('(?:^b)+a', _lineStart, _lineStart),
      ('(?>^)a', _lineStart, _lineStart),
      ('(^)a', _lineStart, _lineStart),
      (r'(^){0}\g<1>a', _lineStart, _lineStart),
      ('(?=^)a', _lineStart, _lineStart),
      ('(?!^)a', _all, _all),
      ('a^', _all, _all),
      ('(?=a)^', _lineStart, _lineStart),
      ('(?:)^', _lineStart, _lineStart),
      ('.*a', _lineStart, _all),
      (r'(?<=\w)a', {Place.inWord, Place.elsewhere}, null),
      (r'(?<!\w)a', _notInWord, _notInWord),
      (r'(?<=\n)a', _notInWord, _notInWord),
      (r'(?<!\s)a', {Place.inWord, Place.elsewhere, Place.lineStart}, _all),
      ('(?<=ab)a', _all, _all),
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
    expect(_placesOf('$groups(^)\\g<1>a').$1, _lineStart);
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
    expression.giveUpIn(2);
    expect(expression.isPossibleIn(2, present), isFalse);
    expect(expression.isPossibleIn(3, present), isTrue);
  });
}
