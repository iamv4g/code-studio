import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_tokens_store.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:test/test.dart';

import '../core/test_language_id_codec.dart';

// contiguous_multiline_tokens_test.dart has the edits.
void main() {
  /// Of a line without known tokens: the default colors and brackets.
  const defaults = 0x02008400;

  List<int> render(LineTokens tokens) => [
    for (var i = 0; i < tokens.count; i++) ...[
      tokens.getEndOffset(i),
      tokens.getMetadata(i),
    ],
  ];

  late ContiguousTokensStore store;
  setUp(() => store = ContiguousTokensStore(TestLanguageIdCodec()));

  bool set(int lineIndex, int length, List<int>? tokens) => store.setTokens(
    'plaintext',
    lineIndex,
    length,
    tokens == null ? null : .fromList(tokens),
  );
  List<int> get(int lineIndex, String text) =>
      render(store.getTokens('plaintext', lineIndex, text));

  test('gives unknown lines the default tokens', () {
    expect(store.hasTokens, isFalse);
    expect(get(0, 'abc'), [3, defaults | 1]);
    set(1, 3, [3, 7]);
    expect(store.hasTokens, isTrue);
    expect(get(0, 'abc'), [3, defaults | 1]);
    expect(get(1, 'abc'), [3, 7]);
    expect(get(2, 'abc'), [3, defaults | 1]);

    store.flush();
    expect(store.hasTokens, isFalse);
    expect(get(1, 'abc'), [3, defaults | 1]);
  });

  test('gives unknown lines of any length and language their tokens', () {
    // The second time they may come from the first.
    for (final _ in [1, 2]) {
      for (final (languageId, id) in [('plaintext', 1), ('a', 2)]) {
        for (final length in [0, 1, 255, 256, 257]) {
          expect(render(store.getTokens(languageId, 0, 'x' * length)), [
            length,
            defaults | id,
          ]);
        }
      }
    }
  });

  test('an edit of a line does not change the tokens of unknown lines', () {
    set(0, 3, null);
    expect(get(1, 'abc'), [3, defaults | 1]);
    store.acceptEdit(const Range(1, 1, 1, 1), eolCount: 0, firstLineLength: 2);
    expect(get(0, 'xxabc'), [5, defaults | 1]);
    expect(get(1, 'abc'), [3, defaults | 1]);
  });

  test('setTokens makes the last token end with the text', () {
    final tokens = Uint32List.fromList([2, 5, 9, 7]);
    store.setTokens('plaintext', 0, 3, tokens);
    expect(tokens, [2, 5, 3, 7]);
    expect(get(0, 'abc'), [2, 5, 3, 7]);

    set(0, 3, null);
    expect(get(0, 'abc'), [3, defaults | 1]);
    set(0, 3, []);
    expect(get(0, 'abc'), [3, defaults | 1]);
  });

  test('an empty line keeps only the token of another language', () {
    set(0, 0, [0, 1 | 5 << kForegroundOffset]);
    expect(get(0, ''), [0, defaults | 1]);
    set(0, 0, [0, 2 | 5 << kForegroundOffset]);
    expect(get(0, ''), [0, 2 | 5 << kForegroundOffset]);
  });

  test('setTokens says whether the line changed', () {
    expect(set(0, 3, [3, 7]), isTrue);
    expect(set(0, 3, [3, 7]), isFalse);
    expect(set(0, 3, [3, 8]), isTrue);
    expect(set(0, 3, [1, 8, 3, 8]), isTrue);
    expect(set(0, 0, []), isTrue);
    expect(set(0, 0, null), isFalse);
    // The first tokens of a line are always a change.
    expect(set(1, 0, []), isTrue);
  });

  test('acceptEdit at the end of the known lines', () {
    void edit(Range range, int eolCount, int length) =>
        store.acceptEdit(range, eolCount: eolCount, firstLineLength: length);

    set(0, 3, [3, 7]);
    set(1, 3, [3, 8]);
    edit(const Range(3, 1, 4, 1), 1, 1);
    expect(get(0, 'abc'), [3, 7]);
    expect(get(1, 'abc'), [3, 8]);

    // The last line of the range has no known tokens.
    edit(const Range(2, 2, 5, 3), 0, 0);
    expect(get(0, 'abc'), [3, 7]);
    expect(get(1, 'a'), [1, defaults | 1]);

    edit(const Range(1, 2, 1, 2), 2, 1);
    expect(get(0, 'ab'), [2, 7]);
    expect(get(1, 'xy'), [2, defaults | 1]);
  });

  // The comparison with upstream leaves this case out: port/notes/tokens.md.
  test('a line whose tokens ended before its text gets the default', () {
    void edit(Range range, int length) =>
        store.acceptEdit(range, eolCount: 0, firstLineLength: length);

    set(0, 1, [1, 7]);
    set(1, 0, null);
    // Type `xyz` in the empty line, and join it with the one before.
    edit(const Range(2, 1, 2, 1), 3);
    edit(const Range(1, 2, 2, 1), 0);

    // Upstream has no token at all here.
    edit(const Range(1, 1, 1, 5), 3);
    expect(get(0, 'new'), [3, defaults | 1]);

    // And here one of length 0 with the metadata 0.
    edit(const Range(1, 2, 1, 3), 0);
    expect(get(0, 'nw'), [2, defaults | 1]);
  });

  test('setMultilineTokens returns the lines that changed', () {
    ContiguousMultilineTokens block(int start, List<int> metadata) =>
        ContiguousMultilineTokens(start, [
          for (final value in metadata) .fromList([3, value]),
        ]);
    final model = _Model();

    expect(store.setMultilineTokens([], model), isEmpty);
    expect(
      store.setMultilineTokens([
        block(1, [1, 2, 3]),
        block(5, [4]),
      ], model),
      [
        (fromLineNumber: 1, toLineNumber: 3),
        (fromLineNumber: 5, toLineNumber: 5),
      ],
    );
    expect(get(1, 'abc'), [3, 2]);
    expect(get(3, 'abc'), [3, defaults | 1]);
    // After the first change all lines count.
    expect(
      store.setMultilineTokens([
        block(1, [1, 9, 3]),
        block(5, [4]),
      ], model),
      [(fromLineNumber: 2, toLineNumber: 3)],
    );
    expect(get(1, 'abc'), [3, 9]);
  });
}

/// A model of `plaintext` with 3 characters in each line.
class _Model implements ITextModel {
  @override
  String get languageId => 'plaintext';

  @override
  int getLineLength(int lineNumber) => 3;

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
