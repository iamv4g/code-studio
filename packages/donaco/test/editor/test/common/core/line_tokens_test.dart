// Upstream: src/vs/editor/test/common/core/lineTokens.test.ts
import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/tokenization_text_model_part.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import 'test_language_id_codec.dart';

void main() {
  const metadata = TokenMetadata(0);

  group('LineTokens', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    LineTokens createLineTokens(
      String text,
      List<({int startIndex, int foreground})> tokens,
    ) {
      final binTokens = Uint32List(tokens.length << 1);

      for (var i = 0; i < tokens.length; i++) {
        binTokens[i << 1] = i + 1 < tokens.length
            ? tokens[i + 1].startIndex
            : text.length;
        binTokens[(i << 1) + 1] = tokens[i].foreground << kForegroundOffset;
      }

      return LineTokens(binTokens, text, TestLanguageIdCodec());
    }

    LineTokens createTestLineTokens() =>
        createLineTokens('Hello world, this is a lovely day', [
          (startIndex: 0, foreground: 1), // Hello_
          (startIndex: 6, foreground: 2), // world,_
          (startIndex: 13, foreground: 3), // this_
          (startIndex: 18, foreground: 4), // is_
          (startIndex: 21, foreground: 5), // a_
          (startIndex: 23, foreground: 6), // lovely_
          (startIndex: 30, foreground: 7), // day
        ]);

    String renderLineTokens(LineTokens tokens) {
      final result = StringBuffer();
      final str = tokens.lineContent;
      var lastOffset = 0;
      for (var i = 0; i < tokens.count; i++) {
        result
          ..write(str.substring(lastOffset, tokens.getEndOffset(i)))
          ..write('(${tokens.getMetadata(i)})');
        lastOffset = tokens.getEndOffset(i);
      }
      return result.toString();
    }

    test('withInserted 1', () {
      final lineTokens = createTestLineTokens();
      expect(
        renderLineTokens(lineTokens),
        'Hello (32768)world, (65536)this (98304)is (131072)a (163840)lovely (196608)day(229376)',
      );

      final lineTokens2 = lineTokens.withInserted([
        (offset: 0, text: '1', tokenMetadata: metadata),
        (offset: 6, text: '2', tokenMetadata: metadata),
        (offset: 9, text: '3', tokenMetadata: metadata),
      ]);

      expect(
        renderLineTokens(lineTokens2),
        '1(0)Hello (32768)2(0)wor(65536)3(0)ld, (65536)this (98304)is (131072)a (163840)lovely (196608)day(229376)',
      );
    });

    test('withInserted (tokens at the same position)', () {
      final lineTokens = createTestLineTokens();
      expect(
        renderLineTokens(lineTokens),
        'Hello (32768)world, (65536)this (98304)is (131072)a (163840)lovely (196608)day(229376)',
      );

      final lineTokens2 = lineTokens.withInserted([
        (offset: 0, text: '1', tokenMetadata: metadata),
        (offset: 0, text: '2', tokenMetadata: metadata),
        (offset: 0, text: '3', tokenMetadata: metadata),
      ]);

      expect(
        renderLineTokens(lineTokens2),
        '1(0)2(0)3(0)Hello (32768)world, (65536)this (98304)is (131072)a (163840)lovely (196608)day(229376)',
      );
    });

    test('withInserted (tokens at the end)', () {
      final lineTokens = createTestLineTokens();
      expect(
        renderLineTokens(lineTokens),
        'Hello (32768)world, (65536)this (98304)is (131072)a (163840)lovely (196608)day(229376)',
      );

      final lineTokens2 = lineTokens.withInserted([
        (
          offset: 'Hello world, this is a lovely day'.length - 1,
          text: '1',
          tokenMetadata: metadata,
        ),
        (
          offset: 'Hello world, this is a lovely day'.length,
          text: '2',
          tokenMetadata: metadata,
        ),
      ]);

      expect(
        renderLineTokens(lineTokens2),
        'Hello (32768)world, (65536)this (98304)is (131072)a (163840)lovely (196608)da(229376)1(0)y(229376)2(0)',
      );
    });

    test('basics', () {
      final lineTokens = createTestLineTokens();

      expect(lineTokens.lineContent, 'Hello world, this is a lovely day');
      expect(lineTokens.lineContent.length, 33);
      expect(lineTokens.count, 7);

      expect(lineTokens.getStartOffset(0), 0);
      expect(lineTokens.getEndOffset(0), 6);
      expect(lineTokens.getStartOffset(1), 6);
      expect(lineTokens.getEndOffset(1), 13);
      expect(lineTokens.getStartOffset(2), 13);
      expect(lineTokens.getEndOffset(2), 18);
      expect(lineTokens.getStartOffset(3), 18);
      expect(lineTokens.getEndOffset(3), 21);
      expect(lineTokens.getStartOffset(4), 21);
      expect(lineTokens.getEndOffset(4), 23);
      expect(lineTokens.getStartOffset(5), 23);
      expect(lineTokens.getEndOffset(5), 30);
      expect(lineTokens.getStartOffset(6), 30);
      expect(lineTokens.getEndOffset(6), 33);
    });

    test('findToken', () {
      final lineTokens = createTestLineTokens();

      expect(lineTokens.findTokenIndexAtOffset(0), 0);
      expect(lineTokens.findTokenIndexAtOffset(1), 0);
      expect(lineTokens.findTokenIndexAtOffset(2), 0);
      expect(lineTokens.findTokenIndexAtOffset(3), 0);
      expect(lineTokens.findTokenIndexAtOffset(4), 0);
      expect(lineTokens.findTokenIndexAtOffset(5), 0);
      expect(lineTokens.findTokenIndexAtOffset(6), 1);
      expect(lineTokens.findTokenIndexAtOffset(7), 1);
      expect(lineTokens.findTokenIndexAtOffset(8), 1);
      expect(lineTokens.findTokenIndexAtOffset(9), 1);
      expect(lineTokens.findTokenIndexAtOffset(10), 1);
      expect(lineTokens.findTokenIndexAtOffset(11), 1);
      expect(lineTokens.findTokenIndexAtOffset(12), 1);
      expect(lineTokens.findTokenIndexAtOffset(13), 2);
      expect(lineTokens.findTokenIndexAtOffset(14), 2);
      expect(lineTokens.findTokenIndexAtOffset(15), 2);
      expect(lineTokens.findTokenIndexAtOffset(16), 2);
      expect(lineTokens.findTokenIndexAtOffset(17), 2);
      expect(lineTokens.findTokenIndexAtOffset(18), 3);
      expect(lineTokens.findTokenIndexAtOffset(19), 3);
      expect(lineTokens.findTokenIndexAtOffset(20), 3);
      expect(lineTokens.findTokenIndexAtOffset(21), 4);
      expect(lineTokens.findTokenIndexAtOffset(22), 4);
      expect(lineTokens.findTokenIndexAtOffset(23), 5);
      expect(lineTokens.findTokenIndexAtOffset(24), 5);
      expect(lineTokens.findTokenIndexAtOffset(25), 5);
      expect(lineTokens.findTokenIndexAtOffset(26), 5);
      expect(lineTokens.findTokenIndexAtOffset(27), 5);
      expect(lineTokens.findTokenIndexAtOffset(28), 5);
      expect(lineTokens.findTokenIndexAtOffset(29), 5);
      expect(lineTokens.findTokenIndexAtOffset(30), 6);
      expect(lineTokens.findTokenIndexAtOffset(31), 6);
      expect(lineTokens.findTokenIndexAtOffset(32), 6);
      expect(lineTokens.findTokenIndexAtOffset(33), 6);
      expect(lineTokens.findTokenIndexAtOffset(34), 6);
    });

    /// With the end offset and the color of each token.
    void assertViewLineTokens(
      IViewLineTokens actual,
      List<(int, int)> expected,
    ) => expect([
      for (var i = 0; i < actual.count; i++)
        (actual.getEndOffset(i), actual.getForeground(i).value),
    ], expected);

    test('inflate', () {
      final lineTokens = createTestLineTokens();
      assertViewLineTokens(lineTokens.inflate(), [
        (6, 1),
        (13, 2),
        (18, 3),
        (21, 4),
        (23, 5),
        (30, 6),
        (33, 7),
      ]);
    });

    test('sliceAndInflate', () {
      final lineTokens = createTestLineTokens();
      assertViewLineTokens(lineTokens.sliceAndInflate(0, 33, 0), [
        (6, 1),
        (13, 2),
        (18, 3),
        (21, 4),
        (23, 5),
        (30, 6),
        (33, 7),
      ]);

      assertViewLineTokens(lineTokens.sliceAndInflate(0, 32, 0), [
        (6, 1),
        (13, 2),
        (18, 3),
        (21, 4),
        (23, 5),
        (30, 6),
        (32, 7),
      ]);

      assertViewLineTokens(lineTokens.sliceAndInflate(0, 30, 0), [
        (6, 1),
        (13, 2),
        (18, 3),
        (21, 4),
        (23, 5),
        (30, 6),
      ]);

      assertViewLineTokens(lineTokens.sliceAndInflate(0, 30, 1), [
        (7, 1),
        (14, 2),
        (19, 3),
        (22, 4),
        (24, 5),
        (31, 6),
      ]);

      assertViewLineTokens(lineTokens.sliceAndInflate(6, 18, 0), [
        (7, 2),
        (12, 3),
      ]);

      assertViewLineTokens(lineTokens.sliceAndInflate(7, 18, 0), [
        (6, 2),
        (11, 3),
      ]);

      assertViewLineTokens(lineTokens.sliceAndInflate(6, 17, 0), [
        (7, 2),
        (11, 3),
      ]);

      assertViewLineTokens(lineTokens.sliceAndInflate(6, 19, 0), [
        (7, 2),
        (12, 3),
        (13, 4),
      ]);
    });
  });

  /// `ab` in color 1, `cde` bold in color 2 as a string of plain text, `f` in
  /// color 3.
  LineTokens create({String text = 'abcdef', int last = 3}) => LineTokens(
    .fromList([
      2, 1 << kForegroundOffset, //
      5,
      1 |
          StandardTokenType.string.index << kTokenTypeOffset |
          kBoldMask |
          2 << kForegroundOffset,
      6, last << kForegroundOffset,
    ]),
    text,
    TestLanguageIdCodec(),
  );

  /// Everything a view can ask for.
  Object describe(IViewLineTokens tokens) {
    final indexes = <int>[];
    tokens.forEach(indexes.add);
    return [
      tokens.lineContent,
      for (final i in indexes)
        [
          tokens.getEndOffset(i),
          tokens.getTokenText(i),
          tokens.getMetadata(i).value,
          tokens.getLanguageId(i),
          tokens.getStandardTokenType(i),
          tokens.getForeground(i).value,
          tokens.getClassName(i),
          tokens.getInlineStyle(i, ['', 'red', 'green', 'blue']),
          tokens.getPresentation(i).bold,
        ],
    ];
  }

  group('LineTokens, more', () {
    const first = 1 << kForegroundOffset;
    const second =
        1 | 2 << kTokenTypeOffset | kBoldMask | 2 << kForegroundOffset;
    const third = 3 << kForegroundOffset;
    const other = StandardTokenType.other;
    const green = 'color: green;font-weight: bold;';

    test('gives the attributes of each token', () {
      expect(describe(create()), [
        'abcdef',
        [
          2, 'ab', first, 'null', other, 1, 'mtk1', 'color: red;', false, //
        ],
        [
          5, 'cde', second, 'plaintext', StandardTokenType.string, 2, //
          'mtk2 mtkb', green, true,
        ],
        [
          6, 'f', third, 'null', other, 3, 'mtk3', 'color: blue;', false, //
        ],
      ]);
      expect(create().textLength, 6);
      expect(create().toString(), '[ab]{mtk1}[cde]{mtk2 mtkb}[f]{mtk3}');
    });

    test('a slice gives those of its part', () {
      final tokens = create();
      final slice = tokens.sliceAndInflate(3, 6, 10);
      expect(describe(slice), [
        'def',
        [
          12, 'de', second, 'plaintext', StandardTokenType.string, 2, //
          'mtk2 mtkb', green, true,
        ],
        [
          13, 'f', third, 'null', other, 3, 'mtk3', 'color: blue;', false, //
        ],
      ]);
      expect(slice.languageIdCodec, same(tokens.languageIdCodec));
      expect(
        [for (var i = 9; i < 14; i++) slice.findTokenIndexAtOffset(i)],
        [0, 0, 0, 1, 1],
      );

      expect(
        describe(tokens.sliceZeroCopy(OffsetRange(1, 4))),
        describe(tokens.sliceAndInflate(1, 4, 0)),
      );
      final inside = tokens.sliceAndInflate(3, 4, 0);
      expect(inside.count, 1);
      expect(inside.getTokenText(0), 'd');
      expect(tokens.sliceAndInflate(2, 2, 0).count, 0);
      expect(tokens.sliceAndInflate(3, 3, 0).getTokenText(0), '');
    });

    test('equals', () {
      final tokens = create();
      expect(tokens.equals(create()), isTrue);
      expect(tokens.equals(create(text: 'abcdeg')), isFalse);
      expect(tokens.equals(create(last: 4)), isFalse);
      expect(
        tokens.equals(LineTokens.empty('abcdef', TestLanguageIdCodec())),
        isFalse,
      );
      expect(tokens.equals(tokens.sliceAndInflate(0, 6, 0)), isFalse);

      final slice = tokens.sliceAndInflate(1, 4, 5);
      expect(slice.equals(tokens), isFalse);
      expect(slice.equals(tokens.sliceAndInflate(1, 4, 5)), isTrue);
      expect(slice.equals(tokens.sliceAndInflate(0, 4, 5)), isFalse);
      expect(slice.equals(tokens.sliceAndInflate(1, 5, 5)), isFalse);
      expect(slice.equals(tokens.sliceAndInflate(1, 4, 6)), isFalse);
      // Only the tokens in the slice count, but the whole text does.
      expect(slice.equals(create(last: 4).sliceAndInflate(1, 4, 5)), isTrue);
      expect(
        slice.equals(create(text: 'abcdeg').sliceAndInflate(1, 4, 5)),
        isFalse,
      );
      // One token more after the same ones
      LineTokens line(List<int> tokens) =>
          LineTokens(.fromList(tokens), 'ab', TestLanguageIdCodec());
      expect(line([2, 1]).equals(line([2, 1, 2, 1])), isFalse);
      expect(line([2, 1, 2, 1]).equals(line([2, 1])), isFalse);

      final end = tokens.sliceAndInflate(4, 6, 0);
      expect(end.equals(create(last: 4).sliceAndInflate(4, 6, 0)), isFalse);
    });

    test('empty has one token with the default metadata', () {
      final tokens = LineTokens.empty('abc', TestLanguageIdCodec());
      expect(tokens.count, 1);
      expect(tokens.getEndOffset(0), 3);
      expect(tokens.getMetadata(0).foreground, ColorId.defaultForeground);
      expect(tokens.getMetadata(0).background, ColorId.defaultBackground);
      expect(tokens.getMetadata(0).fontStyle, FontStyle.none);
      expect(tokens.getMetadata(0), 0x02008000);
    });

    test('has no tokens of the lines beside it in the list', () {
      final list = Uint32List.fromList([1, 7, 2, 8, 3, 9, 4, 10]);
      final tokens = LineTokens.inBlock(
        list,
        2,
        2,
        'abc',
        TestLanguageIdCodec(),
      );
      expect([tokens.getEndOffset(0), tokens.getEndOffset(1)], [2, 3]);
      expect(() => tokens.getEndOffset(-1), throwsRangeError);
      expect(() => tokens.getEndOffset(2), throwsRangeError);
      expect([for (var i = 0; i < 3; i++) tokens.getMetadata(i)], [8, 9, 0]);
      expect(() => tokens.getMetadata(-1), throwsRangeError);
    });

    test('convertToEndOffset', () {
      final tokens = Uint32List.fromList([0, 1, 4, 2, 6, 3]);
      LineTokens.convertToEndOffset(tokens, 9);
      expect(tokens, [4, 1, 6, 2, 9, 3]);
      LineTokens.convertToEndOffset(.new(0), 9);
      final half = Uint32List(1);
      LineTokens.convertToEndOffset(half, 9);
      expect(half, [0]);
    });

    test('a line without tokens', () {
      final line = LineTokens(.new(0), '', TestLanguageIdCodec());
      expect(line.count, 0);
      expect(line.toString(), '');
      expect(line.findTokenIndexAtOffset(0), 0);
      expect(line.getMetadata(0), 0);
      expect(line.getLanguageId(0), 'null');
      expect(line.getStandardTokenType(0), other);
      expect(line.sliceAndInflate(0, 0, 0).count, 0);
      expect(
        line
            .getTokensInRange(OffsetRange(0, 0))
            .toLineTokens('', TestLanguageIdCodec())
            .count,
        0,
      );
      expect(
        getStandardTokenTypeAtPosition(_Model(line), const Position(1, 1)),
        other,
      );
      // Half a token counts as none.
      expect(LineTokens(.new(1), '', TestLanguageIdCodec()).count, 0);
    });

    test('withInserted keeps the metadata of the insertions', () {
      final tokens = create().withInserted([
        (offset: 3, text: 'XY', tokenMetadata: const TokenMetadata(third)),
      ]);
      expect(
        tokens.toString(),
        '[ab]{mtk1}[c]{mtk2 mtkb}[XY]{mtk3}[de]{mtk2 mtkb}[f]{mtk3}',
      );
    });

    test('withInserted returns the same object without insertions', () {
      final tokens = create();
      expect(tokens.withInserted([]), same(tokens));
    });

    test('reports tokens that do not fit the text, and goes on', () {
      final errors = <Object>[];
      final remove = errorHandler.addListener((error, _) => errors.add(error));
      final handler = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (_, _) {};
      addTearDown(() {
        remove();
        errorHandler.unexpectedErrorHandler = handler;
      });

      create();
      LineTokens(.new(0), '', TestLanguageIdCodec());
      expect(errors, isEmpty);

      final tokens = create(text: 'abcd');
      expect(errors.single, isStateError);
      expect(
        [for (var i = 0; i < 3; i++) tokens.getTokenText(i)],
        ['ab', 'cd', ''],
      );
      LineTokens(.new(0), 'a', TestLanguageIdCodec());
      expect(errors, hasLength(2));

      final old = LineTokens(
        .fromList([3, first]),
        'abcdef',
        TestLanguageIdCodec(),
      );
      expect(
        old.withInserted([
          (offset: 5, text: 'X', tokenMetadata: const TokenMetadata(third)),
        ]).toString(),
        '[abc]{mtk1}[de]{mtk0}[X]{mtk3}',
      );

      final reversed = LineTokens(
        .fromList([3, 0, 1, 0]),
        'a',
        TestLanguageIdCodec(),
      );
      expect(reversed.getTokenText(1), '');
      final swapped = LineTokens(
        .fromList([3, 0, 1, 0, 4, 0]),
        'abcd',
        TestLanguageIdCodec(),
      );
      expect(swapped.getTokenText(1), 'bc');
    });

    test('getStandardTokenTypeAtPosition', () {
      final model = _Model(create());
      expect(
        [
          for (var column = 1; column < 8; column++)
            getStandardTokenTypeAtPosition(model, Position(1, column))!.name,
        ],
        ['other', 'other', 'string', 'string', 'string', 'other', 'other'],
      );
      expect(model.tokenization.forcedLines, everyElement(1));
      expect(model.tokenization.forcedLines, hasLength(7));
      expect(
        getStandardTokenTypeAtPosition(model, const Position(2, 1)),
        isNull,
      );
      expect(model.tokenization.forcedLines, hasLength(7));
    });
  });

  group('TokenArray', () {
    List<(int, int, int)> render(TokenArray tokens) => tokens.map(
      (range, info) =>
          (range.start, range.endExclusive, info.metadata.foreground.value),
    );

    test('from and to the tokens of a line', () {
      final tokens = TokenArray.fromLineTokens(create());
      expect(render(tokens), [(0, 2, 1), (2, 5, 2), (5, 6, 3)]);

      final line = tokens.toLineTokens('ABCDEF', TestLanguageIdCodec());
      expect(line.toString(), '[AB]{mtk1}[CDE]{mtk2 mtkb}[F]{mtk3}');
    });

    test('slice', () {
      final tokens = TokenArray.fromLineTokens(create());
      expect(render(tokens.slice(OffsetRange(0, 6))), render(tokens));
      expect(render(tokens.slice(OffsetRange(1, 4))), [(0, 1, 1), (1, 3, 2)]);
      expect(render(tokens.slice(OffsetRange(3, 4))), [(0, 1, 2)]);
      expect(render(tokens.slice(OffsetRange(2, 5))), [(0, 3, 2)]);
      expect(render(tokens.slice(OffsetRange(5, 9))), [(0, 1, 3)]);
      expect(render(tokens.slice(OffsetRange(2, 2))), isEmpty);
    });

    test('append', () {
      final tokens = TokenArray.fromLineTokens(create());
      expect(render(tokens.slice(OffsetRange(0, 3)).append(tokens)), [
        (0, 2, 1),
        (2, 3, 2),
        (3, 5, 1),
        (5, 8, 2),
        (8, 9, 3),
      ]);
    });

    test('getTokensInRange', () {
      final line = create();
      final tokens = TokenArray.fromLineTokens(line);
      for (var start = 0; start < 7; start++) {
        for (var end = start; end < 8; end++) {
          expect(
            render(line.getTokensInRange(OffsetRange(start, end))),
            // A slice also has the token around an empty range.
            start == end
                ? isEmpty
                : render(tokens.slice(OffsetRange(start, end))),
            reason: '$start to $end',
          );
        }
      }
    });
  });
}

class _Model(LineTokens tokens) implements ITextModel {
  @override
  final _Tokenization tokenization = _Tokenization(tokens);

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Finds only line 1 cheap.
class _Tokenization(final LineTokens _tokens)
    implements ITokenizationTextModelPart {
  final List<int> forcedLines = [];

  @override
  bool isCheapToTokenize(int lineNumber) => lineNumber == 1;

  @override
  void forceTokenization(int lineNumber) => forcedLines.add(lineNumber);

  @override
  LineTokens getLineTokens(int lineNumber) => _tokens;

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
