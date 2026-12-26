import 'dart:math';
import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_tokens_editing.dart';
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

  test('a line does not give the tokens of its neighbors', () {
    set(0, 3, [1, 7, 3, 8]);
    set(1, 4, [4, 9]);
    set(2, 3, [1, 7, 3, 8]);
    for (final line in [0, 2]) {
      final tokens = store.getTokens('plaintext', line, 'abc');
      expect(tokens.count, 2);
      expect(tokens.getEndOffset(1), 3);
      expect(() => tokens.getEndOffset(2), throwsRangeError);
      expect(() => tokens.getEndOffset(-1), throwsRangeError);
      expect(() => tokens.getStartOffset(3), throwsRangeError);
      expect(tokens.getMetadata(0), 7);
      expect(tokens.getMetadata(2), 0);
      expect(() => tokens.getMetadata(-1), throwsRangeError);
      expect(tokens.findTokenIndexAtOffset(9), 1);
    }

    final first = store.getTokens('plaintext', 0, 'abc');
    final third = store.getTokens('plaintext', 2, 'abc');
    bool equal(int from, int count) => first.slicedEquals(
      third,
      sliceFromTokenIndex: from,
      sliceTokenCount: count,
    );
    expect(equal(0, 2), isTrue);
    expect(equal(2, 0), isTrue);
    expect(() => equal(1, 2), throwsRangeError);
    // Only the last token is another one.
    set(1, 3, [1, 7, 3, 9]);
    final second = store.getTokens('plaintext', 1, 'abc');
    expect(first.equals(second), isFalse);
    expect(
      first.slicedEquals(second, sliceFromTokenIndex: 0, sliceTokenCount: 1),
      isTrue,
    );
    expect(() => equal(-1, 1), throwsRangeError);
  });

  test('tokens that were given out never change', () {
    void edit(Range range, int length) =>
        store.acceptEdit(range, eolCount: 0, firstLineLength: length);

    set(0, 5, [2, 7, 5, 8]);
    final tokens = store.getTokens('plaintext', 0, 'abcde');
    edit(const Range(1, 2, 1, 2), 1);
    expect(get(0, 'axbcde'), [3, 7, 6, 8]);
    expect(render(tokens), [2, 7, 5, 8]);
    edit(const Range(1, 1, 1, 5), 0);
    expect(get(0, 'de'), [2, 8]);
    expect(render(tokens), [2, 7, 5, 8]);
    set(0, 5, [1, 9, 5, 8]);
    expect(render(tokens), [2, 7, 5, 8]);
  });

  test('a default token keeps its language', () {
    // One default token is stored without its language, that of the first call.
    expect(store.setTokens('plaintext', 0, 3, null), isTrue);
    expect(store.setTokens('a', 1, 3, null), isTrue);
    expect(get(0, 'abc'), [3, defaults | 1]);
    expect(get(1, 'abc'), [3, defaults | 2]);
    expect(store.setTokens('plaintext', 0, 3, null), isFalse);
    expect(store.setTokens('a', 1, 3, null), isFalse);

    // After a flush it can be another one.
    store.flush();
    expect(store.setTokens('a', 0, 3, null), isTrue);
    expect(store.setTokens('plaintext', 1, 3, null), isTrue);
    expect(get(0, 'abc'), [3, defaults | 2]);
    expect(get(1, 'abc'), [3, defaults | 1]);
  });

  test('takes the lines that are left out of blocks with much waste', () {
    int length() => store.debugBlocks.debugLengths.reduce((a, b) => a + b);
    final tokens = [
      for (var i = 1; i <= 10; i++) ...[i, 6 + i],
    ];
    // The second time shows that it begins again after it has ended.
    for (final _ in [1, 2]) {
      for (var line = 0; line < 8000; line++) {
        set(line, 10, tokens);
      }
      final full = length();
      // 21 numbers for each line, and a block that is not full.
      expect(full, greaterThan(8000 * 21));
      for (var line = 0; line < 8000; line++) {
        if (line % 40 > 0) set(line, 10, null);
      }
      // Each change looks at 16 lines, so that 1000 look at all of them twice.
      for (var i = 0; i < 1000 && store.debugBlocks.isWasteful; i++) {
        set(1, 10, i.isEven ? [10, 7] : null);
      }
      expect(store.debugBlocks.isWasteful, isFalse);
      // Every block had some of the 200 lines that are left. They need 4200
      // numbers. Half as many and 1024 may be waste, and the current block has
      // up to 16384.
      expect(length(), lessThan(4203 + 2102 + 1024 + 16384));
      for (var line = 0; line < 8000; line += 40) {
        expect(get(line, 'x' * 10), tokens);
      }
    }

    store.flush();
    expect(length(), 0);
  });

  test('looks at 16 lines with each change', () {
    final tokens = [
      for (var i = 1; i <= 10; i++) ...[i, 6 + i],
    ];
    // Each of the first 40 lines is in a block with many of the others, and
    // none in the current one.
    var next = 40;
    void setOthers(int count) {
      for (final end = next + count; next < end; next++) {
        set(next, 10, tokens);
      }
    }

    for (var line = 0; line < 40; line++) {
      set(line, 10, tokens);
      setOthers(50);
    }
    setOthers(1000);

    var places = [for (var i = 0; i < 40; i++) store.debugPlaceOf(i)];
    List<int> moved() {
      final before = places;
      places = [for (var i = 0; i < 40; i++) store.debugPlaceOf(i)];
      return [
        for (var i = 0; i < 40; i++)
          if (places[i] != before[i]) i,
      ];
    }

    // One edit deletes all the others.
    store.acceptEdit(Range(41, 1, next, 11), eolCount: 0, firstLineLength: 0);
    expect(moved(), [for (var i = 0; i < 16; i++) i]);
    set(40, 10, [10, 7]);
    expect(moved(), [for (var i = 16; i < 32; i++) i]);
    set(40, 10, [10, 8]);
    expect(moved(), [for (var i = 32; i < 40; i++) i]);
    set(40, 10, [10, 9]);
    expect(moved(), isEmpty);
    expect(store.debugBlocks.isWasteful, isFalse);
    for (var line = 0; line < 40; line++) {
      expect(get(line, 'x' * 10), tokens);
    }
  });

  test('is a list for each line for whoever uses it', () {
    // As upstream: the tokens of each line in a list of its own.
    final random = Random(1);
    for (var round = 0; round < 60; round++) {
      final store = ContiguousTokensStore(TestLanguageIdCodec());
      final lengths = [for (var i = 0; i < 40; i++) random.nextInt(300)];
      final lines = List<Uint32List?>.filled(40, null, growable: true);
      final held = <(LineTokens, List<int>)>[];

      Uint32List tokensFor(int length) {
        final count = 1 + random.nextInt(random.nextInt(9) == 0 ? 90 : 12);
        final metadata = random.nextInt(4) == 0 ? defaults | 1 : 7;
        return Uint32List.fromList([
          for (var i = 1; i <= count; i++) ...[
            length * i ~/ count,
            metadata + i - 1,
          ],
        ]);
      }

      var hot = 0;
      for (var step = 0; step < 1200; step++) {
        // Mostly the same line again, so that blocks with others stay.
        if (random.nextInt(12) == 0) hot = random.nextInt(lengths.length);
        final length = lengths[hot];
        if (random.nextInt(4) > 0) {
          final tokens = tokensFor(length);
          final isEmpty =
              length == 0 && TokenMetadata(tokens[1]).languageId == 1;
          final expected = isEmpty ? kEmptyLineTokens : tokens;
          final before = lines[hot];
          expect(
            store.setTokens('plaintext', hot, length, .fromList(tokens)),
            before == null || '$before' != '$expected',
          );
          lines[hot] = expected;
        } else {
          final end = min(hot + random.nextInt(3), lengths.length - 1);
          final from = random.nextInt(length + 1);
          final to = end == hot
              ? from + random.nextInt(length + 1 - from)
              : random.nextInt(lengths[end] + 1);
          final eolCount = lengths.length > 40 ? 0 : random.nextInt(3);
          final inserted = random.nextInt(4);
          store.acceptEdit(
            Range(hot + 1, from + 1, end + 1, to + 1),
            eolCount: eolCount,
            firstLineLength: inserted,
          );
          var first = end == hot
              ? deleteLineTokens(lines[hot], from, to)
              : joinLineTokens(
                  deleteLineTokensEnding(lines[hot], from),
                  deleteLineTokensBeginning(lines[end], to),
                );
          final rest = lengths[end] - to;
          if (eolCount > 0) first = deleteLineTokensEnding(first, from);
          if (inserted > 0 || eolCount > 0) {
            first = insertIntoLineTokens(first, from, inserted);
          }
          lines.replaceRange(hot, end + 1, [
            first,
            for (var i = 0; i < eolCount; i++) null,
          ]);
          lengths.replaceRange(hot, end + 1, [
            from + inserted + (eolCount == 0 ? rest : 0),
            for (var i = 0; i < eolCount; i++) i == eolCount - 1 ? rest : 0,
          ]);
        }
        hot = min(hot, lengths.length - 1);

        if (step % 40 == 0) {
          for (final (i, tokens) in lines.indexed) {
            // Only a line whose tokens fit its text can be read quietly.
            final end = tokens == null || tokens.isEmpty
                ? lengths[i]
                : tokens[tokens.length - 2];
            final actual = store.getTokens('plaintext', i, 'x' * end);
            final expected = tokens == null || tokens.isEmpty
                ? [end, defaults | 1]
                : tokens.toList();
            expect(render(actual), expected);
            if (i == hot) held.add((actual, expected));
          }
          for (final (tokens, expected) in held) {
            expect(render(tokens), expected);
          }
          // It lets go of what no line needs.
          final used = lines.fold(0, (sum, line) => sum + (line?.length ?? 0));
          expect(
            store.debugBlocks.debugLengths.reduce((a, b) => a + b),
            lessThan(3 * used + 5000),
          );
        }
      }
    }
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
