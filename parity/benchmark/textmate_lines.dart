import 'dart:convert';
import 'dart:typed_data';

import 'package:dextmate/src/grammar/grammar.dart';
import 'package:dextmate/src/grammar/line_state.dart';
import 'package:dextmate/src/grammar/token_encoder.dart';
import 'package:dextmate/src/packed_grammar.dart';
import 'package:dextmate/src/raw_grammar.dart';
import 'package:dextmate/src/rule.dart';
import 'package:dextmate/src/theme.dart';

import 'measure.dart';
import 'textmate_example.dart';

class const _Repository() implements IGrammarRepository {
  @override
  bool has(String scopeName) => false;

  @override
  RawGrammar? lookup(String scopeName) => null;

  @override
  List<String> injections(String scopeName) => const [];
}

Grammar _newGrammar() => Grammar(
  RawGrammar(jsonDecode(kExampleGrammar) as Map<String, Object?>),
  const _Repository(),
);

Grammar _newPackedGrammar(Uint8List pack) {
  final expressions = ExpressionCache();
  return Grammar(
    PackedGrammar(pack, expressions).grammar,
    const _Repository(),
    expressions,
  );
}

int _tokens(Grammar grammar, TokenEncoder encoder, Iterable<String> lines) {
  LineState? state;
  var sum = 0;
  for (final line in lines) {
    final result = grammar.tokenizeLine(line, state);
    state = result.state;
    sum += encoder.encode(result).tokens.length ~/ 2;
  }
  return sum;
}

TokenEncoder _newEncoder() => TokenEncoder(
  TokenTheme.parse(RawTheme({'settings': jsonDecode(kExampleTheme)})),
  const GrammarConfiguration(),
);

void main() {
  final grammar = _newGrammar();
  final encoder = _newEncoder();
  final found = <TokenizedLine>[];
  LineState? state;
  var text = '';
  for (final line in kExampleLines) {
    final result = grammar.tokenizeLine(line, state);
    found.add(result);
    state = result.state;
    for (final token in result.tokens) {
      text += '${token.start} ${token.scope} ';
    }
  }
  var sum = 0;
  for (final unit in text.codeUnits) {
    sum = (sum * 31 + unit) % 1000003;
  }
  check('scopes', sum);
  var numbers = 0;
  for (final line in found) {
    for (final number in encoder.encode(line).tokens) {
      numbers = (numbers * 31 + number) % 1000003;
    }
  }
  check('numbers', numbers);

  measure('lines: the names of the scopes of one', kExampleLines.length, (_) {
    LineState? state;
    for (final line in kExampleLines) {
      final result = grammar.tokenizeLine(line, state);
      state = result.state;
      for (final token in result.tokens) {
        sum += token.scope.names.length & 1;
      }
    }
  });
  measure('lines: the tokens of one', kExampleLines.length, (_) {
    sum += _tokens(grammar, encoder, kExampleLines) & 1;
  });
  measure('new: a grammar with its first line', 1, (_) {
    sum += _tokens(_newGrammar(), encoder, kExampleLines.take(1)) & 1;
  });
  measure('new: a grammar with all lines', 1, (_) {
    sum += _tokens(_newGrammar(), encoder, kExampleLines) & 1;
  });
  final pack = packGrammar(kExampleGrammar);
  measure('packed: a grammar with its first line', 1, (_) {
    sum += _tokens(_newPackedGrammar(pack), encoder, kExampleLines.take(1)) & 1;
  });
  measure('packed: a grammar with all lines', 1, (_) {
    sum += _tokens(_newPackedGrammar(pack), encoder, kExampleLines) & 1;
  });
  measure('theme: another one for a line', kExampleLines.length, (_) {
    final encoder = _newEncoder();
    for (final line in found) {
      sum += encoder.encode(line).tokens.length & 1;
    }
  });
  keep(sum);
}
