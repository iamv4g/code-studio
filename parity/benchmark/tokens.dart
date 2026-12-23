import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens_builder.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_tokens_store.dart';
import 'package:donaco/src/editor/common/tokens/sparse_multiline_tokens.dart';
import 'package:donaco/src/editor/common/tokens/sparse_tokens_store.dart';

import 'measure.dart';

class const _Codec() implements ILanguageIdCodec {
  @override
  LanguageId encodeLanguageId(String languageId) =>
      LanguageId(int.parse(languageId.substring(1)));

  @override
  String decodeLanguageId(LanguageId languageId) => 'l${languageId.value}';
}

/// The same work as in `tokens.ts`: lines of 40 characters with 8 tokens, of
/// which 3 have a semantic one.
void main() {
  _measureLines(100);
  _measureLines(10000);
}

Uint32List _lineTokens(int line, int seed) => Uint32List.fromList([
  for (var token = 0; token < 8; token++) ...[
    5 * token + 5,
    1 | (1 + (line + token * seed) % 20) << 15 | 2 << 24,
  ],
]);

Uint32List _semanticTokens(int lines) => Uint32List.fromList([
  for (var line = 0; line < lines; line++)
    for (var token = 0; token < 3; token++) ...[
      line,
      10 * token + 5,
      10 * token + 10,
      0x10 | (1 + (line + token) % 20) << 15,
    ],
]);

void _measureLines(int lines) {
  const codec = _Codec();
  const length = 40;
  final text = 'x' * length;
  var sum = 0;
  void add(int value) => sum = (sum + value) % 1000003;

  final tokens = [
    for (var seed = 1; seed < 3; seed++)
      [for (var line = 0; line < lines; line++) _lineTokens(line, seed)],
  ];
  final store = ContiguousTokensStore(codec);
  void setTokens(List<Uint32List> all) {
    for (final (line, lineTokens) in all.indexed) {
      add(store.setTokens('l1', line, length, lineTokens) ? 1 : 0);
    }
  }

  measure(
    '$lines lines: set the tokens',
    lines,
    (i) => setTokens(tokens[i % 2]),
  );
  setTokens(tokens.first);
  measure('$lines lines: get the tokens and read them', lines, (_) {
    for (var line = 0; line < lines; line++) {
      final lineTokens = store.getTokens('l1', line, text);
      final count = lineTokens.count;
      for (var i = 0; i < count; i++) {
        add(lineTokens.getEndOffset(i) + (lineTokens.getForeground(i) as int));
      }
    }
  });
  measure('$lines lines: find the token of each character', 100 * length, (_) {
    for (var line = 0; line < 100; line++) {
      final lineTokens = store.getTokens('l1', line, text);
      for (var i = 0; i < length; i++) {
        add(lineTokens.findTokenIndexAtOffset(i));
      }
    }
  });

  final middle = lines ~/ 2;
  final before = Range(middle, 13, middle, 13);
  final typed = Range(middle, 13, middle, 14);
  final broken = Range(middle, 13, middle + 1, 1);
  measure('$lines lines: type and delete a character', 200, (_) {
    for (var i = 0; i < 100; i++) {
      store
        ..acceptEdit(before, eolCount: 0, firstLineLength: 1)
        ..acceptEdit(typed, eolCount: 0, firstLineLength: 0);
    }
  });
  measure('$lines lines: break and join a line', 200, (_) {
    for (var i = 0; i < 100; i++) {
      store
        ..acceptEdit(before, eolCount: 1, firstLineLength: 0)
        ..acceptEdit(broken, eolCount: 0, firstLineLength: 0);
    }
  });

  measure('$lines lines: write the tokens and read them', lines, (_) {
    final builder = ContiguousMultilineTokensBuilder();
    for (final (line, lineTokens) in tokens.first.indexed) {
      builder.add(line + 1, lineTokens);
    }
    add(
      ContiguousMultilineTokensBuilder.deserialize(builder.serialize())
          .first
          .endLineNumber,
    );
  });

  final sparse = SparseTokensStore(codec)
    ..set([SparseMultilineTokens(1, _semanticTokens(lines))], isComplete: true);
  final contiguous = [
    for (var line = 0; line < lines; line++) store.getTokens('l1', line, text),
  ];
  measure('$lines lines: add the semantic tokens', lines, (_) {
    for (var line = 0; line < lines; line++) {
      add(sparse.addSparseTokens(line + 1, contiguous[line]).count);
    }
  });
  measure('$lines lines: type among semantic tokens', 2 * lines, (_) {
    sparse
      ..acceptEdit(
        before,
        eolCount: 0,
        firstLineLength: 1,
        lastLineLength: 1,
        firstCharCode: 0x78,
      )
      ..acceptEdit(
        typed,
        eolCount: 0,
        firstLineLength: 0,
        lastLineLength: 0,
        firstCharCode: 0,
      );
  });

  sum = 0;
  for (var line = 0; line < lines; line++) {
    final lineTokens = sparse.addSparseTokens(
      line + 1,
      store.getTokens('l1', line, text),
    );
    for (var i = 0; i < lineTokens.count; i++) {
      add(
        lineTokens.getEndOffset(i) * (i + 1) +
            (lineTokens.getForeground(i) as int),
      );
    }
  }
  check('$lines lines', sum);
}
