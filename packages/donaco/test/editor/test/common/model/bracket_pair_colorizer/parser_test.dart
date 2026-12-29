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
import 'package:test/test.dart';

import 'tokenized_document.dart';

// No upstream test covers the parser on its own. The tests of the pairs of
// brackets in a text model use it.
void main() {
  final brackets = LanguageAgnosticBracketTokens(
    DenseKeyProvider(),
    (languageId) => ResolvedLanguageConfiguration(
      languageId,
      const LanguageConfiguration(
        brackets: [(open: '{', close: '}'), (open: '(', close: ')')],
      ),
    ),
  );

  ITokenizer tokenize(String text) => TextBufferTokenizer(
    TokenizedDocument([
      (
        text: text,
        languageId: 'a',
        tokenType: .other,
        hasBalancedBrackets: true,
      ),
    ]),
    brackets,
  );

  int count(AstNode node, bool Function(AstNode node) test) => node.children
      .fold(test(node) ? 1 : 0, (sum, child) => sum + count(child, test));

  test('an empty text gives an empty list', () {
    final tree = parseDocument(tokenize(''), const []);
    expect(tree, isA<ListAstNode>());
    expect(tree.childrenLength, 0);
  });

  test('pairs, open brackets and closing ones too many', () {
    final pair = parseDocument(tokenize('{a}'), const []) as PairAstNode;
    expect(pair.child, isA<TextAstNode>());
    expect(pair.closingBracket?.text, '}');

    final open = parseDocument(tokenize('{('), const []) as PairAstNode;
    expect(open.closingBracket, isNull);
    expect((open.child! as PairAstNode).closingBracket, isNull);

    // `}` closes the outer one, and nothing the inner one.
    final skipped = parseDocument(tokenize('{(}'), const []) as PairAstNode;
    expect(skipped.closingBracket?.text, '}');
    expect((skipped.child! as PairAstNode).closingBracket, isNull);

    expect(
      parseDocument(tokenize(')'), const []),
      isA<InvalidBracketAstNode>(),
    );
  });

  test('a bracket with upper case letters does not end the fast parse', () {
    final tokens = BracketTokens.fromLanguage(
      ResolvedLanguageConfiguration(
        'a',
        const LanguageConfiguration(
          brackets: [(open: '{', close: '}'), (open: 'BEGIN', close: 'END')],
        ),
      ),
      DenseKeyProvider(),
    );
    const text = '{a} BEGIN {b} END {c}';
    // Upstream's tree ends before BEGIN.
    final tree = parseDocument(FastTokenizer(text, tokens), const []);
    expect(tree.length, const Length(0, text.length));
    expect(
      count(tree, (node) => node is PairAstNode && node.closingBracket != null),
      3,
    );
  });

  test('brackets in too many others are text', () {
    const depth = 5000;
    final tree = parseDocument(
      tokenize('${'{' * depth}${'}' * depth}'),
      const [],
    );
    expect(count(tree, (node) => node is PairAstNode), 150);
    expect(tree.length, isNot(Length.zero));
  });

  test('an edit reuses the nodes that it does not touch', () {
    final before = '{a} ' * 50;
    final oldTree = parseDocument(tokenize(before), const []);
    final old = <AstNode>{};
    bool isOld(AstNode node) => old.contains(node);
    count(oldTree, old.add);
    // Before the parser, which changes the old tree
    final size = old.length;

    final tree = parseDocument(
      tokenize('${before.substring(0, 100)}{${before.substring(100)}'),
      const [TextEditInfo(Length(0, 100), Length(0, 100), Length(0, 1))],
      oldNode: oldTree,
    );
    expect(tree.length, Length(0, before.length + 1));
    expect(count(tree, isOld), greaterThan(size ~/ 2));
  });

  group('a text without a bracket', () {
    LanguageAgnosticBracketTokens createBrackets(
      List<({String open, String close})> pairs,
    ) => LanguageAgnosticBracketTokens(
      DenseKeyProvider(),
      (languageId) => ResolvedLanguageConfiguration(
        languageId,
        LanguageConfiguration(brackets: pairs),
      ),
    );
    final languages = {
      'in a language that has some': createBrackets([(open: '{', close: '}')]),
      'in a language that has none': createBrackets([]),
    };
    _CountingDocument document(List<String> lines) => _CountingDocument([
      (
        text: lines.join('\n'),
        languageId: 'a',
        tokenType: .other,
        hasBalancedBrackets: true,
      ),
    ]);
    AstNode parseFast(String text, LanguageAgnosticBracketTokens brackets) =>
        parseDocument(
          FastTokenizer(text, brackets.getSingleLanguageBracketTokens('a')),
          const [],
        );

    for (final MapEntry(key: name, value: brackets) in languages.entries) {
      test('$name: the first tree is as long as the text', () {
        for (final text in ['a', '\n', 'a\nbc', 'a\n\nbc\n', '\r\na']) {
          expect(parseFast(text, brackets).length, Length.ofString(text));
        }
        expect(parseFast('', brackets).length, Length.zero);
      });

      // Upstream reads about half of the lines where there are no brackets.
      test('$name: a letter reads only the lines around it', () {
        const lineCount = 2000;
        final lines = List.filled(lineCount, 'thirty characters in each line');
        var tree = parseFast(lines.join('\n'), brackets);
        final counts = <int>[];
        for (var i = 0; i < 6; i++) {
          lines[1000] = 'x${lines[1000]}';
          final source = document(lines);
          tree = parseDocument(TextBufferTokenizer(source, brackets), const [
            TextEditInfo(Length(1000, 0), Length(1000, 0), Length(0, 1)),
          ], oldNode: tree);
          counts.add(source.readCount);
          expect(tree.length, Length(lineCount - 1, lines.last.length));
        }
        // The first one splits the only text of the tree into short ones.
        expect(counts.first, lineCount);
        expect(counts.skip(1), everyElement(lessThan(60)));
      });
    }

    test('gives the same tree in both', () {
      Object describe(AstNode node) => [
        node.runtimeType,
        node.length,
        for (final child in node.children) describe(child),
      ];
      final text = List.filled(100, 'a line').join('\n');
      final [first, second] = [
        for (final brackets in languages.values)
          describe(parseFast(text, brackets)),
      ];
      expect(first, second);
    });
  });

  test('a tree cannot be immutable and reuse nodes', () {
    expect(
      () => parseDocument(
        tokenize(''),
        const [],
        oldNode: ListAstNode.empty(),
        createImmutableLists: true,
      ),
      throwsUnsupportedError,
    );
  });
}

/// Counts how many lines are read.
class _CountingDocument(super.tokens) extends TokenizedDocument {
  int readCount = 0;

  @override
  LineTokens getLineTokens(int lineNumber) {
    readCount++;
    return super.getLineTokens(lineNumber);
  }
}
