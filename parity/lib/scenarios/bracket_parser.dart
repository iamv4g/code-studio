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

import '../scenario.dart';

/// Covers `brackets.ts`, `tokenizer.ts` and `parser.ts`.
class BracketParserScenario extends Scenario {
  const BracketParserScenario();

  static const _pairs = [
    ['{', '}'], ['[', ']'], ['(', ')'], ['<', '>'], //
    ['begin', 'end'], ['if', 'end if'], ['case', 'endcase'],
    ['casez', 'endcase'], [r'\left(', r'\right)'], [r'\left(', r'\right.'],
    [r'${', '}'], ['do', 'END'], ['é', 'è'], ['.x', 'x.'],
    ['{{', '}}'], ['{{', '}'], ['/*', '*/'], ['</', '/>'],
  ];

  static const _texts = [
    '{', '}', '[', ']', '(', ')', '<', '>', ' ', 'a', '_', '  ', 'x', '.', //
    'begin', 'end', 'End', 'END', 'if', 'case', 'casez', 'endcase', 'do',
    r'\left(', r'\right)', r'\right.', r'$', 'é', 'è', '😀', 'begi', 'n',
    '{{', '}}', '/', '*', '/>',
  ];

  @override
  String get name => 'bracketParser';

  /// `[text, metadata]`. Two languages, mostly outside of comments and strings.
  static List<Object?> _token(Rng rng) => [
    [
      for (
        var i =
                rng.below(60) == 0 ? 500 : 1 + rng.below(4), //
            text = _texts[rng.below(_texts.length)];
        i > 0;
        i--
      )
        i > 10 ? text : _texts[rng.below(_texts.length)],
    ].join(),
    (rng.below(4) == 0 ? 1 : 0) |
        (rng.below(5) == 0 ? rng.below(4) : 0) << kTokenTypeOffset |
        (rng.below(8) == 0 ? 0 : kBalancedBracketsMask),
  ];

  /// An empty line can have a token, which only says its language.
  static List<Object?> _line(Rng rng) => switch (rng.below(5)) {
    0 when rng.below(2) == 0 => [
      ['', _token(rng)[1]],
    ],
    final count => [for (var i = count; i > 0; i--) _token(rng)],
  };

  static int _lengthOf(Iterable<Object?> tokens) => tokens.fold(
    0,
    (sum, token) => sum + ((token! as List<Object?>).first! as String).length,
  );

  @override
  Object? generate(Rng rng) {
    var lines = [for (var i = 1 + rng.below(6); i > 0; i--) _line(rng)];
    if (rng.below(12) == 0) {
      // So many lines that the texts between brackets end by themselves
      lines = [
        for (var i = 0; i < 40; i++)
          rng.below(9) == 0 ? _line(rng) : <Object?>[],
        ...lines,
      ];
    }

    final documents = <Object?>[lines];
    final edits = <Object?>[];
    for (var i = rng.below(4); i > 0; i--) {
      lines = [...lines];
      final changes = <Object?>[];
      if (rng.below(3) == 0) {
        final start = rng.below(lines.length);
        final count = rng.below(lines.length - start);
        final added = [for (var j = rng.below(3); j > 0; j--) _line(rng)];
        lines.replaceRange(start, start + count, added);
        changes.add([
          [start, 0],
          [start + count, 0],
          [added.length, 0],
        ]);
      } else {
        for (var j = 0; j < lines.length; j++) {
          if (rng.below(lines.length) > 1) {
            continue;
          }
          final line = lines[j];
          final start = rng.below(line.length + 1);
          final end = start + rng.below(line.length - start + 1);
          final added = rng.below(2) == 0 ? <Object?>[] : [_token(rng)];
          lines[j] = [...line.take(start), ...added, ...line.skip(end)];
          changes.add([
            [j, _lengthOf(line.take(start))],
            [j, _lengthOf(line.take(end))],
            [0, _lengthOf(added)],
          ]);
        }
      }
      documents.add(lines);
      edits.add(changes);
    }

    return {
      'brackets': [
        for (var i = 0; i < 2; i++)
          [
            for (var j = rng.below(7); j > 0; j--)
              _pairs[rng.below(_pairs.length)],
          ],
      ],
      'documents': documents,
      'edits': edits,
    };
  }

