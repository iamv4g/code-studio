// Upstream: upstream_packages/vscode-textmate/src/tests/matcher.test.ts
import 'package:dextmate/src/matcher.dart';
import 'package:test/test.dart';

const _kTests = [
  ('foo', ['foo'], true),
  ('foo', ['bar'], false),
  ('- foo', ['foo'], false),
  ('- foo', ['bar'], true),
  ('- - foo', ['bar'], false),
  ('bar foo', ['foo'], false),
  ('bar foo', ['bar'], false),
  ('bar foo', ['bar', 'foo'], true),
  ('bar - foo', ['bar'], true),
  ('bar - foo', ['foo', 'bar'], false),
  ('bar - foo', ['foo'], false),
  ('bar, foo', ['foo'], true),
  ('bar, foo', ['bar'], true),
  ('bar, foo', ['bar', 'foo'], true),
  ('bar, -foo', ['bar', 'foo'], true),
  ('bar, -foo', ['yo'], true),
  ('bar, -foo', ['foo'], false),
  ('(foo)', ['foo'], true),
  ('(foo - bar)', ['foo'], true),
  ('(foo - bar)', ['foo', 'bar'], false),
  ('foo bar - (yo man)', ['foo', 'bar'], true),
  ('foo bar - (yo man)', ['foo', 'bar', 'yo'], true),
  ('foo bar - (yo man)', ['foo', 'bar', 'yo', 'man'], false),
  ('foo bar - (yo | man)', ['foo', 'bar', 'yo', 'man'], false),
  ('foo bar - (yo | man)', ['foo', 'bar', 'yo'], false),
  (
    'R:text.html - (comment.block, text.html source)',
    ['text.html', 'bar', 'source'],
    false,
  ),
  (
    'text.html.php - (meta.embedded | meta.tag), L:text.html.php meta.tag, L:source.js.embedded.html',
    ['text.html.php', 'bar', 'source.js'],
    true,
  ),
];

bool _matches(String selector, List<String> scopes) =>
    ScopeSelector.parseAll(selector).any((s) => s.matches(scopes));

void main() {
  for (final (index, (expression, input, result)) in _kTests.indexed) {
    test('Matcher Test #$index', () {
      expect(_matches(expression, input), result);
    });
  }

  test('a name also means what is more exact', () {
    expect(_matches('string.quoted', ['string.quoted.double.dart']), isTrue);
    expect(_matches('string.quoted', ['string']), isFalse);
    expect(_matches('string.quoted', ['string.quotedly']), isFalse);
    expect(_matches('string.quoted', ['a.string.quoted']), isFalse);
    expect(_matches('string', ['']), isFalse);
  });

  test('each name needs a scope of its own', () {
    expect(_matches('a a', ['a']), isFalse);
    expect(_matches('a a', ['a.b', 'x', 'a.c']), isTrue);
    expect(_matches('a b c', ['a', 'c', 'b']), isFalse);
  });

  test('L: and R: say which match wins', () {
    List<SelectorPriority> priorities(String selector) => [
      for (final selector in ScopeSelector.parseAll(selector))
        selector.priority,
    ];
    expect(priorities('L:a, b, R:c'), [
      SelectorPriority.high,
      SelectorPriority.normal,
      SelectorPriority.low,
    ]);
    // Upstream says on the console that it does not know it, and goes on.
    expect(priorities('X: a'), [SelectorPriority.normal]);
    expect(_matches('X: a', ['a']), isTrue);
    // Only at the start, and only one sign long.
    expect(_matches('a R:b', ['a', 'b']), isFalse);
    expect(_matches('ab: c', ['c']), isFalse);
    expect(priorities('ab:'), [SelectorPriority.normal]);
    expect(_matches('ab:', ['ab:']), isTrue);
  });

  test('a selector that breaks off does not throw', () {
    expect(ScopeSelector.parseAll(''), isEmpty);
    expect(_matches('L:', ['a']), isTrue);
    expect(_matches('-', ['a']), isFalse);
    expect(_matches('(a', ['a']), isTrue);
    expect(_matches('(a |', ['b']), isTrue);
    expect(_matches('(b |, | a)', ['a']), isTrue);
    expect(_matches('a)', ['a']), isTrue);
    expect(_matches('a) b, c', ['c']), isFalse);
    expect(_matches('a b,', ['b']), isFalse);
  });

  test('parentheses can stand within others', () {
    const selector = 'a - (b | (c - (d, e)))';
    expect(_matches(selector, ['a']), isTrue);
    expect(_matches(selector, ['a', 'b']), isFalse);
    expect(_matches(selector, ['a', 'c']), isFalse);
    expect(_matches(selector, ['a', 'c', 'e']), isTrue);
  });
}
