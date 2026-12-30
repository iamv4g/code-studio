import 'dart:math' as math;
import 'dart:typed_data';

import 'package:code_studio_parity/cursor_setup.dart';
import 'package:code_studio_parity/scenarios/indentation.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/cursor/cursor.dart';
import 'package:donaco/src/editor/common/cursor/cursor_delete_operations.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/languages/null_tokenize.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:donaco/src/editor/common/view_model_event_dispatcher.dart';

// The same as in `editor.ts`: a language, its tokens, and an editor without a
// screen, for the benchmarks of whole actions.

enum _State implements IState {
  code,
  comment;

  @override
  IState clone() => this;

  @override
  bool equals(IState other) => identical(this, other);
}

/// Gives each word, number, text and comment a token, and a line of more than
/// 20000 characters a single one, as VS Code.
class Tokenizer() implements ITokenizationSupport, IBackgroundTokenizer {
  /// Where the background says that it is done.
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
  IState getInitialState() => _State.code;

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
    final length = line.length;
    if (length > 20000) return nullTokenizeEncoded(LanguageId(1), state);
    var inComment = state == _State.comment;
    final tokens = <int>[];
    var last = -1;
    var i = 0;
    do {
      final start = i;
      final c = i < length ? line.codeUnitAt(i) : 32;
      final next = i + 1 < length ? line.codeUnitAt(i + 1) : 0;
      var type = 0;
      var color = 6;
      if (inComment || c == 47 && next == 42) {
        final end = line.indexOf('*/', math.min(length, inComment ? i : i + 2));
        inComment = end == -1;
        i = inComment ? length : end + 2;
        type = 1;
        color = 2;
      } else if (c == 47 && next == 47) {
        i = length;
        type = 1;
        color = 2;
      } else if (c == 34) {
        final end = line.indexOf('"', i + 1);
        i = end == -1 ? length : end + 1;
        type = 2;
        color = 3;
      } else if (_isLetter(c)) {
        do {
          i++;
        } while (i < length && _isLetter(line.codeUnitAt(i)));
        color = 4;
      } else if (c >= 48 && c <= 57) {
        do {
          i++;
        } while (i < length &&
            line.codeUnitAt(i) >= 48 &&
            line.codeUnitAt(i) <= 57);
        color = 5;
      } else if (c == 32) {
        do {
          i++;
        } while (i < length && line.codeUnitAt(i) == 32);
        color = 1;
      } else {
        i++;
      }
      final metadata =
          1 | type << 8 | kBalancedBracketsMask | color << 15 | 2 << 24;
      if (metadata != last) {
        tokens
          ..add(start)
          ..add(metadata);
        last = metadata;
      }
    } while (i < length);
    return EncodedTokenizationResult(
      Uint32List.fromList(tokens),
      const [],
      inComment ? _State.comment : _State.code,
    );
  }
}

bool _isLetter(int c) =>
    c >= 97 && c <= 122 || c >= 65 && c <= 90 || c == 95 || c > 127;

