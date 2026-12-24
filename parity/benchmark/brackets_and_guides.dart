import 'dart:math' as math;
import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_impl.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_guides.dart';

import 'measure.dart';

const _block = [
  '  function name(a, b) {',
  '    if (a[0] === b) {',
  '      call({ x: [1, 2], y: b }, 3);',
  '',
  '      const value = a.map(x => x + 1);',
  '    } else {',
  '      return b(a);',
  '    }',
  '    call(value);',
  '  }',
];

class _State() implements IState {
  @override
  IState clone() => this;

  @override
  bool equals(IState other) => true;
}

/// Gives a token to each word, almost for nothing.
class _Support() implements ITokenizationSupport, IBackgroundTokenizer {
  late IBackgroundTokenizationStore store;

  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

  @override
  IBackgroundTokenizer createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) {
    this.store = store;
    return this;
  }

  @override
  void requestTokens(int startLineNumber, int endLineNumberExclusive) {}

  @override
  void reportMismatchingTokens(int lineNumber) {}

  @override
  void dispose() {}

  @override
  IState getInitialState() => _State();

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
  }) {
    final tokens = Uint32List(2 * (line.length + 7 >> 3));
    for (var i = 0; i < tokens.length; i += 2) {
      tokens[i] = 4 * i;
      tokens[i + 1] = 1 | kBalancedBracketsMask | (1 + i) << 15;
    }
    return EncodedTokenizationResult(tokens, const [], state);
  }
}

