import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:collection/collection.dart' show IterableExtension, mergeSort;

import '../../../base/common/char_code.dart';
import '../../../base/common/errors.dart';
import '../../../base/common/event.dart';
import '../../../base/common/html_content.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/strings.dart';
import '../../../base/common/uri.dart';
import '../../../platform/undo_redo/common/undo_redo.dart';
import '../core/edit_operation.dart';
import '../core/edits/text_edit.dart';
import '../core/misc/indentation.dart' as indentation;
import '../core/misc/text_model_defaults.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../core/text_change.dart';
import '../core/word_helper.dart';
import '../encoded_token_attributes.dart';
import '../languages.dart';
import '../languages/language.dart';
import '../languages/language_configuration_registry.dart';
import '../model.dart';
import '../text_model_bracket_pairs.dart';
import '../text_model_edit_source.dart';
import '../text_model_events.dart';
import '../text_model_guides.dart';
import '../tokenization_text_model_part.dart';
import '../tokens/line_tokens.dart';
import '../view_model.dart';
import 'bracket_pairs_text_model_part/bracket_pairs_impl.dart';
import 'bracket_pairs_text_model_part/colorized_bracket_pairs_decoration_provider.dart';
import 'decoration_provider.dart';
import 'edit_stack.dart';
import 'guides_text_model_part.dart';
import 'indentation_guesser.dart';
import 'interval_tree.dart';
import 'mirror_text_model.dart';
import 'piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'text_model_search.dart';
import 'tokens/abstract_syntax_token_backend.dart';
import 'tokens/tokenization_font_decorations_provider.dart';
import 'tokens/tokenization_text_model_part.dart';

ITextBufferFactory createTextBufferFactory(String text) =>
    (PieceTreeTextBufferBuilder()..acceptChunk(text)).finish();

/// Reads the text of [stream], for example of a file.
///
/// An error of the stream ends the future.
///
/// Whoever decodes bytes for it has to take care of what `utf8.decoder` does
/// not do: the first chunk begins with U+FEFF if the file has a byte order
/// mark, which is lost otherwise when the file is saved, and an invalid byte
/// is U+FFFD, as with `Utf8Decoder(allowMalformed: true)`.
Future<ITextBufferFactory> createTextBufferFactoryFromStream(
  Stream<String> stream,
) async {
  final builder = PieceTreeTextBufferBuilder();
  await stream.forEach(builder.acceptChunk);
  return builder.finish();
}

ITextBufferFactory createTextBufferFactoryFromSnapshot(ITextSnapshot snapshot) {
  final builder = PieceTreeTextBufferBuilder();
  for (var chunk = snapshot.read(); chunk != null; chunk = snapshot.read()) {
    builder.acceptChunk(chunk);
  }
  return builder.finish();
}

const _kLimitFindCount = 999;
const _kLongLineBoundary = 10000;

const _kModelSyncLimit = 50 * 1024 * 1024; // 50 MB
const _kLargeFileSizeThreshold = 20 * 1024 * 1024; // 20 MB
const _kLargeFileLineCountThreshold = 300 * 1000; // 300K lines
const _kLargeFileHeapOperationThreshold = 256 * 1024 * 1024; // 256M characters

final kDefaultTextModelCreationOptions = TextModelCreationOptions(
  isForSimpleWidget: false,
  tabSize: kEditorModelDefaults.tabSize,
  indentSize: IndentSize(kEditorModelDefaults.indentSize),
  insertSpaces: kEditorModelDefaults.insertSpaces,
  detectIndentation: false,
  defaultEol: .lf,
  trimAutoWhitespace: kEditorModelDefaults.trimAutoWhitespace,
  largeFileOptimizations: kEditorModelDefaults.largeFileOptimizations,
  bracketPairColorizationOptions:
      kEditorModelDefaults.bracketPairColorizationOptions,
);

/// Returns the options of a model with the text of [buffer], whose indentation
/// is guessed if [options] want that.
TextModelResolvedOptions resolveTextModelOptions(
  ITextBuffer buffer,
  TextModelCreationOptions options,
) {
  var TextModelCreationOptions(:tabSize, :indentSize, :insertSpaces) = options;
  if (options.detectIndentation) {
    final guessed = guessIndentation(
      buffer,
      defaultTabSize: tabSize,
      defaultInsertSpaces: insertSpaces,
    );
    tabSize = guessed.tabSize;
    indentSize = .tabSize;
    insertSpaces = guessed.insertSpaces;
  }
  return TextModelResolvedOptions(
    tabSize: tabSize,
    indentSize: indentSize,
    insertSpaces: insertSpaces,
    trimAutoWhitespace: options.trimAutoWhitespace,
    defaultEol: options.defaultEol,
    bracketPairColorizationOptions: options.bracketPairColorizationOptions,
  );
}

/// Joins the small chunks of [_source].
class _TextModelSnapshot(final ITextSnapshot _source) implements ITextSnapshot {
  @override
  String? read() {
    final result = StringBuffer();
    while (result.length < 64 * 1024) {
      final chunk = _source.read();
      if (chunk == null) {
        return result.isEmpty ? null : result.toString();
      }
      result.write(chunk);
    }
    return result.toString();
  }
}

/// Somebody uses a text model that was disposed of.
class ModelDisposedError() extends BugIndicatingError {
  this : super('Model is disposed!');
}