class const _Services()
    implements
        IDialogService,
        INotificationService,
        ILanguageService,
        ILanguageIdCodec {
  @override
  ILanguageIdCodec get languageIdCodec => this;

  @override
  LanguageId encodeLanguageId(String languageId) => LanguageId(1);

  @override
  String decodeLanguageId(LanguageId languageId) => 'code';

  @override
  void requestRichLanguageFeatures(String languageId) {}

  /// No text waits for a tokenizer here.
  @override
  bool hasRequestedRichLanguageFeatures(String languageId) => false;

  @override
  bool isRegisteredLanguageId(String languageId) => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The languages of all texts here, of which there is one.
const ILanguageService kCodeLanguages = _Services();

/// The brackets and the rules for the indentation are those of TypeScript.
class _Configurations() implements ILanguageConfigurationService {
  final _configuration = ResolvedLanguageConfiguration(
    'code',
    indentationLanguages[0],
  );

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange => .none;

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _configuration;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _configurations = _Configurations();

/// With what VS Code does when it opens a file: it guesses the indentation and
/// shows the colors of the brackets.
TextModel createCodeModel(ITextBufferFactory source) => TextModel(
  source: source,
  languageId: 'code',
  creationOptions: const TextModelCreationOptions(
    tabSize: 4,
    indentSize: .tabSize,
    insertSpaces: true,
    detectIndentation: true,
    trimAutoWhitespace: true,
    defaultEol: .lf,
    isForSimpleWidget: false,
    largeFileOptimizations: true,
    bracketPairColorizationOptions: (
      enabled: true,
      independentColorPoolPerBracketType: false,
    ),
  ),
  undoRedoService: UndoRedoService(const _Services(), const _Services()),
  languageService: const _Services(),
  languageConfigurationService: _configurations,
);

/// Reads what a view of 50 lines around [position] reads after a key: the line
/// of the cursor or [all] lines, the decorations with the colors of the
/// brackets, the partner of a bracket and the guides.
int readView(TextModel model, Position position, {bool all = false}) {
  final line = position.lineNumber;
  final first = math.max(1, line - 25);
  final last = math.min(model.lineCount, first + 49);
  model.tokenization.forceTokenization(last);
  var sum = 0;
  for (var i = all ? first : line; i <= (all ? last : line); i++) {
    final tokens = model.tokenization.getLineTokens(i);
    for (var j = 0; j < tokens.count; j++) {
      sum += tokens.getEndOffset(j) + tokens.getForeground(j).value;
    }
    sum += model.getLineContent(i).length;
  }
  for (final decoration in model.getDecorationsInRange(
    Range(first, 1, last, model.getLineMaxColumn(last)),
  )) {
    sum += decoration.range.startColumn;
  }
  sum += model.bracketPairs.matchBracket(position)?.$1.startColumn ?? 0;
  for (final guides in model.guides.getLinesIndentGuides(first, last)) {
    sum += guides;
  }
  return sum + model.guides.getActiveIndentGuide(line, first, last).indent;
}

/// As much of a view model as the cursors need, with the text as it is.
class Editor(final TextModel model) implements IViewModel {
  final config = CursorConfiguration(
    'code',
    model.options,
    computeOptions(const {}),
    _configurations,
  );
  late final cursors = CursorsController(
    model,
    model,
    IdentityCoordinatesConverter(model),
    config,
  )..hasFocus = true;
  ViewModelEventsCollector? _collector;

  this {
    model.registerViewModel(this);
  }

  void _collect(void Function(ViewModelEventsCollector events) callback) {
    if (_collector case final collector?) return callback(collector);
    callback(_collector = ViewModelEventsCollector());
    _collector = null;
  }

  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {}

  @override
  void emitFollowedChanges() {}

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) =>
      _collect((events) => cursors.onModelContentChanged(events, event));

  /// Shows the text at the cursor.
  int show() => readView(model, cursors.selections.first.position);

  void select(Selection selection) => _collect(
    (events) =>
        cursors.setSelections(events, kProgramSource, [selection], .explicit),
  );

  void type(String text) =>
      _collect((events) => cursors.type(events, text, kKeyboardSource));

  void paste(String text) => _collect(
    (events) => cursors.paste(
      events,
      text,
      kKeyboardSource,
      pasteOnNewLine: false,
      multicursorText: null,
      isBlock: false,
    ),
  );

  void deleteLeft() {
    final (
      :shouldPushStackElementBefore,
      :commands,
    ) = DeleteOperations(config, model).deleteLeft(
      cursors.prevEditOperationType,
      cursors.selections,
      cursors.autoClosedCharacters,
    );
    if (shouldPushStackElementBefore) model.pushStackElement();
    _collect((events) => cursors.executeCommands(events, commands, 'delete'));
    cursors.prevEditOperationType = .deletingLeft;
  }
}
