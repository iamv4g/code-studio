import 'dart:math';
import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model_tokens.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens_builder.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_tokens_store.dart';

import 'measure.dart';

class _State(final int value) implements IState {
  @override
  IState clone() => _State(value);

  @override
  bool equals(IState other) => other is _State && other.value == value;
}

final _template = Uint32List.fromList([
  for (var i = 0; i < 8; i++) ...[5 * i, 1 | (1 + i) << 15 | 2 << 24],
]);

class _Support() implements ITokenizationSupport {
  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

  @override
  IBackgroundTokenizer? createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) => null;

  @override
  IState getInitialState() => _State(0);

  @override
  TokenizationResult tokenize(
    String line,
    IState state, {
    required bool hasEol,
  }) => throw UnimplementedError();

  @override
  EncodedTokenizationResult tokenizeEncoded(
    String line,
    IState state, {
    required bool hasEol,
  }) => EncodedTokenizationResult(.fromList(_template), const [], state);
}

class _Codec() implements ILanguageIdCodec {
  @override
  LanguageId encodeLanguageId(String languageId) =>
      LanguageId(int.parse(languageId.substring(1)));

  @override
  String decodeLanguageId(LanguageId languageId) => 'l${languageId.value}';
}

class _Model(@override var int lineCount) implements ITextModel {
  final String _text = 'x' * 40;

  @override
  String get languageId => 'l1';

  @override
  String getLineContent(int lineNumber) => _text;

  @override
  int getLineLength(int lineNumber) => 40;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The same work as in `tokenization.ts`: lines of 40 characters with 8 tokens,
/// which a tokenizer gives almost for nothing.
void main() {
  for (final lines in [100, 10000, 100000]) {
    _measure(lines);
  }
}

void _measure(int lines) {
  final text = 'x' * 40;
  final codec = _Codec();
  final support = _Support();
  final model = _Model(lines);
  late TokenizerWithStateStore tokenizer;
  late ContiguousTokensStore store;
  void reset() {
    model.lineCount = lines;
    tokenizer = TokenizerWithStateStore(
      model,
      support,
      support.getInitialState(),
      codec,
    );
    store = ContiguousTokensStore(codec);
  }

  int tokenize(int line) {
    final builder = ContiguousMultilineTokensBuilder();
    tokenizer.updateTokensUntilLine(builder, line);
    return store.setMultilineTokens(builder.finalize(), model).length;
  }

  void edit(Range range, int eolCount, int length) {
    store.acceptEdit(range, eolCount: eolCount, firstLineLength: length);
    final oldCount = range.endLineNumber - range.startLineNumber + 1;
    tokenizer.store.acceptChange(range.startLineNumber, oldCount, eolCount + 1);
    model.lineCount += eolCount + 1 - oldCount;
  }

  void breakAndJoin(int line) {
    edit(Range(line, 13, line, 13), 1, 0);
    tokenize(line + 1);
    edit(Range(line, 13, line + 1, 1), 0, 0);
    tokenize(line);
  }

  final name = '$lines lines';
  measure('$name: tokenize from the start, for each line', lines, (_) {
    reset();
    tokenize(lines);
  });
  reset();
  tokenize(lines);
  final middle = lines ~/ 2;
  measure('$name: type and delete a character', 200, (_) {
    for (var i = 0; i < 100; i++) {
      edit(Range(middle, 13, middle, 13), 0, 1);
      tokenize(middle);
      edit(Range(middle, 13, middle, 14), 0, 0);
      tokenize(middle);
    }
  });
  measure('$name: break and join a line', 20, (_) {
    for (var i = 0; i < 10; i++) {
      breakAndJoin(middle);
    }
  });
  measure(
    '$name: break and join a line, near the start and the end in turn',
    20,
    (_) {
      for (var i = 0; i < 5; i++) {
        breakAndJoin(2);
        breakAndJoin(lines - 2);
      }
    },
  );
  final places = min(1000, lines ~/ 2);
  final distance = lines ~/ places;
  measure('$name: type and delete in $places places', 2 * places, (_) {
    for (var i = places - 1; i >= 0; i--) {
      final line = 1 + i * distance;
      edit(Range(line, 13, line, 13), 0, 1);
    }
    tokenize(model.lineCount);
    for (var i = places - 1; i >= 0; i--) {
      final line = 1 + i * distance;
      edit(Range(line, 13, line, 14), 0, 0);
    }
    tokenize(model.lineCount);
  });
  measure('$name: break and join in $places places', 2 * places, (_) {
    for (var i = places - 1; i >= 0; i--) {
      final line = 1 + i * distance;
      edit(Range(line, 13, line, 13), 1, 0);
    }
    tokenize(model.lineCount);
    for (var i = places - 1; i >= 0; i--) {
      final line = 1 + i * (distance + 1);
      edit(Range(line, 13, line + 1, 1), 0, 0);
    }
    tokenize(model.lineCount);
  });

  var sum = 0;
  for (var line = 0; line < lines + 2; line++) {
    final tokens = store.getTokens('l1', line, text);
    final last = tokens.getForeground(tokens.count - 1) as int;
    sum = (sum * 31 + tokens.count + last) % 1000003;
  }
  check(name, '$sum ${model.lineCount} ${tokenizer.store.allStatesValid}');
}
