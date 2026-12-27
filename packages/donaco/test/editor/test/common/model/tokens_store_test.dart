// Upstream: src/vs/editor/test/common/model/tokensStore.test.ts
import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages/language.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/languages/modes_registry.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/tokens/common.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_tokens_store.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:donaco/src/editor/common/tokens/sparse_multiline_tokens.dart';
import 'package:donaco/src/editor/common/tokens/sparse_tokens_store.dart';
import 'package:donaco/src/platform/configuration/common/configuration.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../core/test_language_id_codec.dart';
import '../test_text_model.dart';

typedef _Edit = (Range, String);

const _kSemanticColor = 5;

// Where upstream has a text model, these mostly have only the store of its
// semantic tokens.
void main() {
  SparseMultilineTokens create(int startLineNumber, List<int> tokens) =>
      SparseMultilineTokens(startLineNumber, .fromList(tokens));

  LineTokens lineOf(List<int> tokens, String text) =>
      LineTokens(.fromList(tokens), text, TestLanguageIdCodec());

  List<int> toArr(LineTokens tokens) => [
    for (var i = 0; i < tokens.count; i++) ...[
      tokens.getEndOffset(i),
      tokens.getMetadata(i),
    ],
  ];

  group('TokensStore', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    ({String text, SparseMultilineTokens tokens}) parseTokensState(
      List<String> state,
    ) {
      final text = <String>[];
      final tokens = <int>[];
      var baseLine = 1;
      for (final (i, line) in state.indexed) {
        final lineText = StringBuffer();
        for (final (j, part) in line.split('|').indexed) {
          if (j.isOdd) {
            if (tokens.isEmpty) {
              baseLine = i + 1;
            }
            tokens.addAll([
              i + 1 - baseLine,
              lineText.length,
              lineText.length + part.length,
              _kSemanticColor << kForegroundOffset | kSemanticUseForeground,
            ]);
          }
          lineText.write(part);
        }
        text.add(lineText.toString());
      }
      return (text: text.join('\n'), tokens: create(baseLine, tokens));
    }

    List<String> extractState(String text, SparseTokensStore store) => [
      for (final (i, line) in text.split('\n').indexed)
        () {
          final tokens = store.addSparseTokens(
            i + 1,
            LineTokens.empty(line, TestLanguageIdCodec()),
          );
          return [
            for (var j = 0; j < tokens.count; j++)
              tokens.getForeground(j).value == _kSemanticColor
                  ? '|${tokens.getTokenText(j)}|'
                  : tokens.getTokenText(j),
          ].join();
        }(),
    ];

    void testTokensAdjustment(
      List<String> rawInitialState,
      List<_Edit> edits,
      List<String> rawFinalState,
    ) {
      final (:text, :tokens) = parseTokensState(rawInitialState);
      final store = SparseTokensStore(TestLanguageIdCodec())
        ..set([tokens], isComplete: true);
      // The last edit first, as the text model does
      for (final (range, text) in edits.reversed) {
        final (:eolCount, :firstLineLength, :lastLineLength, eol: _) = countEol(
          text,
        );
        store.acceptEdit(
          range,
          eolCount: eolCount,
          firstLineLength: firstLineLength,
          lastLineLength: lastLineLength,
          firstCharCode: text.isEmpty ? 0 : text.codeUnitAt(0),
        );
      }
      final edit = TextEdit([
        for (final (range, text) in edits) TextReplacement(range, text),
      ]);
      expect(extractState(edit.applyToString(text), store), rawFinalState);
    }

    test('issue #86303 - color shifting between different tokens', () {
      testTokensAdjustment(
        [
          "import { |URI| } from 'vs/base/common/uri';",
          "const foo = |URI|.parse('hey');",
        ],
        [(const Range(2, 9, 2, 10), '')],
        [
          "import { |URI| } from 'vs/base/common/uri';",
          "const fo = |URI|.parse('hey');",
        ],
      );
    });

    test('deleting a newline', () {
      testTokensAdjustment(
        [
          "import { |URI| } from 'vs/base/common/uri';",
          "const foo = |URI|.parse('hey');",
        ],
        [(const Range(1, 42, 2, 1), '')],
        [
          "import { |URI| } from 'vs/base/common/uri';const foo = |URI|.parse('hey');",
        ],
      );
    });

    test('inserting a newline', () {
      testTokensAdjustment(
        [
          "import { |URI| } from 'vs/base/common/uri';const foo = |URI|.parse('hey');",
        ],
        [(const Range(1, 42, 1, 42), '\n')],
        [
          "import { |URI| } from 'vs/base/common/uri';",
          "const foo = |URI|.parse('hey');",
        ],
      );
    });

    test('deleting a newline 2', () {
      testTokensAdjustment(
        [
          'import { ',
          "    |URI| } from 'vs/base/common/uri';const foo = |URI|.parse('hey');",
        ],
        [(const Range(1, 10, 2, 5), '')],
        [
          "import { |URI| } from 'vs/base/common/uri';const foo = |URI|.parse('hey');",
        ],
      );
    });

    test('issue #179268: a complex edit', () {
      testTokensAdjustment(
        [
          "|export| |'interior_material_selector.dart'|;",
          "|export| |'mileage_selector.dart'|;",
          "|export| |'owners_selector.dart'|;",
          "|export| |'price_selector.dart'|;",
          "|export| |'seat_count_selector.dart'|;",
          "|export| |'year_selector.dart'|;",
          "|export| |'winter_options_selector.dart'|;|export| |'camera_selector.dart'|;",
        ],
        [
          (const Range(1, 9, 1, 9), "camera_selector.dart';\nexport '"),
          (const Range(6, 9, 7, 9), ''),
          (const Range(7, 39, 7, 39), '\n'),
          (const Range(7, 47, 7, 48), 'ye'),
          (const Range(7, 49, 7, 51), ''),
          (const Range(7, 52, 7, 53), ''),
        ],
        [
          "|export| |'|camera_selector.dart';",
          "export 'interior_material_selector.dart';",
          "|export| |'mileage_selector.dart'|;",
          "|export| |'owners_selector.dart'|;",
          "|export| |'price_selector.dart'|;",
          "|export| |'seat_count_selector.dart'|;",
          "|export| |'||winter_options_selector.dart'|;",
          "|export| |'year_selector.dart'|;",
        ],
      );
    });

    test('issue #91936: Semantic token color highlighting fails on line with selected text', () {
      const text = "                    else if (\$s = 08) then '\\b'";
      final store = SparseTokensStore(TestLanguageIdCodec())
        ..set([
          create(1, [
            0, 20, 24, 0x78010, //
            0, 25, 27, 0x78010, //
            0, 28, 29, 0x8010, //
            0, 29, 31, 0x80010, //
            0, 32, 33, 0x8010, //
            0, 34, 36, 0x30010, //
            0, 36, 37, 0x8010, //
            0, 38, 42, 0x78010, //
            0, 43, 47, 0x58010, //
          ]),
        ], isComplete: true);
      // What a text model without a tokenizer has
      final line = ContiguousTokensStore(TestLanguageIdCodec())
          .getTokens('plaintext', 0, text);

      expect(toArr(store.addSparseTokens(1, line)), [
        20, 0x2008401, //
        24, 0x2078401, //
        25, 0x2008401, //
        27, 0x2078401, //
        28, 0x2008401, //
        29, 0x2008401, //
        31, 0x2080401, //
        32, 0x2008401, //
        33, 0x2008401, //
        34, 0x2008401, //
        36, 0x2030401, //
        37, 0x2008401, //
        38, 0x2008401, //
        42, 0x2078401, //
        43, 0x2008401, //
        47, 0x2058401, //
      ]);
    });

    test('issue #147944: Language id "vs.editor.nullLanguage" is not configured nor known', () {
      // The real one, as upstream, which knows whether a language is registered.
      final configurations = LanguageConfigurationService(
        configurationService: _NoSettings(),
        languageService: _PlaintextOnly(),
      );
      addTearDown(configurations.dispose);
      final model = createTextModel(
        '--[[\n\n]]',
        languageConfigurationService: configurations,
      );
      addTearDown(model.dispose);
      model.tokenization.setSemanticTokens([
        create(1, [
          0, 2, 4, 0x8010, //
          1, 0, 0, 0x8010, //
          2, 0, 2, 0x8010, //
        ]),
      ], isComplete: true);
      expect(model.getWordAtPosition(const Position(2, 1)), isNull);
    });

    test('partial tokens 1', () {
      final store = SparseTokensStore(TestLanguageIdCodec())
        ..setPartial(const Range(1, 1, 31, 2), [
          create(5, [
            0, 5, 10, 1, //
            5, 5, 10, 2, //
            10, 5, 10, 3, //
            15, 5, 10, 4, //
            20, 5, 10, 5, //
            25, 5, 10, 6, //
          ]),
        ])
        ..setPartial(const Range(18, 1, 42, 1), [
          create(20, [
            0, 5, 10, 4, //
            5, 5, 10, 5, //
            10, 5, 10, 6, //
            15, 5, 10, 7, //
            20, 5, 10, 8, //
          ]),
        ])
        ..setPartial(const Range(1, 1, 31, 2), [
          create(5, [
            0, 5, 10, 1, //
            5, 5, 10, 2, //
            10, 5, 10, 3, //
            15, 5, 10, 4, //
            20, 5, 10, 5, //
            25, 5, 10, 6, //
          ]),
        ]);

      final lineTokens = store.addSparseTokens(
        10,
        lineOf([12, 1], 'enum Enum1 {'),
      );
      expect(lineTokens.count, 3);
    });

    test('partial tokens 2', () {
      final store = SparseTokensStore(TestLanguageIdCodec())
        ..setPartial(const Range(1, 1, 31, 2), [
          create(5, [
            0, 5, 10, 1, //
            5, 5, 10, 2, //
            10, 5, 10, 3, //
            15, 5, 10, 4, //
            20, 5, 10, 5, //
            25, 5, 10, 6, //
          ]),
        ])
        ..setPartial(const Range(6, 1, 36, 2), [
          create(10, [
            0, 5, 10, 2, //
            5, 5, 10, 3, //
            10, 5, 10, 4, //
            15, 5, 10, 5, //
            20, 5, 10, 6, //
          ]),
        ])
        ..setPartial(const Range(17, 1, 42, 1), [
          create(20, [
            0, 5, 10, 4, //
            5, 5, 10, 5, //
            10, 5, 10, 6, //
            15, 5, 10, 7, //
            20, 5, 10, 8, //
          ]),
        ]);

      final lineTokens = store.addSparseTokens(
        20,
        lineOf([12, 1], 'enum Enum1 {'),
      );
      expect(lineTokens.count, 3);
    });

    test('partial tokens 3', () {
      final store = SparseTokensStore(TestLanguageIdCodec())
        ..setPartial(const Range(1, 1, 31, 2), [
          create(5, [
            0, 5, 10, 1, //
            5, 5, 10, 2, //
            10, 5, 10, 3, //
            15, 5, 10, 4, //
            20, 5, 10, 5, //
            25, 5, 10, 6, //
          ]),
        ])
        ..setPartial(const Range(11, 1, 16, 2), [
          create(10, [
            0, 5, 10, 3, //
            5, 5, 10, 4, //
          ]),
        ]);

      final lineTokens = store.addSparseTokens(
        5,
        lineOf([12, 1], 'enum Enum1 {'),
      );
      expect(lineTokens.count, 3);
    });

    test('issue #94133: Semantic colors stick around when using (only) range provider', () {
      final store = SparseTokensStore(TestLanguageIdCodec())
        ..setPartial(const Range(1, 1, 1, 20), [
          create(1, [
            0, 9, 11, 1, //
          ]),
        ])
        ..setPartial(const Range(1, 1, 1, 20), []);

      final lineTokens = store.addSparseTokens(
        1,
        lineOf([12, 1], 'enum Enum1 {'),
      );
      expect(lineTokens.count, 1);
    });

    test('bug', () {
      SparseMultilineTokens createTokens(List<(int, int, int)> tokens) {
        final firstLineNumber = tokens.first.$1;
        return create(firstLineNumber, [
          for (final (lineNumber, startChar, endChar) in tokens) ...[
            lineNumber - firstLineNumber,
            startChar,
            endChar,
            (lineNumber + startChar) % 13,
          ],
        ]);
      }

      final store = SparseTokensStore(TestLanguageIdCodec())
        ..setPartial(const Range(36446, 1, 36475, 115), [
          createTokens([
            (36448, 24, 29), (36448, 33, 46), (36448, 47, 54), //
            (36450, 25, 35), (36450, 36, 50), (36451, 28, 33), //
            (36451, 36, 49), (36451, 50, 57), (36452, 35, 53), //
            (36452, 54, 62), (36454, 33, 38), (36454, 41, 54), //
            (36454, 55, 60), (36455, 35, 53), (36455, 54, 62), //
            (36457, 33, 44), (36457, 45, 49), (36457, 50, 56), //
            (36457, 62, 83), (36457, 84, 88), (36458, 35, 53), //
            (36458, 54, 62), (36460, 33, 37), (36460, 38, 42), //
            (36460, 47, 57), (36460, 58, 67), (36461, 35, 53), //
            (36461, 54, 62), (36463, 34, 38), (36463, 39, 45), //
            (36463, 46, 51), (36463, 54, 63), (36463, 64, 71), //
            (36463, 76, 80), (36463, 81, 87), (36463, 88, 92), //
            (36463, 97, 107), (36463, 108, 119), (36464, 35, 53), //
            (36464, 54, 62), (36466, 33, 71), (36466, 72, 76), //
            (36467, 35, 53), (36467, 54, 62), (36469, 24, 29), //
            (36469, 33, 46), (36469, 47, 54), (36470, 24, 35), //
            (36470, 38, 46), (36473, 25, 35), (36473, 36, 51), //
            (36474, 28, 33), (36474, 36, 49), (36474, 50, 58), //
            (36475, 35, 53), (36475, 54, 62),
          ]),
        ])
        ..setPartial(const Range(36436, 1, 36464, 142), [
          createTokens([
            (36437, 33, 37), (36437, 38, 42), (36437, 47, 57), //
            (36437, 58, 67), (36438, 35, 53), (36438, 54, 62), //
            (36440, 24, 29), (36440, 33, 46), (36440, 47, 53), //
            (36442, 25, 35), (36442, 36, 50), (36443, 30, 39), //
            (36443, 42, 46), (36443, 47, 53), (36443, 54, 58), //
            (36443, 63, 73), (36443, 74, 84), (36443, 87, 91), //
            (36443, 92, 98), (36443, 101, 105), (36443, 106, 112), //
            (36443, 113, 119), (36444, 28, 37), (36444, 38, 42), //
            (36444, 47, 57), (36444, 58, 75), (36444, 80, 95), //
            (36444, 96, 105), (36445, 35, 53), (36445, 54, 62), //
            (36448, 24, 29), (36448, 33, 46), (36448, 47, 54), //
            (36450, 25, 35), (36450, 36, 50), (36451, 28, 33), //
            (36451, 36, 49), (36451, 50, 57), (36452, 35, 53), //
            (36452, 54, 62), (36454, 33, 38), (36454, 41, 54), //
            (36454, 55, 60), (36455, 35, 53), (36455, 54, 62), //
            (36457, 33, 44), (36457, 45, 49), (36457, 50, 56), //
            (36457, 62, 83), (36457, 84, 88), (36458, 35, 53), //
            (36458, 54, 62), (36460, 33, 37), (36460, 38, 42), //
            (36460, 47, 57), (36460, 58, 67), (36461, 35, 53), //
            (36461, 54, 62), (36463, 34, 38), (36463, 39, 45), //
            (36463, 46, 51), (36463, 54, 63), (36463, 64, 71), //
            (36463, 76, 80), (36463, 81, 87), (36463, 88, 92), //
            (36463, 97, 107), (36463, 108, 119), (36464, 35, 53), //
            (36464, 54, 62),
          ]),
        ])
        ..setPartial(const Range(36457, 1, 36485, 140), [
          createTokens([
            (36457, 33, 44), (36457, 45, 49), (36457, 50, 56), //
            (36457, 62, 83), (36457, 84, 88), (36458, 35, 53), //
            (36458, 54, 62), (36460, 33, 37), (36460, 38, 42), //
            (36460, 47, 57), (36460, 58, 67), (36461, 35, 53), //
            (36461, 54, 62), (36463, 34, 38), (36463, 39, 45), //
            (36463, 46, 51), (36463, 54, 63), (36463, 64, 71), //
            (36463, 76, 80), (36463, 81, 87), (36463, 88, 92), //
            (36463, 97, 107), (36463, 108, 119), (36464, 35, 53), //
            (36464, 54, 62), (36466, 33, 71), (36466, 72, 76), //
            (36467, 35, 53), (36467, 54, 62), (36469, 24, 29), //
            (36469, 33, 46), (36469, 47, 54), (36470, 24, 35), //
            (36470, 38, 46), (36473, 25, 35), (36473, 36, 51), //
            (36474, 28, 33), (36474, 36, 49), (36474, 50, 58), //
            (36475, 35, 53), (36475, 54, 62), (36477, 28, 32), //
            (36477, 33, 37), (36477, 42, 52), (36477, 53, 69), //
            (36478, 32, 36), (36478, 37, 41), (36478, 46, 56), //
            (36478, 57, 74), (36479, 32, 36), (36479, 37, 41), //
            (36479, 46, 56), (36479, 57, 76), (36480, 32, 36), //
            (36480, 37, 41), (36480, 46, 56), (36480, 57, 68), //
            (36481, 32, 36), (36481, 37, 41), (36481, 46, 56), //
            (36481, 57, 68), (36482, 39, 57), (36482, 58, 66), //
            (36484, 34, 38), (36484, 39, 45), (36484, 46, 50), //
            (36484, 55, 65), (36484, 66, 82), (36484, 86, 97), //
            (36484, 98, 102), (36484, 103, 109), (36484, 111, 124), //
            (36484, 125, 133), (36485, 39, 57), (36485, 58, 66),
          ]),
        ])
        ..setPartial(const Range(36441, 1, 36469, 56), [
          createTokens([
            (36442, 25, 35), (36442, 36, 50), (36443, 30, 39), //
            (36443, 42, 46), (36443, 47, 53), (36443, 54, 58), //
            (36443, 63, 73), (36443, 74, 84), (36443, 87, 91), //
            (36443, 92, 98), (36443, 101, 105), (36443, 106, 112), //
            (36443, 113, 119), (36444, 28, 37), (36444, 38, 42), //
            (36444, 47, 57), (36444, 58, 75), (36444, 80, 95), //
            (36444, 96, 105), (36445, 35, 53), (36445, 54, 62), //
            (36448, 24, 29), (36448, 33, 46), (36448, 47, 54), //
            (36450, 25, 35), (36450, 36, 50), (36451, 28, 33), //
            (36451, 36, 49), (36451, 50, 57), (36452, 35, 53), //
            (36452, 54, 62), (36454, 33, 38), (36454, 41, 54), //
            (36454, 55, 60), (36455, 35, 53), (36455, 54, 62), //
            (36457, 33, 44), (36457, 45, 49), (36457, 50, 56), //
            (36457, 62, 83), (36457, 84, 88), (36458, 35, 53), //
            (36458, 54, 62), (36460, 33, 37), (36460, 38, 42), //
            (36460, 47, 57), (36460, 58, 67), (36461, 35, 53), //
            (36461, 54, 62), (36463, 34, 38), (36463, 39, 45), //
            (36463, 46, 51), (36463, 54, 63), (36463, 64, 71), //
            (36463, 76, 80), (36463, 81, 87), (36463, 88, 92), //
            (36463, 97, 107), (36463, 108, 119), (36464, 35, 53), //
            (36464, 54, 62), (36466, 33, 71), (36466, 72, 76), //
            (36467, 35, 53), (36467, 54, 62), (36469, 24, 29), //
            (36469, 33, 46), (36469, 47, 54), (36470, 24, 35),
          ]),
        ]);

      final lineTokens = store.addSparseTokens(
        36451,
        lineOf([
          60,
          1,
        ], '                        if (flags & ModifierFlags.Ambient) {'),
      );
      expect(lineTokens.count, 7);
    });

    test(
      'issue #95949: Identifiers are colored in bold when targetting keywords',
      () {
        int createTMMetadata(int foreground, FontStyle fontStyle) =>
            53 << kLanguageIdOffset |
            fontStyle.value << kFontStyleOffset |
            foreground << kForegroundOffset;

        final store = SparseTokensStore(TestLanguageIdCodec())
          ..set([
            create(1, [
              0, 6, 11, 1 << kForegroundOffset | kSemanticUseForeground, //
            ]),
          ], isComplete: true);

        final lineTokens = store.addSparseTokens(
          1,
          lineOf([
            5, createTMMetadata(5, .bold), //
            14, createTMMetadata(1, .none),
            17, createTMMetadata(6, .none),
            18, createTMMetadata(1, .none),
          ], 'const hello = 123;'),
        );

        expect(toArr(lineTokens), [
          5, createTMMetadata(5, .bold), //
          6, createTMMetadata(1, .none),
          11, createTMMetadata(1, .none),
          14, createTMMetadata(1, .none),
          17, createTMMetadata(6, .none),
          18, createTMMetadata(1, .none),
        ]);
      },
    );

    test('BUG: setPartial with startLineNumber > 1 and token removal creates invalid state', () {
      // Set initial tokens on line 5
      final store = SparseTokensStore(TestLanguageIdCodec())
        ..set([
          create(5, [0, 5, 10, 1]),
        ], isComplete: false);

      expect(store.isEmpty, false);

      // Remove all tokens via setPartial
      store.setPartial(const Range(5, 1, 5, 20), []);

      // The store should remove empty pieces and remain valid
      expect(store.isEmpty, true);
    });

    test('BUG: setPartial with split that creates empty first piece with invalid line numbers', () {
      // Set initial tokens - token is on line 11
      final store = SparseTokensStore(TestLanguageIdCodec())
        ..set([
          create(1, [10, 5, 10, 1]),
        ], isComplete: false)
        // A split where the first piece is empty
        ..setPartial(const Range(1, 1, 5, 1), []);

      expect(store.isEmpty, false);

      // The token at line 11 should be retrievable after the split
      final lineTokens = store.addSparseTokens(
        11,
        lineOf([22, 1], '    test line text    '),
      );
      expect(lineTokens.count, 3);
      expect(lineTokens.getStartOffset(1), 5);
      expect(lineTokens.getEndOffset(1), 10);
    });

    test('addSparseTokens skips overlapping semantic tokens that produce backward endOffsets', () {
      // An edit at a token boundary can expand a token and create overlapping
      // ranges. The merge must not produce backward end offsets, otherwise
      // `LineTokens.withInserted` copies characters again.
      const semanticMeta1 = 1 << kForegroundOffset | kSemanticUseForeground;
      const semanticMeta2 = 2 << kForegroundOffset | kSemanticUseForeground;
      final store = SparseTokensStore(TestLanguageIdCodec())
        ..set([
          create(1, [
            0, 0, 1, semanticMeta1, // 'f' at (0,1)
            0, 1, 2, semanticMeta2, // '=' at (1,2)
            0, 2, 3, semanticMeta1, // '1' at (2,3)
            0, 3, 5, semanticMeta2, // '+a' at (3,5) - expanded after edit
            0, 4, 5, semanticMeta1, // overlapping: 'a' at (4,5)
          ]),
        ], isComplete: true);

      final lineTokens = store.addSparseTokens(
        1,
        lineOf([6, 3 << kForegroundOffset], 'f=1+a2'),
      );

      for (var i = 1; i < lineTokens.count; i++) {
        expect(
          lineTokens.getEndOffset(i),
          greaterThan(lineTokens.getEndOffset(i - 1)),
        );
      }

      final withInjected = lineTokens.withInserted([
        (offset: 0, text: '  ', tokenMetadata: LineTokens.defaultTokenMetadata),
      ]);
      expect(withInjected.lineContent, '  f=1+a2');
    });

    test('piece with startLineNumber 0 and endLineNumber -1 after encompassing deletion', () {
      final piece = create(5, [
        0, 0, 5, 1, // line 5, chars 0-5
        5, 0, 5, 2, // line 10, chars 0-5
      ]);
      final store = SparseTokensStore(TestLanguageIdCodec())
        ..set([piece], isComplete: false);

      expect(piece.startLineNumber, 5);
      expect(piece.endLineNumber, 10);
      expect(piece.isEmpty, false);

      store.acceptEdit(
        const Range(1, 1, 20, 1),
        eolCount: 0,
        firstLineLength: 0,
        lastLineLength: 0,
        firstCharCode: 0,
      );

      expect(piece.isEmpty, true);
      expect(piece.startLineNumber, 0);
      expect(piece.endLineNumber, -1);
      expect(piece.range, isNull);
      expect(piece.getLineTokens(0), isNull);
      expect(store.isEmpty, true);
    });
  });

  group('SparseTokensStore', () {
    test('puts new tokens before the ones behind them in the same line', () {
      final store = SparseTokensStore(TestLanguageIdCodec())
        ..setPartial(const Range(1, 1, 1, 20), [
          create(1, [0, 10, 15, 1]),
        ])
        ..setPartial(const Range(1, 1, 1, 6), [
          create(1, [0, 0, 5, 1]),
        ]);

      final tokens = store.addSparseTokens(1, lineOf([20, 1], 'a' * 20));
      // Only the first piece with tokens in a line counts.
      expect(
        [for (var i = 0; i < tokens.count; i++) tokens.getEndOffset(i)],
        [5, 20],
      );
    });

    test('puts new tokens between those before and behind them in a line', () {
      final store = SparseTokensStore(TestLanguageIdCodec())
        ..setPartial(const Range(1, 1, 1, 20), [
          create(1, [0, 0, 2, 1, 0, 10, 15, 1]),
        ])
        ..setPartial(const Range(1, 5, 1, 8), [
          create(1, [0, 5, 7, 1]),
        ]);

      final tokens = store.addSparseTokens(1, lineOf([20, 1], 'a' * 20));
      // As above, only the first piece counts.
      expect(
        [for (var i = 0; i < tokens.count; i++) tokens.getEndOffset(i)],
        [2, 20],
      );
    });

    SparseTokensStore storeOf(List<SparseMultilineTokens>? pieces) =>
        SparseTokensStore(TestLanguageIdCodec())..set(pieces, isComplete: true);

    test('flush', () {
      final store = storeOf([
        create(1, [0, 0, 1, 1]),
      ]);
      expect((store.isEmpty, store.isComplete), (false, true));
      store.flush();
      expect((store.isEmpty, store.isComplete), (true, false));
    });

    test('set copies the list and also takes null', () {
      final pieces = [
        create(1, [0, 0, 1, 1]),
      ];
      final store = storeOf(pieces);
      pieces.clear();
      expect(store.isEmpty, false);
      store.set(null, isComplete: false);
      expect((store.isEmpty, store.isComplete), (true, false));
    });

    test('set reports tokens that are not in the text', () {
      final limiter = SparseMultilineTokens.rateLimiter;
      addTearDown(() => SparseMultilineTokens.rateLimiter = limiter);
      SparseMultilineTokens.rateLimiter = RateLimiter(double.infinity);

      final messages = <String>[];
      runZoned(
        () => SparseTokensStore(TestLanguageIdCodec()).set(
          [
            create(1, [0, 0, 3, 1]),
            create(1, [0, 0, 4, 1]),
          ],
          isComplete: true,
          textModel: _Model(),
        ),
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => messages.add(line),
        ),
      );
      expect(messages, hasLength(1));
    });

    test('the tokens of a line stay when those of another are asked for', () {
      const color = _kSemanticColor << kForegroundOffset;
      final store = storeOf([
        create(1, [0, 1, 2, color | 16]),
        create(2, [0, 1, 3, color | 16]),
      ]);
      // One token ends, and one within it starts and ends.
      final first = store.addSparseTokens(1, lineOf([4, 5], 'abcd'));
      final second = store.addSparseTokens(2, lineOf([4, 6], 'abcd'));
      expect(toArr(first), [1, 5, 2, color | 5, 4, 5]);
      expect(toArr(second), [1, 6, 3, color | 6, 4, 6]);
    });

    test('addSparseTokens to a line with too few tokens', () {
      // The line reports that its tokens do not fit its text.
      final errors = <Object>[];
      final handler = errorHandler.unexpectedErrorHandler;
      addTearDown(() => errorHandler.unexpectedErrorHandler = handler);
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);

      final store = storeOf([
        create(1, [0, 1, 3, _kSemanticColor << kForegroundOffset | 16]),
      ]);
      expect(toArr(store.addSparseTokens(1, lineOf([], 'abc'))), [
        3,
        _kSemanticColor << kForegroundOffset,
      ]);
      expect(errors, hasLength(1));

      // Behind the last token, its metadata goes on.
      expect(toArr(store.addSparseTokens(1, lineOf([1, 5], 'abc'))), [
        1,
        5,
        3,
        _kSemanticColor << kForegroundOffset | 5,
      ]);
      expect(toArr(store.addSparseTokens(1, lineOf([1, 5, 2, 6], 'abcd'))), [
        1,
        5,
        2,
        _kSemanticColor << kForegroundOffset | 6,
        3,
        _kSemanticColor << kForegroundOffset | 6,
      ]);
    });
  });
}

/// A model with one line of 3 characters.
class _Model implements ITextModel {
  @override
  int get lineCount => 1;

  @override
  int getLineLength(int lineNumber) => 3;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoSettings implements IConfigurationService {
  @override
  Event<IConfigurationChangeEvent> get onDidChangeConfiguration => .none;

  @override
  Object? getValue(String section, [ConfigurationOverrides? overrides]) => null;
}

class _PlaintextOnly implements ILanguageService {
  @override
  bool isRegisteredLanguageId(String languageId) =>
      languageId == kPlaintextLanguageId;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