class const _Services()
    implements
        IDialogService,
        INotificationService,
        ILanguageService,
        ILanguageIdCodec {
  @override
  ILanguageIdCodec get languageIdCodec => this;

  @override
  LanguageId encodeLanguageId(String languageId) =>
      LanguageId(int.parse(languageId.substring(1)));

  @override
  String decodeLanguageId(LanguageId languageId) => 'l${languageId.value}';

  @override
  void requestRichLanguageFeatures(String languageId) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Configurations() implements ILanguageConfigurationService {
  final _configuration = ResolvedLanguageConfiguration(
    'l1',
    const .new(
      brackets: [
        (open: '{', close: '}'),
        (open: '[', close: ']'),
        (open: '(', close: ')'),
      ],
    ),
  );

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange => .none;

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _configuration;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The same work as in `brackets_and_guides.ts`: a text of functions in one
/// pair of brackets, of which 50 lines are looked at.
void main() {
  final support = _Support();
  tokenizationRegistry.register('l1', support);
  for (final lines in [100, 10000, 100000]) {
    _measure(lines, support);
  }
}

TextModel _create(String text, String languageId) => TextModel(
  source: createTextBufferFactory(text),
  languageId: languageId,
  creationOptions: const TextModelCreationOptions(
    tabSize: 2,
    indentSize: .tabSize,
    insertSpaces: true,
    detectIndentation: false,
    trimAutoWhitespace: true,
    defaultEol: .lf,
    isForSimpleWidget: false,
    largeFileOptimizations: true,
    bracketPairColorizationOptions: (
      enabled: false,
      independentColorPoolPerBracketType: false,
    ),
  ),
  undoRedoService: UndoRedoService(const _Services(), const _Services()),
  languageService: const _Services(),
  languageConfigurationService: _Configurations(),
);

void _measure(int lines, _Support support) {
  final text = [
    'namespace x {',
    for (var i = 0; i < lines - 10; i++) _block[i % 10],
    for (var i = 0; i < 8; i++) '  call(value);',
    '}',
  ].join('\n');
  final name = '$lines lines';
  final plain = _create(text, 'l2');
  final model = _create(text, 'l1')..tokenization.forceTokenization(lines);
  support.store.backgroundTokenizationFinished();

  int build(TextModel model, int i) {
    // New options make a new tree.
    model.updateOptions(tabSize: 2 + i % 2);
    return model.bracketPairs
        .findNextBracket(const Position(1, 1))!
        .range
        .startColumn;
  }

  measure('$name: make the tree without tokens, for each line', lines, (i) {
    keep(build(plain, i));
  });
  measure('$name: make the tree with tokens, for each line', lines, (i) {
    keep(build(model, i));
  });
  model.updateOptions(tabSize: 2);

  // Line 3 of a block, which is the same place for each size of the text
  final middle = lines ~/ 20 * 10 + 4;
  final first = math.max(1, middle - 25);
  final last = first + 49;
  final visible = Range(first, 1, last, model.getLineMaxColumn(last));
  final brackets = model.bracketPairs;
  final guides = model.guides;
  final position = Position(middle, 13);

  int readBrackets() {
    var count = 0;
    for (final bracket in brackets.getBracketsInRange(visible).toList()) {
      count += bracket.nestingLevel + bracket.range.startColumn;
    }
    return count;
  }

  // The last line is not counted: the port has guides there that upstream leaves
  // out, see port/notes/model.md.
  int readGuides() {
    final lines = guides.getLinesBracketGuides(
      first,
      last,
      position,
      const BracketGuideOptions(
        includeInactive: true,
        horizontalGuides: .enabledForActive,
        highlightActive: true,
      ),
    );
    var count = 0;
    for (var i = 0; i < lines.length - 1; i++) {
      count += lines[i].length;
    }
    return count;
  }

  for (final (action, isRead) in [
    ('type and delete a character', false),
    ('type, delete and read the brackets', true),
  ]) {
    measure('$name: $action', 20, (_) {
      for (var i = 0; i < 10; i++) {
        for (final (range, text) in [
          (Range(middle, 13, middle, 13), '('),
          (Range(middle, 13, middle, 14), ''),
        ]) {
          model.applyEdits([SingleEditOperation(range: range, text: text)]);
          if (isRead) {
            keep(readBrackets());
          }
        }
      }
    });
    keep(readBrackets());
  }
  measure('$name: the brackets of 50 lines', 1, (_) => keep(readBrackets()));
  measure('$name: the pairs of 50 lines', 1, (_) {
    keep(brackets.getBracketPairsInRange(visible).toList().length);
  });
  measure('$name: match a bracket', 1, (_) {
    keep(brackets.matchBracket(position)!.$1.startColumn);
  });
  measure('$name: the brackets around a position', 1, (_) {
    keep(brackets.findEnclosingBrackets(position)!.$1.startColumn);
  });
  measure('$name: the next and the last bracket', 2, (_) {
    keep(brackets.findNextBracket(position)!.range.startColumn);
    keep(brackets.findPrevBracket(position)!.range.startColumn);
  });
  measure('$name: the guides of the indentation of 50 lines', 1, (_) {
    keep(guides.getLinesIndentGuides(first, last).length);
  });
  measure('$name: the active guide of the indentation', 1, (_) {
    keep(guides.getActiveIndentGuide(middle, first, last).indent);
  });
  measure('$name: the guides of the brackets of 50 lines', 1, (_) {
    keep(readGuides());
  });

  final limited = BracketPairsTextModelPart(
    model,
    _Configurations(),
    maxLengthForTree: 0,
  );
  measure('$name: match a bracket without a tree, for each line', lines, (_) {
    keep(limited.matchBracket(const Position(1, 13))!.$2.startLineNumber);
  });
  measure('$name: the brackets around, without a tree', 1, (_) {
    keep(limited.findEnclosingBrackets(position)!.$1.startColumn);
  });

  model.updateOptions(
    bracketColorizationOptions: (
      enabled: true,
      independentColorPoolPerBracketType: false,
    ),
  );
  int readColorsOf(List<ModelDecoration> decorations) {
    var count = 0;
    for (final decoration in decorations) {
      count +=
          decoration.range.startColumn +
          decoration.options.inlineClassName!.length;
    }
    return count;
  }

  // As a view reads what it shows.
  int readColors() => readColorsOf(model.getDecorationsInRange(visible));
  // As a hover reads the line below it.
  int readColorsByLine() {
    var count = 0;
    for (var line = first; line <= last; line++) {
      count += readColorsOf(model.getLineDecorations(line));
    }
    return count;
  }

  keep(readColors() + readColorsByLine());
  measure('$name: the colors of the brackets of 50 lines', 1, (_) {
    keep(readColors());
  });
  measure('$name: the colors of the brackets of 50 lines, line by line', 1, (
    _,
  ) {
    keep(readColorsByLine());
  });

  check(
    name,
    [
      readColors(),
      readColorsByLine(),
      readBrackets(),
      readGuides(),
      brackets.getBracketPairsInRange(visible).toList().length,
      '${brackets.matchBracket(position)!.$2}',
      '${brackets.findEnclosingBrackets(position)!.$1}',
      '${limited.matchBracket(const Position(1, 13))!.$2}',
      '${limited.findEnclosingBrackets(position)!.$1}',
      guides.getLinesIndentGuides(first, last).reduce((a, b) => a + b),
      guides.getActiveIndentGuide(middle, first, last).startLineNumber,
    ].join(' '),
  );
}
