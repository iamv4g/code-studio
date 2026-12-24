// Upstream: src/vs/editor/test/browser/commands/trimTrailingWhitespaceCommand.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/commands/trim_trailing_whitespace_command.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:test/test.dart';

import '../../common/core/test_language_id_codec.dart';
import '../../common/test_text_model.dart';
import '../../common/test_tokenization_support.dart';
import '../test_command.dart';

void _assertTrimTrailingWhitespaceCommand(
  List<String> text,
  List<Range> expected,
) {
  final model = createTextModel(text.join('\n'));
  expect(
    getEditOperations(
      model,
      TrimTrailingWhitespaceCommand(
        const Selection(1, 1, 1, 1),
        const [],
        trimInRegexesAndStrings: true,
      ),
    ),
    [
      for (final range in expected)
        (range: range, text: null, forceMoveMarkers: false),
    ],
  );
  model.dispose();
}

void _assertTrimTrailingWhitespace(
  List<String> text,
  List<Position> cursors,
  List<Range> expected,
) {
  final model = createTextModel(text.join('\n'));
  expect(
    trimTrailingWhitespace(model, cursors, trimInRegexesAndStrings: true),
    expected,
  );
  model.dispose();
}

void main() {
  test('remove trailing whitespace', () {
    const lines = [
      'some text\t',
      'some more text',
      '\t  ',
      'even more text  ',
      'and some mixed\t   \t',
    ];
    const whitespace = [
      Range(1, 10, 1, 11),
      Range(3, 1, 3, 4),
      Range(4, 15, 4, 17),
      Range(5, 15, 5, 20),
    ];
    _assertTrimTrailingWhitespaceCommand([''], []);
    _assertTrimTrailingWhitespaceCommand(['text'], []);
    _assertTrimTrailingWhitespaceCommand(
      ['text   '],
      [const Range(1, 5, 1, 8)],
    );
    _assertTrimTrailingWhitespaceCommand(
      ['text\t   '],
      [const Range(1, 5, 1, 9)],
    );
    _assertTrimTrailingWhitespaceCommand(['\t   '], [const Range(1, 1, 1, 5)]);
    _assertTrimTrailingWhitespaceCommand(['text\t'], [const Range(1, 5, 1, 6)]);
    _assertTrimTrailingWhitespaceCommand(lines, whitespace);

    _assertTrimTrailingWhitespace(
      ['text   '],
      const [Position(1, 1), Position(1, 2), Position(1, 3)],
      const [Range(1, 5, 1, 8)],
    );
    _assertTrimTrailingWhitespace(
      ['text   '],
      const [Position(1, 1), Position(1, 5)],
      const [Range(1, 5, 1, 8)],
    );
    _assertTrimTrailingWhitespace(
      ['text   '],
      const [Position(1, 1), Position(1, 5), Position(1, 6)],
      const [Range(1, 6, 1, 8)],
    );
    _assertTrimTrailingWhitespace(lines, [], whitespace);
    _assertTrimTrailingWhitespace(
      lines,
      const [
        Position(1, 11),
        Position(3, 2),
        Position(5, 1),
        Position(4, 1),
        Position(5, 10),
      ],
      const [Range(3, 2, 3, 4), Range(4, 15, 4, 17), Range(5, 15, 5, 20)],
    );
  });

  test('skips strings and regex if configured', () {
    const languageId = 'testLanguageId';
    final codec = TestLanguageIdCodec();
    int metadata(StandardTokenType type) =>
        codec.encodeLanguageId(languageId).value |
        type.index << kTokenTypeOffset |
        kBalancedBracketsMask;
    final registration = tokenizationRegistry.register(
      languageId,
      TestTokenizationSupport(
        (line, state) => (
          tokens: switch (line) {
            'const a = `  ' => [0, metadata(.other), 10, metadata(.string)],
            '  a string  ' => [0, metadata(.string)],
            '`;  ' => [0, metadata(.string), 1, metadata(.other)],
            _ => throw StateError('Unexpected'),
          },
          endState: state,
        ),
      ),
    );
    addTearDown(registration.dispose);
    final model = createTextModel(
      'const a = `  \n  a string  \n`;  ',
      languageId: languageId,
      languageIdCodec: codec,
    );
    addTearDown(model.dispose);
    List<TestEdit> getEdits() => getEditOperations(
      model,
      TrimTrailingWhitespaceCommand(
        const Selection(1, 1, 1, 1),
        const [],
        trimInRegexesAndStrings: false,
      ),
    );

    model.tokenization
      ..forceTokenization(1)
      ..forceTokenization(2)
      ..forceTokenization(3);
    expect(getEdits(), [
      (range: const Range(3, 3, 3, 5), text: null, forceMoveMarkers: false),
    ]);
  });

  group('own tests', () {
    test('the command keeps the white space before a cursor', () {
      final model = createTextModel('a   ');
      addTearDown(model.dispose);
      expect(
        getEditOperations(
          model,
          TrimTrailingWhitespaceCommand(const Selection(1, 1, 1, 1), const [
            Position(1, 3),
          ], trimInRegexesAndStrings: true),
        ),
        [(range: const Range(1, 3, 1, 5), text: null, forceMoveMarkers: false)],
      );
    });

    test('asks for the token at the second blank, as upstream', () {
      const languageId = 'testLanguageId';
      final codec = TestLanguageIdCodec();
      int metadata(StandardTokenType type) =>
          codec.encodeLanguageId(languageId).value |
          type.index << kTokenTypeOffset;
      for (final (first, second, third, expected) in [
        (
          StandardTokenType.string,
          StandardTokenType.other,
          StandardTokenType.other,
          [const Range(1, 2, 1, 5)],
        ),
        (
          StandardTokenType.other,
          StandardTokenType.string,
          StandardTokenType.other,
          <Range>[],
        ),
        (
          StandardTokenType.other,
          StandardTokenType.regEx,
          StandardTokenType.regEx,
          <Range>[],
        ),
        (
          StandardTokenType.other,
          StandardTokenType.comment,
          StandardTokenType.string,
          [const Range(1, 2, 1, 5)],
        ),
      ]) {
        final registration = tokenizationRegistry.register(
          languageId,
          TestTokenizationSupport(
            (_, state) => (
              tokens: [
                ...[0, metadata(first), 2, metadata(second)],
                ...[3, metadata(third)],
              ],
              endState: state,
            ),
          ),
        );
        final model = createTextModel(
          'a   ',
          languageId: languageId,
          languageIdCodec: codec,
        );
        model.tokenization.forceTokenization(1);
        expect(
          trimTrailingWhitespace(
            model,
            const [],
            trimInRegexesAndStrings: false,
          ),
          expected,
        );
        model.dispose();
        registration.dispose();
      }
    });
  });
}