/// The text of a file, with its history, its options and its language.
///
/// To follow an [ILanguageSelection] from the start, create the model with the
/// language that it has and call [setLanguageSelection].
class TextModel({
  required ITextBufferFactory source,
  required String languageId,
  required TextModelCreationOptions creationOptions,
  ResourceUri? uri,
  required final IUndoRedoService _undoRedoService,
  required final ILanguageService _languageService,
  required final ILanguageConfigurationService _languageConfigurationService,
}) extends Disposable implements ITextModel {
  this {
    this.uri = uri ?? ResourceUri.parse('inmemory://model/$_number');

    final lineCount = _buffer.lineCount;
    final length = _buffer.getValueLengthInRange(
      Range(1, 1, lineCount, _buffer.getLineLength(lineCount) + 1),
    );
    // !!! Make a decision in the constructor and permanently respect it !!!
    // If a model is too large at construction time, it will never get
    // tokenized, under no circumstances.
    final optimizes = creationOptions.largeFileOptimizations;
    isTooLargeForTokenization =
        optimizes &&
        (length > _kLargeFileSizeThreshold ||
            lineCount > _kLargeFileLineCountThreshold);
    isTooLargeForHeapOperation =
        optimizes && length > _kLargeFileHeapOperationThreshold;
    isTooLargeForSyncing = length > _kModelSyncLimit;

    _options = resolveTextModelOptions(_buffer, creationOptions);
    _tokenization = TokenizationTextModelPart(
      this,
      languageId,
      _attachedViews,
      _languageService.languageIdCodec,
      _languageConfigurationService,
      _bracketPairs,
    );
    _fontDecorations = TokenizationFontDecorationProvider(this, _tokenization);

    registerDisposable(_attachedViews);
    registerDisposable(_fontDecorations);
    registerDisposable(_onWillDispose);
    registerDisposable(_onDidChangeDecorations);
    registerDisposable(_onDidChangeOptions);
    registerDisposable(_onDidChangeAttached);
    registerDisposable(_onDidChangeLineHeight);
    registerDisposable(_onDidChangeFont);
    registerDisposable(_contentEmitter);
    registerDisposable(_languageSelectionListener);
    registerDisposable(_bracketPairs);
    registerDisposable(_guides);

    registerDisposable(
      _bracketPairs.onDidChange.listen((_) => _tellAboutComputedDecorations()),
    );
    registerDisposable(
      _fontDecorations.onDidChangeLineHeight.listen(
        (changes) => _tellAboutComputedDecorations(
          () => _fireOnDidChangeLineHeight(changes),
        ),
      ),
    );
    registerDisposable(
      _fontDecorations.onDidChangeFont.listen(
        (changes) =>
            _tellAboutComputedDecorations(() => _fireOnDidChangeFont(changes)),
      ),
    );

    _languageService.requestRichLanguageFeatures(languageId);
    registerDisposable(
      _languageConfigurationService.onDidChange.listen((event) {
        _bracketPairs.handleLanguageConfigurationServiceChange(event);
        _tokenization.handleLanguageConfigurationServiceChange(event);
      }),
    );
  }

  static int _lastNumber = 0;

  final int _number = ++_lastNumber;

  // region Events

  final _onWillDispose = Emitter<void>();
  @override
  Event<void> get onWillDispose => _onWillDispose.event;

  late final _onDidChangeDecorations = _DidChangeDecorationsEmitter(
    _tellWhatDecorationsAffect,
  );
  @override
  Event<ModelDecorationsChangedEvent> get onDidChangeDecorations =>
      _onDidChangeDecorations.event;

  @override
  Event<ModelLanguageChangedEvent> get onDidChangeLanguage =>
      _tokenization.onDidChangeLanguage;

  @override
  Event<ModelLanguageConfigurationChangedEvent>
  get onDidChangeLanguageConfiguration =>
      _tokenization.onDidChangeLanguageConfiguration;

  @override
  Event<ModelTokensChangedEvent> get onDidChangeTokens =>
      _tokenization.onDidChangeTokens;

  final _onDidChangeOptions = Emitter<ModelOptionsChangedEvent>();
  @override
  Event<ModelOptionsChangedEvent> get onDidChangeOptions =>
      _onDidChangeOptions.event;

  final _onDidChangeAttached = Emitter<void>();
  @override
  Event<void> get onDidChangeAttached => _onDidChangeAttached.event;

  final _onDidChangeLineHeight = Emitter<ModelLineHeightChangedEvent>();
  @override
  Event<ModelLineHeightChangedEvent> get onDidChangeLineHeight =>
      _onDidChangeLineHeight.event;

  final _onDidChangeFont = Emitter<ModelFontChangedEvent>();
  @override
  Event<ModelFontChangedEvent> get onDidChangeFont => _onDidChangeFont.event;

  final _contentEmitter = _DidChangeContentEmitter();
  @override
  Event<ModelContentChangedEvent> get onDidChangeContent =>
      _contentEmitter.event;

  // endregion

  @override
  String get id => '\$model$_number';

  @override
  final bool isForSimpleWidget = creationOptions.isForSimpleWidget;

  @override
  late final ResourceUri uri;

  int _attachedEditorCount = 0;
  ITextBuffer _buffer = source.create(creationOptions.defaultEol);
  late TextModelResolvedOptions _options;
  final _languageSelectionListener = MutableDisposable<IDisposable>();

  bool _isDisposed = false;

  /// The parts tell nobody of a change then.
  @override
  bool get isDisposing => _isDisposing;
  bool _isDisposing = false;
  int _versionId = 1;

  /// Unlike [_versionId], this can go down (via undo) or go to previous values
  /// (via redo).
  int _alternativeVersionId = 1;
  ResourceEditStackSnapshot? _initialUndoRedoSnapshot;

  @override
  late final bool isTooLargeForSyncing;
  @override
  late final bool isTooLargeForTokenization;
  @override
  late final bool isTooLargeForHeapOperation;

  late final EditStack _commandManager = EditStack(this, _undoRedoService);
  bool _isUndoing = false;
  bool _isRedoing = false;
  List<int>? _trimAutoWhitespaceLines;

  int _lastDecorationId = 0;

  static const _isWeb = bool.fromEnvironment('dart.library.js_interop');

  /// The decorations by their ids.
  ///
  /// Nothing goes through them all, so that they need no order; the trees have
  /// one. A map without an order takes less on the web, and more on the VM.
  final Map<String, IntervalNode> _decorations = _isWeb ? HashMap() : {};
  late _DecorationsTrees _decorationsTrees = _DecorationsTrees(this);
  int _deltaDecorationsCalls = 0;

  late final TokenizationTextModelPart _tokenization;
  @override
  ITokenizationTextModelPart get tokenization => _tokenization;

  final _attachedViews = AttachedViews();
  late final TokenizationFontDecorationProvider _fontDecorations;

  late final _bracketPairs = BracketPairsTextModelPart(
    this,
    _languageConfigurationService,
  );
  @override
  IBracketPairsTextModelPart get bracketPairs => _bracketPairs;

  late final _bracketDecorations = ColorizedBracketPairsDecorationProvider(
    this,
  );

  late final _guides = GuidesTextModelPart(this, _languageConfigurationService);
  @override
  IGuidesTextModelPart get guides => _guides;

  /// Each once. A list, because it is short and each key goes through it.
  final List<IViewModel> _viewModels = [];

  @override
  void dispose() {
    _isDisposing = true;
    _onWillDispose.fire(null);
    _tokenization.dispose();
    _isDisposed = true;
    super.dispose();
    _isDisposing = false;
    // Release the text, in case someone leaks a reference to the model.
    _buffer = createTextBufferFactory('').create(.lf);
  }

  bool get hasListeners =>
      _onWillDispose.hasListeners ||
      _onDidChangeDecorations.hasListeners ||
      _tokenization.hasListeners ||
      _onDidChangeOptions.hasListeners ||
      _onDidChangeAttached.hasListeners ||
      _onDidChangeLineHeight.hasListeners ||
      _onDidChangeFont.hasListeners ||
      _contentEmitter.hasListeners;

  void _assertNotDisposed() {
    if (_isDisposed) {
      throw ModelDisposedError();
    }
  }

  @override
  void registerViewModel(IViewModel viewModel) {
    if (!_viewModels.contains(viewModel)) {
      _viewModels.add(viewModel);
    }
  }

  @override
  void unregisterViewModel(IViewModel viewModel) =>
      _viewModels.remove(viewModel);

  @override
  bool equalsTextBuffer(ITextBuffer other) {
    _assertNotDisposed();
    return _buffer.equals(other);
  }

  @override
  ITextBuffer get textBuffer {
    _assertNotDisposed();
    return _buffer;
  }

  void _emitContentChangedEvent(
    List<ModelRawChange> rawChanges,
    ModelContentChangedEvent change, [
    List<Selection>? resultingSelection,
  ]) {
    if (_isDisposing) {
      // Do not confuse listeners by emitting any event after disposing
      return;
    }
    // First, as whoever hears of the others can ask for the guides.
    _guides.handleDidChangeContent(change);
    _tokenization.handleDidChangeContent(change);
    _bracketPairs.handleDidChangeContent(change);
    _fontDecorations.handleDidChangeContent(change);
    final event = InternalModelContentChangeEvent(
      ModelRawContentChangedEvent(
        changes: rawChanges,
        versionId: change.versionId,
        isUndoing: change.isUndoing,
        isRedoing: change.isRedoing,
      )..resultingSelection = resultingSelection,
      change,
    );
    _onDidChangeContentOrInjectedText(event, () => _contentEmitter.fire(event));
  }

  /// The changes that are being told, in their order.
  final Queue<_Announcement> _untold = Queue();

  void _onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event, [
    void Function()? tellOthers,
  ]) {
    final change = _Announcement(this, event, tellOthers);
    // First all follow, so that whoever hears of the change finds no view with the
    // old text.
    try {
      change.letFollow();
    } finally {
      // Who hears of it can change the text again. The others hear of this change
      // first then, and nobody hears of two in the wrong order.
      _untold.add(change);
      _tellAll();
    }
  }

  void _tellAll() {
    try {
      while (_untold.isNotEmpty) {
        final change = _untold.first..tellRest();
        // An edit in between can have told it to the end and taken it out already.
        _untold.remove(change);
      }
    } finally {
      // The application throws when an error is reported to it.
      if (_untold.isNotEmpty) {
        _tellAll();
      }
    }
  }

  @override
  void setValue(String newValue, {TextModelEditSource reason = .setValue}) {
    _assertNotDisposed();
    _setValueFromTextBuffer(createTextBufferFactory(newValue), reason);
  }

  @override
  void setValueFromSnapshot(
    ITextSnapshot snapshot, {
    TextModelEditSource reason = .setValue,
  }) {
    _assertNotDisposed();
    _setValueFromTextBuffer(
      createTextBufferFactoryFromSnapshot(snapshot),
      reason,
    );
  }

  void _setValueFromTextBuffer(
    ITextBufferFactory factory,
    TextModelEditSource reason,
  ) {
    final oldRange = fullModelRange;
    final oldLength = getValueLengthInRange(oldRange);

    _buffer = factory.create(_options.defaultEol);
    _increaseVersionId();

    _decorations.clear();
    _decorationsTrees = _DecorationsTrees(this);
    _marginDecorationsVersion++;
    _onDidChangeDecorations.overviewRulerVersion++;

    // Destroy the edit history and settings
    _commandManager.clear();
    _trimAutoWhitespaceLines = null;

    _emitContentChangedEvent(const [
      ModelRawFlush(),
    ], _replacedEverything(oldRange, oldLength, reason, isFlush: true));
  }

  ModelContentChangedEvent _replacedEverything(
    Range oldRange,
    int oldLength,
    TextModelEditSource reason, {
    bool isFlush = false,
    bool isEolChange = false,
  }) => ModelContentChangedEvent(
    changes: [
      ModelContentChange(
        range: oldRange,
        rangeOffset: 0,
        rangeLength: oldLength,
        text: getValue(),
      ),
    ],
    eol: _buffer.eol,
    isEolChange: isEolChange,
    versionId: _versionId,
    isUndoing: false,
    isRedoing: false,
    isFlush: isFlush,
    detailedReasons: [reason],
    detailedReasonsChangeLengths: const [1],
  );

  @override
  void setEol(EndOfLineSequence eol) {
    _assertNotDisposed();
    if (endOfLineSequence == eol) {
      // Nothing to do
      return;
    }

    final oldRange = fullModelRange;
    final oldLength = getValueLengthInRange(oldRange);

    _decorationsTrees.ensureRanges();
    _buffer.setEol(eol == .crlf ? '\r\n' : '\n');
    _increaseVersionId();
    _decorationsTrees.moveToRanges();

    _emitContentChangedEvent(const [
      ModelRawEolChanged(),
    ], _replacedEverything(oldRange, oldLength, .eolChange, isEolChange: true));
  }

  @override
  IAttachedView onBeforeAttached() {
    _attachedEditorCount++;
    if (_attachedEditorCount == 1) {
      _tokenization.handleDidChangeAttached();
      _onDidChangeAttached.fire(null);
    }
    return _attachedViews.attachView();
  }

  @override
  void onBeforeDetached(IAttachedView view) {
    _attachedEditorCount--;
    if (_attachedEditorCount == 0) {
      _tokenization.handleDidChangeAttached();
      _onDidChangeAttached.fire(null);
    }
    _attachedViews.detachView(view);
  }

  @override
  bool get isAttachedToEditor => _attachedEditorCount > 0;

  @override
  int get attachedEditorCount => _attachedEditorCount;

  @override
  bool get isDisposed => _isDisposed;

  @override
  bool isDominatedByLongLines() {
    _assertNotDisposed();
    if (isTooLargeForTokenization) {
      // Cannot word wrap huge files anyways, so it doesn't really matter
      return false;
    }
    var smallLineCharCount = 0;
    var longLineCharCount = 0;
    for (var line = 1, count = _buffer.lineCount; line <= count; line++) {
      final length = _buffer.getLineLength(line);
      if (length >= _kLongLineBoundary) {
        longLineCharCount += length;
      } else {
        smallLineCharCount += length;
      }
    }
    return longLineCharCount > smallLineCharCount;
  }

  // region Options

  @override
  TextModelResolvedOptions get options {
    _assertNotDisposed();
    return _options;
  }

  @override
  FormattingOptions get formattingOptions => FormattingOptions(
    tabSize: _options.indentSize,
    insertSpaces: _options.insertSpaces,
  );

  @override
  void updateOptions({
    int? tabSize,
    IndentSize? indentSize,
    bool? insertSpaces,
    bool? trimAutoWhitespace,
    BracketPairColorizationOptions? bracketColorizationOptions,
  }) {
    _assertNotDisposed();
    final newOptions = TextModelResolvedOptions(
      tabSize: tabSize ?? _options.tabSize,
      indentSize: indentSize ?? _options.originalIndentSize,
      insertSpaces: insertSpaces ?? _options.insertSpaces,
      defaultEol: _options.defaultEol,
      trimAutoWhitespace: trimAutoWhitespace ?? _options.trimAutoWhitespace,
      bracketPairColorizationOptions:
          bracketColorizationOptions ?? _options.bracketPairColorizationOptions,
    );
    if (_options == newOptions) {
      return;
    }
    final event = _options.createChangeEvent(newOptions);
    _options = newOptions;

    _bracketPairs.handleDidChangeOptions(event);
    _onDidChangeOptions.fire(event);
  }

  @override
  void detectIndentation({
    required bool defaultInsertSpaces,
    required int defaultTabSize,
  }) {
    _assertNotDisposed();
    final guessed = guessIndentation(
      _buffer,
      defaultTabSize: defaultTabSize,
      defaultInsertSpaces: defaultInsertSpaces,
    );
    updateOptions(
      insertSpaces: guessed.insertSpaces,
      tabSize: guessed.tabSize,
      indentSize: IndentSize(guessed.tabSize),
    );
  }

  @override
  String normalizeIndentation(String str) {
    _assertNotDisposed();
    return indentation.normalizeIndentation(
      str,
      _options.indentSize,
      insertSpaces: _options.insertSpaces,
    );
  }

  // endregion

  // region Reading

  @override
  int get versionId {
    _assertNotDisposed();
    return _versionId;
  }

  @override
  bool get mightContainRtl => _buffer.mightContainRtl;

  @override
  bool get mightContainUnusualLineTerminators =>
      _buffer.mightContainUnusualLineTerminators;

  @override
  void removeUnusualLineTerminators([List<Selection>? selections]) {
    final matches = findMatches(
      unusualLineTerminators.pattern,
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
      limitResultCount: 1 << 30,
    );
    _buffer.resetMightContainUnusualLineTerminators();
    pushEditOperations(selections, [
      for (final match in matches)
        SingleEditOperation(range: match.range, text: null),
    ], (_) => null);
  }

  @override
  bool get mightContainNonBasicAscii => _buffer.mightContainNonBasicAscii;

  @override
  int get alternativeVersionId {
    _assertNotDisposed();
    return _alternativeVersionId;
  }

  /// The state of the undo stack before the first edit, or null without one.
  ResourceEditStackSnapshot? get initialUndoRedoSnapshot {
    _assertNotDisposed();
    return _initialUndoRedoSnapshot;
  }

  @override
  int getOffsetAt(Position position) {
    _assertNotDisposed();
    final Position(:lineNumber, :column) = _clampPosition(position);
    return _buffer.getOffsetAt(lineNumber, column);
  }

  @override
  Position getPositionAt(int offset) {
    _assertNotDisposed();
    return _buffer.getPositionAt(offset.clamp(0, _buffer.length));
  }

  void _increaseVersionId() {
    _versionId++;
    _alternativeVersionId = _versionId;
  }

  void overwriteVersionId(int versionId) => _versionId = versionId;

  void overwriteAlternativeVersionId(int alternativeVersionId) =>
      _alternativeVersionId = alternativeVersionId;

  void overwriteInitialUndoRedoSnapshot(ResourceEditStackSnapshot? snapshot) =>
      _initialUndoRedoSnapshot = snapshot;

  void _assertFitsInMemory() {
    if (isTooLargeForHeapOperation) {
      throw BugIndicatingError('Operation would exceed heap memory limits');
    }
  }

  @override
  String getValue({
    EndOfLinePreference eol = .textDefined,
    bool preserveBom = false,
  }) {
    _assertNotDisposed();
    _assertFitsInMemory();
    final value = getValueInRange(fullModelRange, eol);
    return preserveBom ? _buffer.bom + value : value;
  }

  @override
  ITextSnapshot createSnapshot({bool preserveBom = false}) =>
      _TextModelSnapshot(_buffer.createSnapshot(preserveBom: preserveBom));

  @override
  int getValueLength({
    EndOfLinePreference eol = .textDefined,
    bool preserveBom = false,
  }) {
    _assertNotDisposed();
    final length = getValueLengthInRange(fullModelRange, eol);
    return preserveBom ? _buffer.bom.length + length : length;
  }

  @override
  String getValueInRange(
    Range range, [
    EndOfLinePreference eol = .textDefined,
  ]) {
    _assertNotDisposed();
    return _buffer.getValueInRange(validateRange(range), eol);
  }

  @override
  int getValueLengthInRange(
    Range range, [
    EndOfLinePreference eol = .textDefined,
  ]) {
    _assertNotDisposed();
    return _buffer.getValueLengthInRange(validateRange(range), eol);
  }

  @override
  int getCharacterCountInRange(
    Range range, [
    EndOfLinePreference eol = .textDefined,
  ]) {
    _assertNotDisposed();
    return _buffer.getCharacterCountInRange(validateRange(range), eol);
  }

  @override
  int get lineCount {
    _assertNotDisposed();
    return _buffer.lineCount;
  }

  void _assertLineNumber(int lineNumber) {
    _assertNotDisposed();
    if (lineNumber < 1 || lineNumber > _buffer.lineCount) {
      throw BugIndicatingError('Illegal value for lineNumber');
    }
  }

  @override
  String getLineContent(int lineNumber) {
    _assertLineNumber(lineNumber);
    return _buffer.getLineContent(lineNumber);
  }

  @override
  int getLineLength(int lineNumber) {
    _assertLineNumber(lineNumber);
    return _buffer.getLineLength(lineNumber);
  }

  @override
  List<String> getLinesContent() {
    _assertNotDisposed();
    _assertFitsInMemory();
    return _buffer.getLinesContent();
  }

  @override
  String get eol {
    _assertNotDisposed();
    return _buffer.eol;
  }

  @override
  EndOfLineSequence get endOfLineSequence => eol == '\n' ? .lf : .crlf;

  @override
  int getLineMinColumn(int lineNumber) {
    _assertNotDisposed();
    return 1;
  }

  @override
  int getLineMaxColumn(int lineNumber) => getLineLength(lineNumber) + 1;

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    _assertLineNumber(lineNumber);
    return _buffer.getLineFirstNonWhitespaceColumn(lineNumber);
  }

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) {
    _assertLineNumber(lineNumber);
    return _buffer.getLineLastNonWhitespaceColumn(lineNumber);
  }

  /// Whether [column] is behind the first half of a surrogate pair.
  bool _isAfterHighSurrogate(int lineNumber, int column) =>
      column > 1 &&
      isHighSurrogate(_buffer.getLineCharCode(lineNumber, column - 2));

  /// As [_isAfterHighSurrogate], but false for a lone half at the end of the
  /// line. The [column] has to be in the text, so that the length of the line is
  /// asked for only where it matters.
  bool _isInSurrogatePair(int lineNumber, int column) =>
      _isAfterHighSurrogate(lineNumber, column) &&
      column <= _buffer.getLineLength(lineNumber);

  bool _isInText(int lineNumber, int column) =>
      lineNumber >= 1 &&
      column >= 1 &&
      lineNumber <= _buffer.lineCount &&
      (column == 1 || column <= getLineMaxColumn(lineNumber));

  /// Moves [position] into the text, but not out of a surrogate pair.
  Position _clampPosition(Position position) {
    final Position(:lineNumber, :column) = position;
    if (_isInText(lineNumber, column)) {
      return position;
    }
    if (lineNumber < 1) {
      return const Position(1, 1);
    }
    final lineCount = _buffer.lineCount;
    if (lineNumber > lineCount) {
      return Position(lineCount, getLineMaxColumn(lineCount));
    }
    return Position(lineNumber, column.clamp(1, getLineMaxColumn(lineNumber)));
  }

  @override
  Position validatePosition(Position position) {
    _assertNotDisposed();
    final Position(:lineNumber, :column) = position;
    if (lineNumber < 1 || lineNumber > _buffer.lineCount) {
      return _clampPosition(position);
    }
    // If the position would end up in the middle of a high-low surrogate pair,
    // we move it to before the pair
    final validColumn = _buffer.validateColumn(lineNumber, column);
    return validColumn == column ? position : Position(lineNumber, validColumn);
  }

  @override
  bool isValidRange(Range range) {
    _assertNotDisposed();
    return range.endLineNumber >= 1 &&
        range.endLineNumber <= _buffer.lineCount &&
        _buffer.validateColumn(range.endLineNumber, range.endColumn) ==
            range.endColumn &&
        // The start of a range is not behind its end.
        (range.startLineNumber == range.endLineNumber
            ? range.startColumn >= 1
            : _isInText(range.startLineNumber, range.startColumn)) &&
        !_isAfterHighSurrogate(range.startLineNumber, range.startColumn);
  }

  @override
  Range validateRange(Range range) {
    _assertNotDisposed();
    // Avoid object allocation and cover most likely case
    if (range is! Selection && isValidRange(range)) {
      return range;
    }

    final start = _clampPosition(range.startPosition);
    final end = _clampPosition(range.endPosition);
    if (_isAfterHighSurrogate(start.lineNumber, start.column) && start == end) {
      // Do not expand a collapsed range, simply move it to a valid location
      return Range.fromPositions(Position(start.lineNumber, start.column - 1));
    }
    // Expand the range at the ends that are inside of a surrogate pair
    return Range(
      start.lineNumber,
      _isAfterHighSurrogate(start.lineNumber, start.column)
          ? start.column - 1
          : start.column,
      end.lineNumber,
      _isInSurrogatePair(end.lineNumber, end.column)
          ? end.column + 1
          : end.column,
    );
  }

  @override
  Position modifyPosition(Position position, int offset) {
    _assertNotDisposed();
    return getPositionAt(getOffsetAt(position) + offset);
  }

  @override
  Range get fullModelRange {
    final lineCount = this.lineCount;
    return Range(1, 1, lineCount, getLineMaxColumn(lineCount));
  }

  @override
  List<FindMatch> findMatches(
    String searchString, {
    List<Range>? searchScope,
    required bool isRegex,
    required bool matchCase,
    required String? wordSeparators,
    required bool captureMatches,
    int? limitResultCount,
  }) {
    _assertNotDisposed();
    final limit = limitResultCount ?? _kLimitFindCount;
    final searchParams = SearchParams(
      searchString,
      isRegex: isRegex,
      matchCase: matchCase,
      wordSeparators: wordSeparators,
    );

    final List<FindMatch> Function(Range) find;
    if (!isRegex && !searchString.contains('\n')) {
      final searchData = searchParams.parseSearchRequest();
      if (searchData == null) {
        return [];
      }
      find = (range) => _buffer.findMatchesLineByLine(
        range,
        searchData,
        captureMatches: captureMatches,
        limitResultCount: limit,
      );
    } else {
      find = (range) => TextModelSearch(this).findMatches(
        searchParams,
        range,
        captureMatches: captureMatches,
        limitResultCount: limit,
      );
    }
    return switch (_joinRanges(searchScope ?? [fullModelRange])) {
      // The usual case, without a copy of all matches
      [final range] => find(range),
      final ranges => [for (final range in ranges) ...find(range)],
    };
  }

  /// Returns [ranges] in the order of the text, those that intersect as one.
  List<Range> _joinRanges(List<Range> ranges) {
    final sorted = ranges.map(validateRange).toList();
    mergeSort(
      sorted,
      compare: (a, b) => switch (a.startLineNumber - b.startLineNumber) {
        0 => a.startColumn - b.startColumn,
        final difference => difference,
      },
    );
    final result = <Range>[];
    for (final range in sorted) {
      if (result.isNotEmpty && result.last.isIntersecting(range)) {
        result.last = result.last.plusRange(range);
      } else {
        result.add(range);
      }
    }
    return result;
  }

  @override
  FindMatch? findNextMatch(
    String searchString,
    Position searchStart, {
    required bool isRegex,
    required bool matchCase,
    required String? wordSeparators,
    required bool captureMatches,
  }) {
    _assertNotDisposed();
    final start = validatePosition(searchStart);
    final searchParams = SearchParams(
      searchString,
      isRegex: isRegex,
      matchCase: matchCase,
      wordSeparators: wordSeparators,
    );
    if (isRegex || searchString.contains('\n')) {
      return TextModelSearch(this)
          .findNextMatch(searchParams, start, captureMatches: captureMatches);
    }

    final searchData = searchParams.parseSearchRequest();
    if (searchData == null) {
      return null;
    }
    FindMatch? findFirst(Range range) => _buffer
        .findMatchesLineByLine(
          range,
          searchData,
          captureMatches: captureMatches,
          limitResultCount: 1,
        )
        .firstOrNull;
    return findFirst(Range.fromPositions(start, fullModelRange.endPosition)) ??
        findFirst(
          Range(1, 1, start.lineNumber, getLineMaxColumn(start.lineNumber)),
        );
  }

  @override
  FindMatch? findPreviousMatch(
    String searchString,
    Position searchStart, {
    required bool isRegex,
    required bool matchCase,
    required String? wordSeparators,
    required bool captureMatches,
  }) {
    _assertNotDisposed();
    return TextModelSearch(this).findPreviousMatch(
      SearchParams(
        searchString,
        isRegex: isRegex,
        matchCase: matchCase,
        wordSeparators: wordSeparators,
      ),
      validatePosition(searchStart),
      captureMatches: captureMatches,
    );
  }

  // endregion

  // region Editing

  @override
  void pushStackElement() => _commandManager.pushStackElement();

  @override
  void popStackElement() => _commandManager.popStackElement();

  /// Runs [body], and only then tells the listeners what it changed.
  T _deferEvents<T>(T Function() body) {
    _onDidChangeDecorations.beginDeferredEmit();
    _contentEmitter.beginDeferredEmit();
    try {
      return body();
    } finally {
      try {
        _contentEmitter.endDeferredEmit();
      } finally {
        _onDidChangeDecorations.endDeferredEmit();
      }
    }
  }

  void _keepInitialUndoRedoSnapshot() =>
      _initialUndoRedoSnapshot ??= _undoRedoService.createSnapshot(uri);

  @override
  void pushEol(EndOfLineSequence eol) {
    if (endOfLineSequence == eol) {
      return;
    }
    _deferEvents(() {
      _keepInitialUndoRedoSnapshot();
      _commandManager.pushEol(eol);
    });
  }

  ValidAnnotatedEditOperation _validateEditOperation(
    SingleEditOperation operation,
  ) {
    if (operation is ValidAnnotatedEditOperation) {
      return operation;
    }
    final range = validateRange(operation.range);

    // Normalize edit when replacement text ends with lone CR
    // and the range ends right before a CRLF in the buffer.
    // We strip the trailing CR from the replacement text.
    var text = operation.text;
    if (text != null &&
        text.endsWith('\r') &&
        eol == '\r\n' &&
        range.endColumn == getLineMaxColumn(range.endLineNumber)) {
      text = text.substring(0, text.length - 1);
    }

    return ValidAnnotatedEditOperation(
      identifier: operation.identifier,
      range: range,
      text: text,
      forceMoveMarkers: operation.forceMoveMarkers ?? false,
      isAutoWhitespaceEdit: operation.isAutoWhitespaceEdit,
      isTracked: operation.isTracked,
    );
  }

  @override
  void edit(TextEdit edit, {TextModelEditSource? reason}) => pushEditOperations(
    null,
    [
      for (final replacement in edit.replacements)
        SingleEditOperation(range: replacement.range, text: replacement.text),
    ],
    null,
    reason: reason,
  );

  @override
  List<Selection>? pushEditOperations(
    List<Selection>? beforeCursorState,
    List<SingleEditOperation> editOperations,
    CursorStateComputer? cursorStateComputer, {
    UndoRedoGroup? group,
    TextModelEditSource? reason,
  }) => _deferEvents(() {
    final operations = [
      for (final operation in editOperations) _validateEditOperation(operation),
    ];
    if (_trimAutoWhitespaceLines case final lines?
        when _options.trimAutoWhitespace) {
      operations.addAll(_trimEdits(lines, beforeCursorState, [...operations]));
      _trimAutoWhitespaceLines = null;
    }
    _keepInitialUndoRedoSnapshot();
    return _commandManager.pushEditOperation(
      beforeCursorState,
      operations,
      cursorStateComputer,
      group: group,
      reason: reason,
    );
  });

  /// Returns edits that empty those of [lines] where that is safe, because it
  /// has no conflict with [edits].
  Iterable<ValidAnnotatedEditOperation> _trimEdits(
    List<int> lines,
    List<Selection>? cursors,
    List<ValidAnnotatedEditOperation> edits,
  ) sync* {
    // Sometimes, auto-formatters change ranges automatically which can cause
    // undesired auto whitespace trimming near the cursor.
    // We'll use the following heuristic: if the edits occur near the cursor,
    // then it's ok to trim auto whitespace
    final areNearCursors =
        cursors == null ||
        cursors.every(
          (cursor) => edits.any(
            (edit) =>
                edit.range.startLineNumber <= cursor.endLineNumber &&
                cursor.startLineNumber <= edit.range.endLineNumber,
          ),
        );
    if (!areNearCursors) {
      return;
    }
    for (final line in lines) {
      final maxColumn = getLineMaxColumn(line);
      if (edits.every((edit) => _leavesLine(edit, line, maxColumn))) {
        yield ValidAnnotatedEditOperation(
          identifier: null,
          range: Range(line, 1, line, maxColumn),
          text: null,
          forceMoveMarkers: false,
          isAutoWhitespaceEdit: false,
          isTracked: false,
        );
      }
    }
  }

  /// Whether [edit] is outside of [line], or only inserts lines around it.
  static bool _leavesLine(
    ValidAnnotatedEditOperation edit,
    int line,
    int maxColumn,
  ) {
    final range = edit.range;
    if (line < range.startLineNumber || line > range.endLineNumber) {
      return true;
    }
    final text = edit.text ?? '';
    return range.isEmpty &&
        (range.startColumn == maxColumn && text.startsWith('\n') ||
            range.startColumn == 1 && text.endsWith('\n'));
  }

  @override
  void applyUndo(
    List<TextChange> changes,
    EndOfLineSequence eol,
    int resultingAlternativeVersionId,
    List<Selection>? resultingSelection, {
    required int fromAlternativeVersionId,
  }) => _applyUndoRedoEdits(
    [
      for (final change in changes)
        SingleEditOperation(
          range: _rangeOf(change.newPosition, change.newEnd),
          text: change.oldText,
        ),
    ],
    eol,
    resultingAlternativeVersionId,
    resultingSelection,
    fromAlternativeVersionId: fromAlternativeVersionId,
    isUndoing: true,
  );

  @override
  void applyRedo(
    List<TextChange> changes,
    EndOfLineSequence eol,
    int resultingAlternativeVersionId,
    List<Selection>? resultingSelection, {
    required int fromAlternativeVersionId,
  }) => _applyUndoRedoEdits(
    [
      for (final change in changes)
        SingleEditOperation(
          range: _rangeOf(change.oldPosition, change.oldEnd),
          text: change.newText,
        ),
    ],
    eol,
    resultingAlternativeVersionId,
    resultingSelection,
    fromAlternativeVersionId: fromAlternativeVersionId,
    isUndoing: false,
  );

  Range _rangeOf(int start, int end) =>
      Range.fromPositions(getPositionAt(start), getPositionAt(end));

  void _applyUndoRedoEdits(
    List<SingleEditOperation> edits,
    EndOfLineSequence eol,
    int resultingAlternativeVersionId,
    List<Selection>? resultingSelection, {
    required int fromAlternativeVersionId,
    required bool isUndoing,
  }) => _deferEvents(() {
    _isUndoing = isUndoing;
    _isRedoing = !isUndoing;
    final versionId = _versionId;
    // An edit can be under way that the step does not know yet.
    final hadChanges =
        fromAlternativeVersionId == _alternativeVersionId &&
        fromAlternativeVersionId != resultingAlternativeVersionId;
    try {
      _doApplyEdits(
        [for (final edit in edits) _validateEditOperation(edit)],
        .applyEdits,
        computeUndoEdits: false,
        resultingSelection: resultingSelection,
      );
      if (hadChanges &&
          !_isDisposing &&
          _versionId == versionId &&
          eol == endOfLineSequence &&
          resultingSelection != null &&
          resultingSelection.isNotEmpty) {
        _onDidChangeContentOrInjectedText(
          ModelSelectionsRestoredEvent(
            resultingSelection,
            isUndoing: isUndoing,
          ),
        );
      }
      if (_isDisposed) {
        return; // By who heard of a cursor that has moved.
      }
      setEol(eol);
      _alternativeVersionId = resultingAlternativeVersionId;
    } finally {
      _isUndoing = false;
      _isRedoing = false;
    }
  });

  @override
  List<ValidEditOperation>? applyEdits(
    List<SingleEditOperation> operations, {
    bool computeUndoEdits = false,
    TextModelEditSource? reason,
  }) => _deferEvents(
    () => _doApplyEdits(
      [for (final operation in operations) _validateEditOperation(operation)],
      reason ?? .applyEdits,
      computeUndoEdits: computeUndoEdits,
    ),
  );

  List<ValidEditOperation>? _doApplyEdits(
    List<ValidAnnotatedEditOperation> operations,
    TextModelEditSource reason, {
    required bool computeUndoEdits,
    List<Selection>? resultingSelection,
  }) {
    final oldLineCount = _buffer.lineCount;
    final result = _buffer.applyEdits(
      operations,
      recordTrimAutoWhitespace: _options.trimAutoWhitespace,
      computeUndoEdits: computeUndoEdits,
    );
    _trimAutoWhitespaceLines = result.trimAutoWhitespaceLineNumbers;

    final changes = result.changes;
    if (changes.isNotEmpty) {
      // The listeners read the decorations, so that these have to be right
      // before the first event.
      changes.forEach(_decorationsTrees.acceptChange);
      if (changes.any(
        (it) => it.range.spansMultipleLines || it.lines.eolCount > 0,
      )) {
        _onDidChangeDecorations.overviewRulerVersion++;
        if (hasMarginDecorations) {
          _marginDecorationsVersion++;
        }
      }

      _increaseVersionId();
      _onDidChangeDecorations.fire();
      _emitContentChangedEvent(
        _rawChanges(changes, oldLineCount),
        ModelContentChangedEvent(
          changes: changes,
          eol: _buffer.eol,
          isEolChange: false,
          versionId: _versionId,
          isUndoing: _isUndoing,
          isRedoing: _isRedoing,
          isFlush: false,
          detailedReasons: [reason],
          detailedReasonsChangeLengths: [changes.length],
        ),
        resultingSelection,
      );
    }
    return result.reverseEdits;
  }

  /// Returns which lines [changes] have changed, deleted and inserted.
  List<ModelRawChange> _rawChanges(
    List<InternalModelContentChange> changes,
    int oldLineCount,
  ) {
    final newLineCount = _buffer.lineCount;
    final result = <ModelRawChange>[];
    var lineCount = oldLineCount;
    for (final InternalModelContentChange(:range, :lines) in changes) {
      final Range(:startLineNumber, :endLineNumber) = range;
      final deleted = endLineNumber - startLineNumber;
      final inserted = lines.eolCount;
      final edited = math.min(deleted, inserted);
      lineCount += inserted - deleted;
      // From a line before the edits to the same line after them
      final toPostEdit = newLineCount - lineCount;

      for (
        var line = startLineNumber + edited;
        line >= startLineNumber;
        line--
      ) {
        result.add(
          ModelRawLineChanged(
            lineNumber: line,
            lineNumberPostEdit: line + toPostEdit,
          ),
        );
      }
      final lastEdited = startLineNumber + edited;
      if (edited < deleted) {
        result.add(
          ModelRawLinesDeleted(
            fromLineNumber: lastEdited + 1,
            toLineNumber: endLineNumber,
            lastUntouchedLinePostEdit: lastEdited + toPostEdit,
          ),
        );
      }
      if (edited < inserted) {
        result.add(
          ModelRawLinesInserted(
            fromLineNumber: lastEdited + 1,
            fromLineNumberPostEdit: lastEdited + 1 + toPostEdit,
            count: inserted - edited,
          ),
        );
      }
    }
    return result;
  }

  @override
  FutureOr<void> undo() => _undoRedoService.undo(uri);

  @override
  bool get canUndo => _undoRedoService.canUndo(uri);

  @override
  FutureOr<void> redo() => _undoRedoService.redo(uri);

  @override
  bool get canRedo => _undoRedoService.canRedo(uri);

  // endregion

  // region Decorations

  /// Fires what comes before [onDidChangeDecorations].
  void _tellWhatDecorationsAffect(
    Set<int> injectedTextLines,
    Iterable<LineHeightChangingDecoration> lineHeights,
    Iterable<LineFontChangingDecoration> fonts,
  ) {
    if (injectedTextLines.isNotEmpty) {
      _onDidChangeContentOrInjectedText(
        ModelInjectedTextChangedEvent([
          for (final line in injectedTextLines)
            ModelRawLineChanged(lineNumber: line, lineNumberPostEdit: line),
        ]),
      );
    }
    _fireOnDidChangeLineHeight(lineHeights);
    _fireOnDidChangeFont(fonts);
  }

  void _fireOnDidChangeLineHeight(
    Iterable<LineHeightChangingDecoration> changes,
  ) {
    if (changes.isEmpty) {
      return;
    }
    _onDidChangeLineHeight.fire(
      ModelLineHeightChangedEvent([
        for (final change in changes)
          ModelLineHeightChanged(
            ownerId: change.ownerId,
            decorationId: change.decorationId,
            lineNumber: change.lineNumber,
            lineHeightMultiplier: change.lineHeight,
          ),
      ]),
    );
  }

  void _fireOnDidChangeFont(Iterable<LineFontChangingDecoration> changes) {
    if (changes.isEmpty) {
      return;
    }
    _onDidChangeFont.fire(
      ModelFontChangedEvent([
        for (final change in changes)
          ModelFontChanged(
            ownerId: change.ownerId,
            lineNumber: change.lineNumber,
          ),
      ]),
    );
  }

  /// The colors of brackets and the fonts of tokens are decorations that no
  /// tree has.
  void _tellAboutComputedDecorations([void Function()? fire]) {
    _onDidChangeDecorations
      ..beginDeferredEmit()
      ..fire();
    fire?.call();
    _onDidChangeDecorations.endDeferredEmit();
  }

  @override
  T? changeDecorations<T>(
    T Function(IModelDecorationsChangeAccessor changeAccessor) callback, {
    int ownerId = 0,
  }) {
    _assertNotDisposed();
    final accessor = _DecorationsChangeAccessor(this, ownerId);
    _onDidChangeDecorations.beginDeferredEmit();
    try {
      return callback(accessor);
    } catch (error, stackTrace) {
      onUnexpectedError(error, stackTrace);
      return null;
    } finally {
      accessor._isValid = false;
      _onDidChangeDecorations.endDeferredEmit();
    }
  }

  @override
  List<String> deltaDecorations(
    List<String> oldDecorations,
    List<ModelDeltaDecoration> newDecorations, {
    int ownerId = 0,
  }) {
    _assertNotDisposed();
    if (oldDecorations.isEmpty && newDecorations.isEmpty) {
      // Nothing to do
      return [];
    }
    _deltaDecorationsCalls++;
    try {
      if (_deltaDecorationsCalls > 1) {
        onUnexpectedError(
          BugIndicatingError(
            'Invoking deltaDecorations recursively could lead to leaking '
            'decorations.',
          ),
          StackTrace.current,
        );
      }
      return _deltaDecorations(ownerId, oldDecorations, newDecorations);
    } finally {
      _deltaDecorationsCalls--;
    }
  }

  /// Gives the nodes of [oldIds] to [newDecorations] as far as they go, makes
  /// the missing ones, and deletes those that are left over.
  List<String> _deltaDecorations(
    int ownerId,
    List<String> oldIds,
    List<ModelDeltaDecoration> newDecorations,
  ) {
    var nextOldId = 0;
    IntervalNode? takeOldNode() {
      while (nextOldId < oldIds.length) {
        final node = _decorations[oldIds[nextOldId++]];
        if (node != null) {
          if (node.options._affectsLines) {
            _recordAffected(
              ownerId,
              node,
              _decorationsTrees.rangeOf(node),
              null,
            );
          }
          _decorationsTrees.delete(node);
          _onDidChangeDecorations.checkAffectedAndFire(node.options);
          return node;
        }
      }
      return null;
    }

    _onDidChangeDecorations.beginDeferredEmit();
    _decorationsTrees.beginChanges(
      leaving: oldIds.length,
      coming: newDecorations.length,
      of: _decorations.length,
    );
    try {
      final result = <String>[];
      for (final ModelDeltaDecoration(:range, :options) in newDecorations) {
        final node = (takeOldNode() ?? _createNode())..ownerId = ownerId;
        _place(node, range, options);
        _onDidChangeDecorations.checkAffectedAndFire(options);
        _recordAffected(ownerId, node, node.range!, options.lineHeight);
        result.add(node.id);
      }
      for (var node = takeOldNode(); node != null; node = takeOldNode()) {
        _decorations.remove(node.id);
      }
      return result;
    } finally {
      _decorationsTrees.endChanges();
      _onDidChangeDecorations.endDeferredEmit();
    }
  }

  /// A decoration with a new id, which is in no tree yet.
  IntervalNode _createNode() {
    final id = '${singleLetterHash(_number)};${++_lastDecorationId}';
    return _decorations[id] = IntervalNode(id, 0, 0);
  }

  /// Inserts [node], which is in no tree, at [range].
  void _place(IntervalNode node, Range range, ModelDecorationOptions options) {
    final validRange = _clampRange(range);
    final Range(:startLineNumber, :startColumn, :endLineNumber, :endColumn) =
        validRange;
    final start = _buffer.getOffsetAt(startLineNumber, startColumn);
    node
      ..reset(
        start,
        startLineNumber == endLineNumber
            ? start + endColumn - startColumn
            : _buffer.getOffsetAt(endLineNumber, endColumn),
        versionId: _versionId,
        range: validRange,
      )
      ..options = options;
    _decorationsTrees.insert(node);
  }

  /// Notes the lines on which the view changes when [node] comes to or goes
  /// from [range]. For its options before a change, give [oldOptions] too.
  void _recordAffected(
    int ownerId,
    IntervalNode node,
    Range range,
    double? newLineHeight, [
    ModelDecorationOptions? oldOptions,
  ]) {
    final options = node.options;
    if (options.after != null || oldOptions?.after != null) {
      _onDidChangeDecorations.injectedTextLines.add(range.endLineNumber);
    }
    if (options.before != null || oldOptions?.before != null) {
      _onDidChangeDecorations.injectedTextLines.add(range.startLineNumber);
    }
    if (options.lineHeight != null || oldOptions?.lineHeight != null) {
      _onDidChangeDecorations.recordLineHeight(
        LineHeightChangingDecoration(
          ownerId: ownerId,
          decorationId: node.id,
          lineNumber: range.startLineNumber,
          lineHeight: newLineHeight,
        ),
      );
    }
    if (options.affectsFont || (oldOptions?.affectsFont ?? false)) {
      _onDidChangeDecorations.recordFont(
        LineFontChangingDecoration(
          ownerId: ownerId,
          decorationId: node.id,
          lineNumber: range.startLineNumber,
        ),
      );
    }
  }

  void _changeDecoration(int ownerId, String id, Range range) {
    final node = _decorations[id];
    if (node == null) {
      return;
    }
    final options = node.options;
    if (options._affectsLines) {
      _recordAffected(ownerId, node, _decorationsTrees.rangeOf(node), null);
    }
    _decorationsTrees.delete(node);
    _place(node, range, options);
    _onDidChangeDecorations.checkAffectedAndFire(options);
    _recordAffected(ownerId, node, node.range!, options.lineHeight);
  }

  void _changeDecorationOptions(
    int ownerId,
    String id,
    ModelDecorationOptions options,
  ) {
    final node = _decorations[id];
    if (node == null) {
      return;
    }
    final oldOptions = node.options;
    _onDidChangeDecorations
      ..checkAffectedAndFire(oldOptions)
      ..checkAffectedAndFire(options);

    if (oldOptions._isInOverviewRuler != options._isInOverviewRuler ||
        oldOptions._injectsText != options._injectsText) {
      final range = _decorationsTrees.rangeOf(node);
      _decorationsTrees.delete(node);
      // Its offsets are still relative to the nodes that were above it, but
      // `insert` takes them from the start of the text. Upstream forgets this,
      // and the decoration jumps.
      node
        ..reset(
          node.cachedAbsoluteStart,
          node.cachedAbsoluteEnd,
          versionId: _versionId,
          range: range,
        )
        ..options = options;
      _decorationsTrees.insert(node);
    } else {
      _decorationsTrees.countInMargin(node, -1);
      node.options = options;
      _decorationsTrees.countInMargin(node, 1);
    }
    if (oldOptions._affectsLines || options._affectsLines) {
      _recordAffected(
        ownerId,
        node,
        _decorationsTrees.rangeOf(node),
        options.lineHeight,
        oldOptions,
      );
    }
  }

  /// As [validateRange], but may leave [range] in a surrogate pair.
  Range _clampRange(Range range) {
    final Range(:startLineNumber, :startColumn, :endLineNumber, :endColumn) =
        range;
    if (_isInText(endLineNumber, endColumn) &&
        // The start of a range is not behind its end.
        (startLineNumber == endLineNumber
            ? startColumn >= 1
            : _isInText(startLineNumber, startColumn))) {
      return range is Selection
          ? Range(startLineNumber, startColumn, endLineNumber, endColumn)
          : range;
    }
    return Range.fromPositions(
      _clampPosition(range.startPosition),
      _clampPosition(range.endPosition),
    );
  }

  @override
  Range? getTrackedRange(String id) => getDecorationRange(id);

  @override
  String? setTrackedRange(
    String? id,
    Range? newRange,
    TrackedRangeStickiness newStickiness,
  ) {
    var node = _decorations[id];
    if (node != null) {
      _decorationsTrees.delete(node);
      if (newRange == null) {
        _decorations.remove(id);
      }
    }
    if (newRange == null) {
      return null;
    }
    // Nobody hears of a tracked range, so that it does not need the way of
    // [deltaDecorations]. Each key makes one.
    node ??= _createNode();
    _place(node, newRange, _kTrackedRangeOptions[newStickiness.index]);
    return node.id;
  }

  @override
  void removeAllDecorationsWithOwnerId(int ownerId) {
    if (_isDisposed) {
      return;
    }
    for (final node in _decorationsTrees.nodesOf(ownerId)) {
      _decorationsTrees.delete(node);
      _decorations.remove(node.id);
    }
  }

  @override
  ModelDecorationOptions? getDecorationOptions(String id) =>
      _decorations[id]?.options;

  @override
  Range? getDecorationRange(String id) => switch (_decorations[id]) {
    final node? => _decorationsTrees.rangeOf(node),
    null => null,
  };

  @override
  List<ModelDecoration> getLineDecorations(
    int lineNumber, {
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
  }) {
    bool isInText() => lineNumber >= 1 && lineNumber <= lineCount;
    if (!isInText()) {
      return [];
    }
    _bracketDecorations.prepare();
    // A listener can have removed the line.
    return isInText()
        ? getLinesDecorations(
            lineNumber,
            lineNumber,
            ownerId: ownerId,
            filterOutValidation: filterOutValidation,
            filterFontDecorations: filterFontDecorations,
          )
        : [];
  }

  @override
  List<ModelDecoration> getLinesDecorations(
    int startLineNumber,
    int endLineNumber, {
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
  }) {
    _bracketDecorations.prepare();
    final endLine = endLineNumber.clamp(1, lineCount);
    final range = Range(
      startLineNumber.clamp(1, lineCount),
      1,
      endLine,
      getLineMaxColumn(endLine),
    );
    return _decorationsTrees.inRange(
        range,
        ownerId: ownerId,
        filterOutValidation: filterOutValidation,
        filterFontDecorations: filterFontDecorations,
      )
      ..addAll(_bracketDecorations.getDecorationsInRange(range))
      ..addAll(
        _fontDecorations.getDecorationsInRange(
          range,
          ownerId: ownerId,
          filterFontDecorations: filterFontDecorations,
        ),
      );
  }

  @override
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    // Only read for the brackets, as upstream: the minimap sorts out the others.
    bool onlyMinimapDecorations = false,
    bool onlyMarginDecorations = false,
  }) {
    if (!onlyMinimapDecorations) {
      _bracketDecorations.prepare();
    }
    final validated = validateRange(range);
    return _decorationsTrees.inRange(
        validated,
        ownerId: ownerId,
        filterOutValidation: filterOutValidation,
        filterFontDecorations: filterFontDecorations,
        onlyMarginDecorations: onlyMarginDecorations,
      )
      ..addAll(
        _bracketDecorations.getDecorationsInRange(
          validated,
          onlyMinimapDecorations: onlyMinimapDecorations,
        ),
      )
      ..addAll(
        _fontDecorations.getDecorationsInRange(
          validated,
          ownerId: ownerId,
          filterFontDecorations: filterFontDecorations,
        ),
      );
  }

  @override
  List<ModelDecoration> getAllDecorations({
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
  }) {
    _bracketDecorations.prepare();
    return _decorationsTrees.all(
        ownerId: ownerId,
        filterOutValidation: filterOutValidation,
        filterFontDecorations: filterFontDecorations,
      )
      ..addAll(_bracketDecorations.getAllDecorations())
      // Those of the fonts come even with filterFontDecorations, as upstream.
      ..addAll(_fontDecorations.getAllDecorations(ownerId: ownerId));
  }

  @override
  List<ModelDecoration> getAllMarginDecorations({int ownerId = 0}) =>
      // Many others can be there, such as what a search has found.
      hasMarginDecorations
      ? _decorationsTrees.all(ownerId: ownerId, onlyMarginDecorations: true)
      : [];

  @override
  bool get hasMarginDecorations => _decorationsTrees.marginDecorationCount > 0;

  @override
  int get marginDecorationsVersion => _marginDecorationsVersion;
  int _marginDecorationsVersion = 0;

  @override
  int get overviewRulerDecorationsVersion =>
      _onDidChangeDecorations.overviewRulerVersion;

  @override
  List<ModelDecoration> getOverviewRulerDecorations({
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
  }) => _decorationsTrees.all(
    kinds: const [.overviewRuler],
    ownerId: ownerId,
    filterOutValidation: filterOutValidation,
    filterFontDecorations: filterFontDecorations,
  );

  @override
  List<ModelDecoration> getInjectedTextDecorations({int ownerId = 0}) =>
      _decorationsTrees.all(
        kinds: const [.injectedText],
        ownerId: ownerId,
        where: _isInjected,
      );

  @override
  List<LineInjectedText> getLineInjectedText(
    int lineNumber, {
    int ownerId = 0,
  }) => getLinesInjectedText(lineNumber, lineNumber, ownerId: ownerId);

  @override
  List<LineInjectedText> getLinesInjectedText(
    int startLineNumber,
    int endLineNumber, {
    int ownerId = 0,
  }) {
    _assertLineNumber(startLineNumber);
    _assertLineNumber(endLineNumber);
    if (_decorationsTrees.hasNone(.injectedText)) {
      return const []; // As in most texts, and each edit asks.
    }
    final result = _injectedText(startLineNumber, endLineNumber, ownerId);
    if (startLineNumber == endLineNumber ||
        result.every((it) => it.column <= getLineMaxColumn(it.lineNumber))) {
      return result;
    }
    // An edit has left a decoration between the two characters of a line ending,
    // and setEol may have made it one character since. The decoration counts only
    // for a line that it touches elsewhere.
    return [
      for (var line = startLineNumber; line <= endLineNumber; line++)
        ..._injectedText(line, line, ownerId),
    ];
  }

  List<LineInjectedText> _injectedText(
    int startLineNumber,
    int endLineNumber,
    int ownerId,
  ) => [
    for (final text in LineInjectedText.fromDecorations(
      _decorationsTrees.inRange(
        Range(
          startLineNumber,
          1,
          endLineNumber,
          getLineMaxColumn(endLineNumber),
        ),
        kinds: const [.injectedText],
        ownerId: ownerId,
        where: _isInjected,
      ),
    ))
      if (text.lineNumber >= startLineNumber &&
          text.lineNumber <= endLineNumber)
        text,
  ];

  /// An empty range shows its injected text only if it says so.
  bool _isInjected(IntervalNode node) =>
      node.options.showIfCollapsed || !_decorationsTrees.rangeOf(node).isEmpty;

  @override
  List<ModelDecoration> getFontDecorationsInRange(
    Range range, {
    int ownerId = 0,
  }) => _decorationsTrees.inRange(
    range,
    kinds: const [.other],
    ownerId: ownerId,
    where: (node) => node.options.affectsFont,
  );

  @override
  List<ModelDecoration> getCustomLineHeightsDecorations({int ownerId = 0}) =>
      _decorationsTrees.all(ownerId: ownerId, where: _hasLineHeight)
        ..addAll(_fontDecorations.getAllDecorations(ownerId: ownerId));

  @override
  List<ModelDecoration> getCustomLineHeightsDecorationsInRange(
    Range range, {
    int ownerId = 0,
  }) => _decorationsTrees.inRange(
    _clampRange(range),
    ownerId: ownerId,
    where: _hasLineHeight,
  )..addAll(_fontDecorations.getDecorationsInRange(range, ownerId: ownerId));

  static bool _hasLineHeight(IntervalNode node) =>
      node.options.lineHeight != null;

  // endregion

  // region Tokenization

  @override
  String get languageId => _tokenization.languageId;

  @override
  void setLanguage(String languageId, [String? source]) {
    _languageSelectionListener.clear();
    _setLanguage(languageId, source);
  }

  @override
  void setLanguageSelection(
    ILanguageSelection languageSelection, [
    String? source,
  ]) {
    _languageSelectionListener.value = languageSelection.onDidChange.listen(
      (_) => _setLanguage(languageSelection.languageId, source),
    );
    _setLanguage(languageSelection.languageId, source);
  }

  void _setLanguage(String languageId, String? source) {
    _tokenization.setLanguageId(languageId, source);
    _languageService.requestRichLanguageFeatures(languageId);
  }

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) =>
      _tokenization.getLanguageIdAtPosition(lineNumber, column);

  @override
  WordAtPosition? getWordAtPosition(Position position) =>
      _tokenization.getWordAtPosition(position);

  @override
  WordAtPosition getWordUntilPosition(Position position) =>
      _tokenization.getWordUntilPosition(position);

  // endregion

  @override
  Position normalizePosition(Position position, PositionAffinity affinity) =>
      position;

  @override
  int getLineIndentColumn(int lineNumber) =>
      // Columns start with 1.
      indentOfLine(getLineContent(lineNumber)) + 1;

  @override
  String toString() => 'TextModel($uri)';
}

