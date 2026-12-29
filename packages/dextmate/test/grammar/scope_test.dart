import 'package:dextmate/src/grammar/scope.dart';
import 'package:dextmate/src/matcher.dart';
import 'package:dextmate/src/raw_grammar.dart';
import 'package:dextmate/src/rule.dart';
import 'package:test/test.dart';

import '../grammar_repository.dart';

void main() {
  final root = Scope.root('a', const []);

  test('blanks separate scopes', () {
    expect(root.push('b c').names, ['a', 'b', 'c']);
    expect(root.push('b c').parent!.names, ['a', 'b']);
    // As upstream splits it.
    expect(root.push('b  c').names, ['a', 'b', '', 'c']);
    expect(root.push('').names, ['a', '']);
    expect(root.push(null), same(root));
    expect('${root.push('b c')}', 'a b c');
  });

  test('the same scope is one object', () {
    expect(root.push('b c'), same(root.push('b c')));
    expect(root.push('b').push('b'), isNot(same(root.push('b'))));
  });

  test('equal are those with the same names', () {
    final scope = root.push('b c');
    expect(scope.equals(scope), isTrue);
    expect(scope.equals(root.push('b').push('c')), isTrue);
    expect(scope.equals(root.push('b')), isFalse);
    expect(root.push('b').equals(scope), isFalse);
    expect(scope.equals(root.push('x c')), isFalse);
    expect(scope.equals(root.push('b x')), isFalse);
    expect(scope.equals(Scope.root('b', const []).push('c')), isFalse);
  });

  test('can be compared up to a scope around them', () {
    final (outer, other) = (root.push('b'), root.push('x'));
    bool areEqual(Scope a, Scope b) =>
        a.equals(b, outer: outer, otherOuter: other);

    expect(areEqual(outer.push('c d'), other.push('c d')), isTrue);
    expect(areEqual(outer.push('c d'), other.push('c')), isFalse);
    expect(areEqual(outer.push('d'), other.push('c d')), isFalse);
    expect(areEqual(outer.push('c'), other.push('d')), isFalse);
    expect(areEqual(outer, other), isTrue);
  });

  test('a scope does not keep all that a text makes', () {
    final root = Scope.root('a', const []);
    final first = root.push('n0');
    for (var i = 1; i < 1000; i++) {
      root.push('n$i');
    }
    expect(root.push('n0'), same(first));
    root.push('n1000');
    expect(root.push('n0'), isNot(same(first)));
    expect(root.push('n0').equals(first), isTrue);
  });

  test('has the injections whose selector matches it', () {
    final rule = RuleFactory(
      GrammarRepository(const []),
      ExpressionCache(),
      const RawGrammar({}),
    ).root;
    final injections = [
      for (final selector in ScopeSelector.parseAll('L:b, a - b, a b c'))
        Injection(selector, rule),
    ];
    final root = Scope.root('a', injections);
    expect(root.namesToMatch, 3);
    expect(root.injections, [injections[1]]);
    expect(root.namesToMatch, 0);
    expect(root.push('b').namesToMatch, 6);
    expect(root.push('b').injections, [injections[0]]);
    expect(root.push('b c').injections, [injections[0], injections[2]]);
  });
}
