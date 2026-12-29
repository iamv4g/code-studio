import 'package:dextmate/src/grammar/line_state.dart';
import 'package:dextmate/src/grammar/scope.dart';
import 'package:dextmate/src/raw_grammar.dart';
import 'package:dextmate/src/rule.dart';
import 'package:test/test.dart';

import '../grammar_repository.dart';

void main() {
  final root = RuleFactory(
    GrammarRepository(const []),
    ExpressionCache(),
    const RawGrammar({
      'patterns': [
        {'begin': 'a', 'end': 'b'},
        {'begin': 'c', 'while': 'd'},
      ],
    }),
  ).root;
  final [block, lines] = [
    for (final pattern in root.compile().patterns) pattern.rule!,
  ];
  final scope = Scope.root('a', const []);
  final start = LineState(null, root, scope: scope, contentScope: scope);

  LineState state({
    LineState? parent,
    Rule? rule,
    String name = 'n',
    String content = 'c',
    String? end,
    bool hasLineEnd = false,
  }) {
    final around = parent ?? start;
    final inner = around.contentScope.push(name);
    return LineState(
      around,
      rule ?? block,
      scope: inner,
      contentScope: inner.push(content),
      end: end,
      hasLineEnd: hasLineEnd,
    );
  }

  test('the start of a file is behind no line', () {
    expect(start.hasLineEnd, isFalse);
  });

  test('states are equal when all of them are', () {
    expect(state().equals(state()), isTrue);
    expect(start.equals(state()), isFalse);
    expect(state().equals(start), isFalse);
    final others = [
      state(parent: state()),
      state(rule: lines),
      state(name: 'x'),
      state(content: 'x'),
      state(end: ''),
      state(hasLineEnd: true),
    ];
    for (final other in others) {
      expect(state().equals(other), isFalse);
      expect(other.equals(other), isTrue);
      // Also when the rule around it is another one.
      expect(state(parent: state()).equals(state(parent: other)), isFalse);
      expect(state(parent: other).equals(state(parent: other)), isTrue);
    }
  });

  test('knows how deep it is, and which rules ask each line', () {
    final outer = state(rule: lines);
    final middle = state(parent: outer);
    final inner = state(parent: middle, rule: lines);
    expect([start.depth, outer.depth, inner.depth], [1, 2, 4]);
    expect(start.outerWhile, isNull);
    expect(outer.outerWhile, isNull);
    expect(middle.outerWhile, same(outer));
    expect(inner.outerWhile, same(outer));
    expect(state(parent: inner).outerWhile, same(inner));
  });

  test('ends without the scope of the content', () {
    final ended = state(end: 'e', hasLineEnd: true).atEnd;
    expect(ended.contentScope, same(ended.scope));
    expect(
      ended.equals(
        LineState(
          start,
          block,
          scope: scope.push('n'),
          contentScope: scope.push('n'),
          end: 'e',
          hasLineEnd: true,
        ),
      ),
      isTrue,
    );
    expect(ended.atEnd, same(ended));
  });
}