/// Changes the decorations of one owner, until [TextModel.changeDecorations] is
/// over.
class _DecorationsChangeAccessor(final TextModel _model, final int _ownerId)
    implements IModelDecorationsChangeAccessor {
  bool _isValid = true;

  void _assertValid() {
    if (!_isValid) {
      throw BugIndicatingError('Invalid change accessor');
    }
  }

  @override
  String addDecoration(Range range, ModelDecorationOptions options) =>
      deltaDecorations(const [], [
        ModelDeltaDecoration(range: range, options: options),
      ]).single;

  @override
  void changeDecoration(String id, Range newRange) {
    _assertValid();
    _model._changeDecoration(_ownerId, id, newRange);
  }

  @override
  void changeDecorationOptions(String id, ModelDecorationOptions newOptions) {
    _assertValid();
    _model._changeDecorationOptions(_ownerId, id, newOptions);
  }

  @override
  void removeDecoration(String id) => deltaDecorations([id], const []);

  @override
  List<String> deltaDecorations(
    List<String> oldDecorations,
    List<ModelDeltaDecoration> newDecorations,
  ) {
    _assertValid();
    return _model._deltaDecorations(_ownerId, oldDecorations, newDecorations);
  }
}

/// Which tree a decoration is in.
enum _DecorationKind { other, overviewRuler, injectedText }

