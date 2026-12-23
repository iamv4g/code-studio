import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart' show ILanguageIdCodec;
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/before_edit_position_mapper.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/brackets.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/parser.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/tokenizer.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';

import 'measure.dart';

class const _Codec() implements ILanguageIdCodec {
  @override
  LanguageId encodeLanguageId(String languageId) =>
      LanguageId(int.parse(languageId.substring(1)));

  @override
  String decodeLanguageId(LanguageId languageId) => 'l${languageId.value}';
}

class _Source(final List<LineTokens> _lines)
    implements ITokenizerSource, ILineTokensSource {
  @override
  int get lineCount => _lines.length;

  @override
  int getLineLength(int lineNumber) => _lines[lineNumber - 1].textLength;

  @override
  ILineTokensSource get tokenization => this;

  @override
  LineTokens getLineTokens(int lineNumber) => _lines[lineNumber - 1];
}

/// Gives tokens that were read before, so that only the parser is measured.
class _TokenList(final List<Token> _tokens) implements ITokenizer {
  int _next = 0;

  @override
  Length get offset => .zero;

  @override
  Token? read() => _next < _tokens.length ? _tokens[_next++] : null;

  @override
  Token? peek() => _next < _tokens.length ? _tokens[_next] : null;

  @override
  void skip(Length length) => throw UnsupportedError('skip');
}

/// The same work as in `bracket_pairs.ts`.
void main() {
  _measureLines(100);
  _measureLines(10000);
}

LineTokens _line(String text) => LineTokens.fromTextAndMetadata([
  for (final part in text.split(' '))
    (text: '$part ', metadata: const TokenMetadata(1 << 10)),
], const _Codec());

/// A function of 10 lines, with a loop in it.
String _lineAt(int i) => switch (i % 10) {
  0 => 'function name$i(first, second) {',
  1 => '  for (const item of list[$i]) {',
  8 => '  }',
  9 => '}',
  _ => '    call(item, [first, (second)]);',
};

int _countNodes(AstNode node) {
  var result = 1;
  for (var i = 0; i < node.childrenLength; i++) {
    if (node.getChild(i) case final child?) {
      result += _countNodes(child);
    }
  }
  return result;
}

void _measureLines(int lines) {
  final configuration = ResolvedLanguageConfiguration(
    'l0',
    const LanguageConfiguration(
      brackets: [
        (open: '{', close: '}'),
        (open: '[', close: ']'),
        (open: '(', close: ')'),
      ],
    ),
  );
  final brackets = LanguageAgnosticBracketTokens(
    DenseKeyProvider(),
    (_) => configuration,
  );
  final all = [for (var i = 0; i < lines; i++) _line(_lineAt(i))];
  final source = _Source(all);
  final middle = lines ~/ 2 + 4;
  final typedSource = _Source([
    ...all.take(middle),
    _line('x${_lineAt(middle)}'),
    ...all.skip(middle + 1),
  ]);
  TextBufferTokenizer tokenize(_Source source) =>
      TextBufferTokenizer(source, brackets);
  final tokens = <Token>[];
  final tokenizer = tokenize(source);
  for (var token = tokenizer.read(); token != null; token = tokenizer.read()) {
    tokens.add(token);
  }

  var sum = 0;
  measure('$lines lines: read the tokens', tokens.length, (_) {
    final tokenizer = tokenize(source);
    while (tokenizer.read() != null) {
      sum++;
    }
  });
  measure('$lines lines: parse tokens', tokens.length, (_) {
    sum += parseDocument(_TokenList(tokens), const []).childrenLength;
  });
  final typed = [
    TextEditInfo(Length(middle, 0), Length(middle, 0), const Length(0, 1)),
  ];
  final deleted = [TextEditInfo(Length(middle, 0), Length(middle, 1), .zero)];
  var tree = parseDocument(tokenize(source), const []);
  measure('$lines lines: parse after typing', 2, (_) {
    tree = parseDocument(tokenize(typedSource), typed, oldNode: tree);
    tree = parseDocument(tokenize(source), deleted, oldNode: tree);
  });
  keep(sum);
  check(
    '$lines lines',
    '${tokens.length} ${_countNodes(tree)} ${tree.length.lineCount}',
  );
}