  static List<int> _show(Length length) => [
    length.lineCount,
    length.columnCount,
  ];

  static List<int> _ids(SmallImmutableSet set) => [
    for (var id = 0; id < 40; id++)
      if (set.has(id)) id,
  ];

  static Object? _describeToken(Token? token) => switch (token) {
    null => null,
    TextToken(:final length) => [0, _show(length)],
    BracketToken(:final length, :final bracketId, :final bracketIds) => [
      token is OpeningBracketToken ? 1 : 2,
      _show(length),
      bracketId,
      _ids(bracketIds),
      token.astNode.text,
    ],
  };

  static Object? _describe(AstNode node) => [
    switch (node) {
      TextAstNode() => 0,
      BracketAstNode(:final text) => text,
      PairAstNode() => 2,
      InvalidBracketAstNode() => 3,
      ListAstNode() => 4,
    },
    node.listHeight,
    _show(node.length),
    _ids(node.missingOpeningBracketIds),
    node.children.map(_describe).toList(),
  ];

  static List<Object?> _readAll(ITokenizer tokenizer) {
    final result = <Object?>[];
    while (tokenizer.peek() != null) {
      result.add(_describeToken(tokenizer.read()));
    }
    return result;
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = [
      for (final pairs in input['brackets']! as List<Object?>)
        ResolvedLanguageConfiguration(
          'l',
          LanguageConfiguration(
            brackets: [
              for (final pair in pairs! as List<Object?>)
                if (pair case [final String open, final String close])
                  (open: open, close: close),
            ],
          ),
        ),
    ];
    final documents = [
      for (final lines in input['documents']! as List<Object?>)
        _Source([
          for (final line in lines! as List<Object?>)
            LineTokens.fromTextAndMetadata([
              for (final token in line! as List<Object?>)
                if (token case [final String text, final int metadata])
                  (text: text, metadata: TokenMetadata(metadata)),
            ], const _Codec()),
        ]),
    ];
    LanguageAgnosticBracketTokens createBrackets() =>
        LanguageAgnosticBracketTokens(
          DenseKeyProvider(),
          (languageId) => configurations[int.parse(languageId.substring(1))],
        );

    final brackets = createBrackets();
    final single = brackets.getSingleLanguageBracketTokens('l0');
    ITokenizer tokenize(_Source source) =>
        TextBufferTokenizer(source, brackets);

    var tree = parseDocument(tokenize(documents.first), const []);
    final trees = [_describe(tree)];
    for (final (i, changes) in (input['edits']! as List<Object?>).indexed) {
      tree = parseDocument(tokenize(documents[i + 1]), [
        for (final change in changes! as List<Object?>)
          if (change case [final start, final end, final length])
            TextEditInfo(_toLength(start), _toLength(end), _toLength(length)),
      ], oldNode: tree);
      trees.add(_describe(tree));
    }

    // Upstream has no token for a bracket with upper case letters, and the
    // FastTokenizer does not expect that.
    final canBeFast = configurations.first.underlyingConfig.brackets!.every(
      (pair) => pair.close != 'END',
    );
    final text = [for (final line in documents.first._lines) line.lineContent]
        .join('\n');

    return [
      single.isEmpty,
      single.regExpPattern?.replaceAll(r'\$', r'$').replaceAll(r'\{', '{'),
      brackets.didLanguageChange('l1'),
      for (final text in _texts) _describeToken(brackets.getToken(text, 'l1')),
      brackets.didLanguageChange('l1'),
      for (var id = 0; id < 8; id++)
        single.findClosingTokenText(.empty.add(id)),
      for (final document in documents) _readAll(tokenize(document)),
      trees,
      _describe(
        parseDocument(
          tokenize(documents.last),
          const [],
          createImmutableLists: true,
        ),
      ),
      if (canBeFast) ...[
        _readAll(FastTokenizer(text, single)),
        _describe(parseDocument(FastTokenizer(text, single), const [])),
      ],
    ];
  }

  static Length _toLength(Object? value) => switch (value) {
    [final int lineCount, final int columnCount] => Length(
      lineCount,
      columnCount,
    ),
    _ => throw ArgumentError.value(value),
  };
}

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