extension on ModelDecorationOptions {
  bool get _injectsText => after != null || before != null;

  bool get _isInOverviewRuler => overviewRuler?.color != null;

  /// Whether the view has to hear of the lines of the decoration.
  bool get _affectsLines => _injectsText || lineHeight != null || affectsFont;

  _DecorationKind get _kind => _injectsText
      ? .injectedText
      : _isInOverviewRuler
      ? .overviewRuler
      : .other;
}

/// How many decorations have to go and come, together and for each one that
/// stays, for one pass through the trees. One that is replaced counts twice.
/// Beside more others it would be slower than to change the trees for each, and
/// with fewer there is little to gain, see port/notes/speed.md.
const _kMinChanges = 100;
const _kMinChangesForEachOther = 3;

/// Many decorations that go and come. The [_trees] stay as they are up to
/// [apply], which changes each of them in one pass.
class _ManyChanges(final List<IntervalTree> _trees) {
  final _coming = [for (final _ in _DecorationKind.values) <IntervalNode>[]];
  final _isChanged = [for (final _ in _DecorationKind.values) false];

  /// Takes [node] out of its tree. From now on it can have another place and
  /// other options: the trees only need its links and its delta.
  void delete(IntervalNode node) {
    node.isInChanges = true;
    _isChanged[node.options._kind.index] = true;
  }

