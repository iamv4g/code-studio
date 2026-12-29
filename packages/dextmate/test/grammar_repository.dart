import 'package:dextmate/src/raw_grammar.dart';
import 'package:dextmate/src/rule.dart';

/// Grammars that are all there. Of two with the same name it has the last one.
class GrammarRepository(
  Iterable<RawGrammar> grammars, {

  /// The scopes of the grammars that are added to one.
  final Map<String, List<String>> injected = const {},
}) implements IGrammarRepository {
  final Map<String?, RawGrammar> _grammars = {
    for (final grammar in grammars) grammar.scopeName: grammar,
  };

  @override
  bool has(String scopeName) => _grammars.containsKey(scopeName);

  @override
  RawGrammar? lookup(String scopeName) => _grammars[scopeName];

  @override
  List<String> injections(String scopeName) => injected[scopeName] ?? const [];
}
