import 'package:dextmate/src/regex/char_set.dart';
import 'package:dextmate/src/regex/next_mask.dart';
import 'package:dextmate/src/regex/node.dart';
import 'package:dextmate/src/regex/oniguruma_reader.dart';
import 'package:test/test.dart';

/// The characters of [mask], with `…` for all that are not in ASCII and `$` for
/// the end of the text. Of these characters none can be asked for themselves.
String _textOf(NextMask mask) => [
  for (var i = 0; i < 128; i++)
    if (mask.has(i)) String.fromCharCode(i),
  if (mask.has(NextKind.other.value)) '…',
  if (mask.has(NextKind.end.value)) r'$',
].join();

/// With what [pattern] can go on if `;` stands behind it.
String _nextOf(String pattern) => _textOf(
  NextFinder().before(
    readOniguruma(pattern).root,
    NextMask.of(CharSet.single(0x3b)),
  ),
);

/// What stands in the group of the whole match of [pattern].
Node _nodeOf(String pattern) => switch (readOniguruma(pattern).root) {
  GroupNode(:final body) => body,
  final node => node,
};

void main() {
  test('a mask is the same out of its bytes', () {
    for (final mask in [
      NextMask.none(),
      NextMask.all(),
      NextMask.of(CharSet.range(0x61, 0x7a))..add(.end),
      NextMask.of(CharSet.single(0))..add(.other),
    ]) {
      expect(NextMask.ofBytes(mask.toBytes()).key, mask.key);
    }
  });

  test('masks of sets', () {
    for (final set in [
      CharSet([(0, 31), (64, 64)]),
      CharSet([(31, 32), (63, 95), (97, 127)]),
      CharSet([(5, 70), (127, 130)]),
      CharSet.range(0x80, kMaxCodePoint),
      CharSet.single(0x10000),
      CharSet.single(0x80),
      CharSet.range(0x7f, 0x80),
      for (var i = 0; i < 128; i++) CharSet.single(i),
      CharSet.empty,
      CharSet.any,
    ]) {
      final mask = NextMask.of(set);
      final bytes = mask.toBytes();
      expect(bytes, hasLength(130));
      for (var i = 0; i < 128; i++) {
        expect(mask.has(i), set.contains(i), reason: '$i in $set');
        expect(bytes[i], set.contains(i) ? 1 : 0);
      }
      expect(mask.has(128), set.hasAnyOf(128, kMaxCodePoint));
      expect(mask.has(129), isFalse);
      expect(mask.isEmpty, set.isEmpty);
    }
  });

  test('all, none, both and either', () {
    final all = NextMask.all();
    final none = NextMask.none();
    expect(all.toBytes(), everyElement(1));
    expect(none.toBytes(), everyElement(0));
    expect(none.isEmpty, isTrue);
    expect((NextMask.none()..add(NextKind.end)).isEmpty, isFalse);
    expect((NextMask.none()..add(NextKind.other)).isEmpty, isFalse);
    final some = NextMask.of(
      CharSet([(0x41, 0x42), (0x61, 0x61), (0x80, 0x80)]),
    );
    final others = NextMask.of(CharSet([(0x42, 0x43), (0x61, 0x61)]));
    expect(_textOf(some | others), 'ABCa…');
    expect(_textOf(some & others), 'Ba');
    expect(_textOf(some.without(others)), 'A…');
    expect(_textOf(others.without(some)), 'C');
    expect(all.without(all).isEmpty, isTrue);
    expect(all.without(none).key, all.key);
    expect(some.meets(others), isTrue);
    expect(some.meets(NextMask.of(CharSet.range(0x43, 0x60))), isFalse);
    expect(none.meets(all), isFalse);
    expect((some & all).key, some.key);
    expect(some.key == others.key, isFalse);
    var one = NextMask.none();
    for (var kind = 0; kind < 130; kind++) {
      one |= NextMask.none()..add(NextKind(kind));
    }
    expect(one.key, all.key);
    expect({
      for (var kind = 0; kind < 130; kind++)
        (NextMask.none()..add(NextKind(kind))).key,
    }, hasLength(130));
    final kinds = <int>[];
    some.forEach(kinds.add);
    expect(kinds, [0x41, 0x42, 0x61, 128]);
  });

  test('with what expressions can begin', () {
    const begins = {
      '': ';',
      'ab': 'a',
      'a?b': 'ab',
      'a*': ';a',
      'a+': 'a',
      'a{0}': ';',
      '(?:a|b|)c': 'abc',
      '[a-c]|é': 'abc…',
      '(a|(b))': 'ab',
      '(?>a?)': ';a',
      '(a?)(?:b){0}': ';a',
      '(?=a)': '',
      '(?=;)': ';',
      '(?=[a;]).': ';a',
      '(?=a)[ab]': 'a',
      '(?=ab|)[ab]': 'ab',
      '(?!a)[ab]': 'b',
      '(?!ab)[ab]': 'ab',
      '(?![ac]|b)[a-d]': 'd',
      '(?!a|bc)[a-d]': 'abcd',
      '(?!;)': '',
      r'(?!$)(?:a|$)': 'a',
      r'(?!a|$)(?:[ab]|$)': 'b',
      r'(?!a)(?:[ab]|$)': 'b',
      '(?<=a)b': 'b',
      '^a': 'a',
      r'$': '',
      r'$[\na]': '\n',
      r'(?:$|a)[\nab]?\z': '\na',
      r'\Z[\na]': '\n',
      r'\z\n?': '',
      r'\ba': 'a',
      r'\K': ';',
      '(?(a)b|c)': 'ac',
      '(?(a?)b|c)': 'abc',
      '(a)?(?(1)b|c)': 'abc',
      r'(a)?(?(1)$|x?)': ';ax',
      '(?~|)a': 'a',
      r'\g<1>(a|b){0}': 'ab',
      r'(b\g<1>?)': 'b',
      // With `ʾ` it is `ẚ`.
      '(?i)a': 'Aa…',
      '(?i)k': 'Kk…',
      '(?i)s': 'Ss…',
      '(?i)fa': 'Ff…',
      '(?i)é': '…',
      '(?i)\x80': '…',
      '(?i)ßa': 'Ss…',
      '(?i)1': '1',
      '(?i)st': 'Ss…',
    };
    begins.forEach((pattern, expected) {
      expect(_nextOf(pattern), expected, reason: pattern);
    });
  });

  test('the end of the text', () {
    const begins = {
      r'\z': r'$',
      r'$': '\n\$',
      r'\Z': '\n\$',
      r'a|\z': r'a$',
      r'(?!a)(?:[ab]|\z)': r'b$',
      r'(?!\z)(?:a|\z)': r'a$',
      r'(?!$)(?:a|\z)': 'a',
      r'(?=a|$)[ab]?\z': r'a$',
    };
    begins.forEach((pattern, expected) {
      final root = readOniguruma(pattern).root;
      final next = NextFinder().before(root, NextMask.all());
      expect(_textOf(next), expected, reason: pattern);
    });
  });

  test('each kind has itself in common, and nothing else', () {
    final masks = [
      for (var kind = 0; kind < 130; kind++)
        NextMask.none()..add(NextKind(kind)),
    ];
    final all = NextMask.all();
    for (final (kind, mask) in masks.indexed) {
      expect(mask.meets(all), isTrue);
      expect(all.without(mask).meets(mask), isFalse);
      expect(mask.meets(masks[(kind + 1) % 130]), isFalse);
      expect(all.without(mask).has(kind), isFalse);
    }
  });

  test('what stands behind the characters that are skipped', () {
    final skipped = NextMask.of(CharSet.range(0x61, 0x7a));
    const behind = {
      r'[a-z]+\(': '(',
      r'[a-z0]\(': '(0',
      r'\([a-z]': '(',
      'a': ';',
      // What the look excludes stands before the skipped ones.
      r'(?!\()[a-z(]': '(;',
    };
    behind.forEach((pattern, expected) {
      final next = NextFinder(
        skipped: skipped,
      ).before(readOniguruma(pattern).root, NextMask.of(CharSet.single(0x3b)));
      expect(_textOf(next), expected, reason: pattern);
    });
  });

  test('an absent function can hide what stands next', () {
    for (final (pattern, isHiding) in [
      ('a', false),
      ('(?:a|b)', false),
      ('(?~a)', true),
      ('(?~|a)', true),
      ('(?:b|(c(?~a))*)', true),
      ('(?:b|(c(?~|a))*)', true),
      ('(?<=a|bc)', false),
      (r'(a){0}\g<1>(?<=b)', false),
      (r'(a){0}(?<=b\g<1>)', true),
      (r'(a){0}(?:b|(?<!b|(?:\g<1>)))', true),
    ]) {
      expect(hasLimits(readOniguruma(pattern).root), isHiding, reason: pattern);
    }
    final next = NextFinder(hasLimits: true)
        .before(readOniguruma('(?!a)[ab]').root, NextMask.all());
    expect(_textOf(next), 'ab');
  });

  test('where nothing is known, all is possible', () {
    for (final pattern in [r'(a)\1', '(?~a)', r'(?<n>a|b\g<n>)']) {
      final next = NextFinder().of(readOniguruma('(?:$pattern){1}').root);
      expect((next.taken | next.passed).isEmpty, isFalse, reason: pattern);
    }
    expect(_nextOf('(?~a)').length, 130);
  });

  test('a group that begins with itself, which is not valid', () {
    final call = CallNode();
    final group = GroupNode(
      1,
      AlternationNode([
        const TextNode([0x61]),
        SequenceNode([
          call,
          const TextNode([0x62]),
        ]),
      ]),
    );
    call.target = group;
    expect(_textOf(NextFinder().of(group).taken).length, 130);
  });

  test('what one character decides', () {
    ({String set, bool atEnd})? next(String pattern) =>
        switch (nextSetOf(_nodeOf(pattern))) {
          (:final set, :final atEnd) => (set: '$set', atEnd: atEnd),
          null => null,
        };
    expect(next('[ab]'), (set: '61-62', atEnd: false));
    expect(next('a|b|d'), (set: '61-62 64', atEnd: false));
    expect(next(r'a|$'), (set: 'a 61', atEnd: true));
    expect(next(r'$|a'), (set: 'a 61', atEnd: true));
    expect(next('ab'), isNull);
    expect(next('a|bc'), isNull);
    expect(next(r'\z'), isNull);
    expect(next('^'), isNull);
  });

  test('a set of single characters', () {
    String? single(String pattern) => singleSetOf(_nodeOf(pattern))?.toString();
    expect(single('a'), '61');
    expect(single('(?i)b'), '42 62');
    expect(single('(?i)ß'), isNull);
    expect(single('(?>a|[bc])'), '61-63');
    expect(single('a|bc'), isNull);
    expect(single('(a)'), isNull);
    expect(single(''), isNull);
  });
}