  /// Puts [node] into the tree for its options.
  void insert(IntervalNode node) {
    node.isInChanges = true;
    final kind = node.options._kind.index;
    _coming[kind].add(node);
    _isChanged[kind] = true;
  }

  void apply() {
    // A node can leave one tree and come to another.
    final staying = [
      for (final (kind, isChanged) in _isChanged.indexed)
        isChanged
            ? _trees[kind].takeApart((node) => node.isInChanges)
            : const <IntervalNode>[],
    ];
    for (final (kind, isChanged) in _isChanged.indexed) {
      if (isChanged) {
        for (final node in _coming[kind]) {
          node.isInChanges = false;
        }
        _trees[kind].build(_merge(staying[kind], _coming[kind]));
      }
    }
  }

  /// Returns the nodes of both in their order. Those that come follow equal ones
  /// that were there, as if they were inserted one after the other.
  static List<IntervalNode> _merge(
    List<IntervalNode> staying,
    List<IntervalNode> coming,
  ) {
    if (!coming.isSorted(_compare)) {
      mergeSort(coming, compare: _compare);
    }
    if (staying.isEmpty) {
      return coming;
    }
    final result = <IntervalNode>[];
    var next = 0;
    for (final node in staying) {
      while (next < coming.length && _compare(coming[next], node) < 0) {
        result.add(coming[next++]);
      }
      result.add(node);
    }
    for (; next < coming.length; next++) {
      result.add(coming[next]);
    }
    return result;
  }

