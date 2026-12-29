import '../matcher.dart';
import '../raw_grammar.dart';
import '../regex/machine.dart';
import '../regex/scanner.dart';
import '../rule.dart';
import 'line_state.dart';
import 'scope.dart';
import 'tokenize_string.dart';

/// What [Grammar.tokenizeLine] has found in a line.
class const TokenizedLine(
  final String text,

  /// There is always one at 0.
  final List<LineToken> tokens,

  /// For the next line.
  final LineState state, {

  /// Whether the line had too much work. The rest of it then belongs to the last
  /// token, and the next line begins as this one did.
  required final bool isGivenUp,
});

/// Finds the scopes in the lines of a file.
class Grammar(
  RawGrammar grammar,
  IGrammarRepository repository, [
  ExpressionCache? expressions,
]) {
  final RuleFactory _rules = RuleFactory(
    repository,
    expressions ?? ExpressionCache(),
    grammar,
  );
  final ScannedLine _line = ScannedLine();

  late final LineState _start = () {
    final rule = _rules.root;
    final scope = Scope.root(rule.name.source ?? 'unknown', _injections);
    return LineState(null, rule, scope: scope, contentScope: scope);
  }();

  /// Those that win come first, and otherwise it is the order of the grammars.
  List<Injection> get _injections {
    final all = [
      for (final (selectors, rule) in _rules.injections)
        for (final selector in ScopeSelector.parseAll(selectors))
          Injection(selector, rule),
    ];
    return [
      for (final priority in SelectorPriority.values)
        for (final injection in all)
          if (injection.selector.priority == priority) injection,
    ];
  }

  /// The tokens of the line [text], which comes without its end. [state] is that
  /// of the line before, and null for the first line of a file. No more than
  /// [steps] are made to find them.
  TokenizedLine tokenizeLine(
    String text,
    LineState? state, {
    int steps = Machine.defaultSteps,
  }) {
    _line.start('$text\n', steps: steps);
    final tokens = LineTokens();
    final before = state ?? _start;
    final tokenizer = StringTokenizer(
      _line,
      tokens,
      before,
      isFirstLine: state == null,
    );
    tokenizer
      ..checkWhile()
      ..run();
    final isGivenUp = _line.isGivenUp;
    return TokenizedLine(
      text,
      tokens.finish(tokenizer.state.contentScope, text.length),
      isGivenUp ? before : tokenizer.state,
      isGivenUp: isGivenUp,
    );
  }
}