  static int _compare(IntervalNode a, IntervalNode b) =>
      intervalCompare(a.start, a.end, b.start, b.end);
}

/// The decorations of [_model] by the place of their ranges in the text.
class _DecorationsTrees(final TextModel _model) {
  final _allTrees = [for (final _ in _DecorationKind.values) IntervalTree()];

  /// The changes since [beginChanges] that the trees do not have yet.
  _ManyChanges? _changes;

  /// Whether the nodes of all trees are in their order. Only another line ending
  /// can change that, as in upstream: an edit moves all nodes behind it by the
  /// same, and puts those that it touches in again. Then the place of a new node
  /// depends on the form of its tree. This stays so until [moveToRanges] looks
  /// again, or the model gets a new text and new trees.
  bool _isInOrder = true;

  /// The trees with all changes.
  List<IntervalTree> get _trees {
    endChanges();
    return _allTrees;
  }

  /// Has to be called before [leaving] of the [of] decorations are deleted and
  /// [coming] are inserted. If they are many, the trees change only with
  /// [endChanges], or when somebody asks for them.
  void beginChanges({
    required int leaving,
    required int coming,
    required int of,
  }) {
    endChanges();
    final count = leaving + coming;
    if (_isInOrder &&
        count >= _kMinChanges &&
        count >= _kMinChangesForEachOther * (of - leaving)) {
      assert(_allTrees.every((tree) => tree.isInOrder));
      _changes = _ManyChanges(_allTrees);
    }
  }

  void endChanges() {
    if (_changes case final changes?) {
      _changes = null;
      changes.apply();
    }
  }

  IntervalTree _treeOf(IntervalNode node) => _trees[node.options._kind.index];

  bool hasNone(_DecorationKind kind) => _trees[kind.index].isEmpty;

  /// How many decorations have something in the glyph margin.
  int marginDecorationCount = 0;

  void countInMargin(IntervalNode node, int count) {
    if (node.options.glyphMarginClassName != null) {
      marginDecorationCount += count;
      _model._marginDecorationsVersion++;
    }
  }

  void insert(IntervalNode node) {
    countInMargin(node, 1);
    if (_changes case final changes?) {
      changes.insert(node);
    } else {
      _treeOf(node).insert(node);
    }
  }

  void delete(IntervalNode node) {
    countInMargin(node, -1);
    if (_changes case final changes? when !node.isInChanges) {
      changes.delete(node);
    } else {
      // Also for a node that has been inserted since [beginChanges], as when an
      // id is there twice: that one must be in its tree first.
      _treeOf(node).delete(node);
    }
  }

  Range rangeOf(IntervalNode node) {
    if (node.cachedVersionId != _model._versionId) {
      // The deltas do not change before [endChanges].
      _allTrees[node.options._kind.index].resolveNode(node, _model._versionId);
    }
    return _cachedRangeOf(node);
  }

  Range _cachedRangeOf(IntervalNode node) =>
      node.range ??= _model._buffer.getRangeAt(
        node.cachedAbsoluteStart,
        node.cachedAbsoluteEnd - node.cachedAbsoluteStart,
      );

  /// Returns the decorations of [kinds] that touch [range], which has to be in
  /// the text.
  List<ModelDecoration> inRange(
    Range range, {
    required int ownerId,
    List<_DecorationKind> kinds = _DecorationKind.values,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMarginDecorations = false,
    bool Function(IntervalNode node)? where,
  }) {
    final buffer = _model._buffer;
    final start = buffer.getOffsetAt(range.startLineNumber, range.startColumn);
    final end = buffer.getOffsetAt(range.endLineNumber, range.endColumn);
    return _decorations(
      kinds,
      (tree) => tree.intervalSearch(
        start,
        end,
        filterOwnerId: ownerId,
        filterOutValidation: filterOutValidation,
        filterFontDecorations: filterFontDecorations,
        cachedVersionId: _model._versionId,
        onlyMarginDecorations: onlyMarginDecorations,
      ),
      where,
    );
  }

  /// Returns all decorations of [kinds].
  List<ModelDecoration> all({
    required int ownerId,
    List<_DecorationKind> kinds = _DecorationKind.values,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMarginDecorations = false,
    bool Function(IntervalNode node)? where,
  }) => _decorations(
    kinds,
    (tree) => tree.search(
      filterOwnerId: ownerId,
      filterOutValidation: filterOutValidation,
      filterFontDecorations: filterFontDecorations,
      cachedVersionId: _model._versionId,
      onlyMarginDecorations: onlyMarginDecorations,
    ),
    where,
  );

  List<ModelDecoration> _decorations(
    List<_DecorationKind> kinds,
    List<IntervalNode> Function(IntervalTree tree) search,
    bool Function(IntervalNode node)? where,
  ) => [
    for (final kind in kinds)
      for (final node in search(_trees[kind.index]))
        if (where == null || where(node))
          ModelDecoration(
            id: node.id,
            ownerId: node.ownerId,
            range: _cachedRangeOf(node),
            options: node.options,
          ),
  ];

  List<IntervalNode> nodesOf(int ownerId) => [
    for (final tree in _trees) ...tree.collectNodesFromOwner(ownerId),
  ];

  void acceptChange(InternalModelContentChange change) {
    for (final (kind, tree) in _trees.indexed) {
      final hasOtherOrder = tree.acceptReplace(
        change.rangeOffset,
        change.rangeLength,
        change.text.length,
        forceMoveMarkers: change.forceMoveMarkers,
      );
      if (hasOtherOrder && kind == _DecorationKind.overviewRuler.index) {
        _model._onDidChangeDecorations.overviewRulerVersion++;
      }
    }
  }

  /// Gives every node its range, for [moveToRanges].
  void ensureRanges() => all(ownerId: 0);

  /// Moves every node to its range, after the offsets in the text have changed
  /// and the lines and columns have not.
  void moveToRanges() {
    final buffer = _model._buffer;
    for (final tree in _trees) {
      // The children come before their parent, which needs their `maxEnd`.
      for (final node in tree.collectNodesPostOrder()) {
        final range = node.range!;
        final delta = node.cachedAbsoluteStart - node.start;
        final start = buffer.getOffsetAt(
          range.startLineNumber,
          range.startColumn,
        );
        final end = buffer.getOffsetAt(range.endLineNumber, range.endColumn);
        node
          ..cachedAbsoluteStart = start
          ..cachedAbsoluteEnd = end
          ..cachedVersionId = _model._versionId
          ..start = start - delta
          ..end = end - delta
          ..recomputeMaxEnd();
      }
    }
    _isInOrder = _trees.every((tree) => tree.isInOrder);
  }
}

typedef _TellWhatDecorationsAffect = void Function(
  Set<int> injectedTextLines,
  Iterable<LineHeightChangingDecoration> lineHeights,
  Iterable<LineFontChangingDecoration> fonts,
);

/// Fires once at the end for all that happens between [beginDeferredEmit] and
/// [endDeferredEmit], and calls [_beforeFire] before that.
class _DidChangeDecorationsEmitter(final _TellWhatDecorationsAffect _beforeFire)
    implements IDisposable {
  final _actual = Emitter<ModelDecorationsChangedEvent>();
  Event<ModelDecorationsChangedEvent> get event => _actual.event;

  bool get hasListeners => _actual.hasListeners;

  int _deferredCount = 0;
  bool _shouldFireDeferred = false;
  bool _affectsMinimap = false;
  bool _affectsOverviewRuler = false;
  bool _affectsGlyphMargin = false;
  bool _affectsLineNumber = false;

  /// See [TextModel.overviewRulerDecorationsVersion].
  int overviewRulerVersion = 0;

  /// The lines whose injected text changes with the next event.
  final injectedTextLines = <int>{};

  // Of several changes of one line by one decoration the last one counts.
  final _lineHeights =
      <LineChangingDecorationKey, LineHeightChangingDecoration>{};
  final _fonts = <LineChangingDecorationKey, LineFontChangingDecoration>{};

  void recordLineHeight(LineHeightChangingDecoration change) =>
      _lineHeights[change.key] = change;

  void recordFont(LineFontChangingDecoration change) =>
      _fonts[change.key] = change;

  void beginDeferredEmit() => _deferredCount++;

  void endDeferredEmit() {
    _deferredCount--;
    if (_deferredCount == 0) {
      if (_shouldFireDeferred) {
        _doFire();
      }
      injectedTextLines.clear();
      _lineHeights.clear();
      _fonts.clear();
    }
  }

  void checkAffectedAndFire(ModelDecorationOptions options) {
    _affectsMinimap |= options.minimap != null;
    if (options._isInOverviewRuler) {
      _affectsOverviewRuler = true;
      overviewRulerVersion++;
    }
    _affectsGlyphMargin |= options.glyphMarginClassName != null;
    _affectsLineNumber |= options.lineNumberClassName != null;
    _tryFire();
  }

  void fire() {
    _affectsMinimap = true;
    _affectsOverviewRuler = true;
    _affectsGlyphMargin = true;
    _tryFire();
  }

  void _tryFire() {
    if (_deferredCount == 0) {
      _doFire();
    } else {
      _shouldFireDeferred = true;
    }
  }

  void _doFire() {
    _beforeFire(injectedTextLines, _lineHeights.values, _fonts.values);
    final event = ModelDecorationsChangedEvent(
      affectsMinimap: _affectsMinimap,
      affectsOverviewRuler: _affectsOverviewRuler,
      affectsGlyphMargin: _affectsGlyphMargin,
      affectsLineNumber: _affectsLineNumber,
    );
    _shouldFireDeferred = false;
    _affectsMinimap = false;
    _affectsOverviewRuler = false;
    _affectsGlyphMargin = false;
    // The line numbers stay affected from the first decoration of one on, as
    // upstream: `fire` does not know whether an edit has moved it.
    _actual.fire(event);
  }

  @override
  void dispose() => _actual.dispose();
}

/// The options of a tracked range by the index of its stickiness.
final _kTrackedRangeOptions = [
  for (final stickiness in TrackedRangeStickiness.values)
    ModelDecorationOptions(
      description: switch (stickiness) {
        .alwaysGrowsWhenTypingAtEdges =>
          'tracked-range-always-grows-when-typing-at-edges',
        .neverGrowsWhenTypingAtEdges =>
          'tracked-range-never-grows-when-typing-at-edges',
        .growsOnlyWhenTypingBefore =>
          'tracked-range-grows-only-when-typing-before',
        .growsOnlyWhenTypingAfter =>
          'tracked-range-grows-only-when-typing-after',
      },
      stickiness: stickiness,
    ),
];

/// Fires one event at the end for all between [beginDeferredEmit] and
/// [endDeferredEmit].
class _DidChangeContentEmitter() implements IDisposable {
  final _emitter = Emitter<ModelContentChangedEvent>();
  Event<ModelContentChangedEvent> get event => _emitter.event;

  bool get hasListeners => _emitter.hasListeners;

  int _deferredCount = 0;
  InternalModelContentChangeEvent? _deferredEvent;

  void beginDeferredEmit() => _deferredCount++;

  void endDeferredEmit() {
    _deferredCount--;
    if (_deferredEvent case final event? when _deferredCount == 0) {
      _deferredEvent = null;
      _emitter.fire(event.contentChangedEvent);
    }
  }

  void fire(InternalModelContentChangeEvent event) {
    if (_deferredCount > 0) {
      _deferredEvent = _deferredEvent?.merge(event) ?? event;
    } else {
      _emitter.fire(event.contentChangedEvent);
    }
  }

  @override
  void dispose() => _emitter.dispose();
}

const _kLineHeightCeiling = 300.0;

/// Returns [tokens] with those of the texts that are injected into the line,
/// each of [injectionOptions] at the same place of [injectionOffsets].
LineTokens getLineTokensWithInjections(
  LineTokens tokens,
  List<InjectedTextOptions>? injectionOptions,
  List<int>? injectionOffsets,
) => injectionOffsets == null
    ? tokens
    : tokens.withInserted([
        for (final (index, offset) in injectionOffsets.indexed)
          ..._tokensToInsert(injectionOptions![index], offset),
      ]);

List<({int offset, String text, TokenMetadata tokenMetadata})> _tokensToInsert(
  InjectedTextOptions options,
  int offset,
) =>
    options.tokens?.map(
      (range, info) => (
        offset: offset,
        text: range.substring(options.content),
        tokenMetadata: info.metadata,
      ),
    ) ??
    [
      (
        offset: offset,
        text: options.content,
        tokenMetadata: LineTokens.defaultTokenMetadata,
      ),
    ];

/// The number of spaces and tabs at the start of [line].
int indentOfLine(String line) {
  var indent = 0;
  while (indent < line.length &&
      (line.codeUnitAt(indent) == CharCode.space ||
          line.codeUnitAt(indent) == CharCode.tab)) {
    indent++;
  }
  return indent;
}

/// Options for a model decoration.
///
/// It takes the place of upstream's `IModelDecorationOptions` too. An empty
/// name of a class counts as none, and characters that such a name cannot have
/// become spaces.
class ModelDecorationOptions({
  /// A debug description that can be used for inspecting model decorations.
  required final String description,

  /// Customize the growing behavior of the decoration when typing at the edges
  /// of the decoration.
  final TrackedRangeStickiness stickiness = .alwaysGrowsWhenTypingAtEdges,
  String? className,

  /// Indicates whether the decoration should span across the entire line when it
  /// continues onto the next line.
  final bool shouldFillLineOnLineBreak = false,
  String? blockClassName,

  /// Indicates if this block should be rendered after the last line.
  /// In this case, the range must be empty and set to the last line.
  final bool blockIsAfterEnd = false,
  final bool blockDoesNotCollapse = false,
  final ({double top, double right, double bottom, double left})? blockPadding,

  /// Messages to be rendered when hovering over the glyph margin decoration.
  final List<MarkdownString>? glyphMarginHoverMessage,

  /// Messages to render as the decoration message.
  final List<MarkdownString>? hoverMessage,

  /// Plain text to copy from the decoration hover instead of its rendered
  /// message.
  final String? hoverMessageCopyContent,

  /// Messages to render as the line number message.
  final List<MarkdownString>? lineNumberHoverMessage,

  /// Should the decoration expand to encompass a whole line.
  final bool isWholeLine = false,

  /// Always render the decoration (even when the range it encompasses is
  /// collapsed).
  final bool showIfCollapsed = false,

  /// Collapse the decoration if its entire range is being replaced via an edit.
  final bool collapseOnReplaceEdit = false,

  /// Specifies the stack order of a decoration.
  /// A decoration with greater stack order is always in front of a decoration
  /// with a lower stack order when the decorations are on the same line.
  final int zIndex = 0,

  /// If set, render this decoration in the overview ruler.
  final ModelDecorationOverviewRulerOptions? overviewRuler,

  /// If set, render this decoration in the minimap.
  final ModelDecorationMinimapOptions? minimap,
  String? glyphMarginClassName,
  ModelDecorationGlyphMarginOptions glyphMargin = const .new(),
  double? lineHeight,
  String? fontFamily,
  String? fontSize,
  String? fontWeight,
  String? fontStyle,
  bool affectsFont = false,
  String? linesDecorationsClassName,
  String? linesDecorationsTooltip,
  String? lineNumberClassName,
  String? firstLineDecorationClassName,
  String? marginClassName,
  String? inlineClassName,

  /// If there is an [inlineClassName] which affects letter spacing.
  final bool inlineClassNameAffectsLetterSpacing = false,
  String? beforeContentClassName,
  String? afterContentClassName,

  InjectedTextOptions? after,
  InjectedTextOptions? before,

  /// If set, this decoration will not be rendered for comment tokens.
  final bool hideInCommentTokens = false,

  /// If set, this decoration will not be rendered for string tokens.
  final bool hideInStringTokens = false,

  /// The text direction of the decoration.
  final EditorTextDirection? textDirection,
}) {
  /// CSS class name describing the decoration.
  final String? className = _cleanClassName(className);

  /// Whether this marks an error, a warning or an information.
  final bool isForValidation =
      className == ClassName.editorErrorDecoration ||
      className == ClassName.editorWarningDecoration ||
      className == ClassName.editorInfoDecoration;

  final String? blockClassName = _cleanClassName(blockClassName);

  /// If set, the decoration will be rendered in the glyph margin with this CSS
  /// class name.
  final String? glyphMarginClassName = _cleanClassName(glyphMarginClassName);

  /// Where in the glyph margin to render the decoration, or null without a
  /// [glyphMarginClassName].
  final ModelDecorationGlyphMarginOptions? glyphMargin =
      _isSet(glyphMarginClassName) ? glyphMargin : null;

  /// If set, the decoration will override the line height of the lines it
  /// spans. This value is a multiplier to the default line height, at most 300.
  final double? lineHeight = lineHeight == null || lineHeight == 0
      ? null
      : math.min(lineHeight, _kLineHeightCeiling);

  /// Font size
  final String? fontSize = _isSet(fontSize) ? fontSize : null;

  /// Whether the decoration affects the font.
  ///
  /// The options of a font imply it. Without them it has to be given if
  /// [inlineClassName] stands for another font.
  final bool affectsFont =
      affectsFont ||
      _isSet(fontSize) ||
      _isSet(fontFamily) ||
      _isSet(fontWeight) ||
      _isSet(fontStyle);

  /// If set, the decoration will be rendered in the lines decorations with this
  /// CSS class name.
  final String? linesDecorationsClassName = _cleanClassName(
    linesDecorationsClassName,
  );

  /// Controls the tooltip text of the line decoration.
  ///
  /// The text as it was given, which is not encoded for HTML: a view that
  /// writes HTML has to do it.
  final String? linesDecorationsTooltip = _isSet(linesDecorationsTooltip)
      ? linesDecorationsTooltip
      : null;

  /// If set, the decoration will be rendered on the line number.
  final String? lineNumberClassName = _cleanClassName(lineNumberClassName);

  /// If set, the decoration will be rendered in the lines decorations with this
  /// CSS class name, but only for the first line in case of line wrapping.
  final String? firstLineDecorationClassName = _cleanClassName(
    firstLineDecorationClassName,
  );

  /// If set, the decoration will be rendered in the margin (covering its full
  /// width) with this CSS class name.
  final String? marginClassName = _cleanClassName(marginClassName);

  /// If set, the decoration will be rendered inline with the text with this CSS
  /// class name.
  /// Please use this only for CSS rules that must impact the text. For example,
  /// use [className] to have a background color decoration.
  final String? inlineClassName = _cleanClassName(inlineClassName);

  /// If set, the decoration will be rendered before the text with this CSS class
  /// name.
  final String? beforeContentClassName = _cleanClassName(
    beforeContentClassName,
  );

  /// If set, the decoration will be rendered after the text with this CSS class
  /// name.
  final String? afterContentClassName = _cleanClassName(afterContentClassName);

  /// If set, text will be injected in the view after the range.
  final InjectedTextOptions? after = after?._cleaned;

  /// If set, text will be injected in the view before the range.
  final InjectedTextOptions? before = before?._cleaned;

  static final empty = ModelDecorationOptions(description: 'empty');
}

bool _isSet(String? text) => text != null && text.isNotEmpty;

final _invalidInClassName = RegExp('[^a-zA-Z0-9_-]');

String? _cleanClassName(String? className) =>
    _isSet(className) ? className!.replaceAll(_invalidInClassName, ' ') : null;

extension on InjectedTextOptions {
  /// With a class name as that of a decoration, and without a width that is
  /// not a length.
  InjectedTextOptions get _cleaned => InjectedTextOptions(
    content: content,
    tokens: tokens,
    inlineClassName: _cleanClassName(inlineClassName),
    inlineClassNameAffectsLetterSpacing: inlineClassNameAffectsLetterSpacing,
    widthInEm: switch (widthInEm) {
      final width? when width >= 0 && width.isFinite => width,
      _ => null,
    },
    attachedData: attachedData,
    cursorStops: cursorStops,
  );
}

/// A change of the text on its way to the view models of [_model] and to all others.
class _Announcement(
  final TextModel _model,
  final ModelContentOrInjectedTextChangedEvent _event,
  final void Function()? _tellOthers,
) {
  /// One that is registered meanwhile already knows the new text.
  final List<IViewModel> _viewModels = _model._viewModels.toList();

  /// How many calls have begun, of three for each view model and the last for the
  /// others.
  int _count = 0;

  void letFollow() => _callUntil(_viewModels.length);

  /// Tells whoever is not told yet. When one of them changes the text, that change
  /// tells the others first.
  void tellRest() => _callUntil(3 * _viewModels.length + 1);

  void _callUntil(int end) {
    try {
      while (_count < end) {
        _call(_count++);
      }
    } finally {
      // The application throws when an error is reported to it.
      if (_count < end) {
        _callUntil(end);
      }
    }
  }

  void _call(int index) {
    if (index == 3 * _viewModels.length) {
      _tellOthers?.call();
      return;
    }
    final viewModel = _viewModels[index % _viewModels.length];
    // One that an earlier one has unregistered is not told any more.
    if (!_model._viewModels.contains(viewModel)) {
      return;
    }
    try {
      switch (index ~/ _viewModels.length) {
        case 0 || 1 when _event is ModelSelectionsRestoredEvent:
          // The lines are the same.
          break;
        case 0:
          viewModel.onDidChangeContentOrInjectedText(_event);
        case 1:
          viewModel.emitFollowedChanges();
        default:
          viewModel.emitContentChangeEvent(_event);
      }
    } on Object catch (error, stackTrace) {
      onUnexpectedError(error, stackTrace);
    }
  }
}
