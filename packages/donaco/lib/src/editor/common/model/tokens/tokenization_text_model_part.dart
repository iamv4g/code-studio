import '../../../../base/common/errors.dart';
import '../../../../base/common/event.dart';
import '../../core/misc/eol_counter.dart';
import '../../core/position.dart';
import '../../core/range.dart';
import '../../core/word_helper.dart';
import '../../encoded_token_attributes.dart';
import '../../languages.dart';
import '../../languages/language_configuration_registry.dart';
import '../../languages/supports.dart';
import '../../text_model_events.dart';
import '../../tokenization_text_model_part.dart';
import '../../tokens/line_tokens.dart';
import '../../tokens/sparse_multiline_tokens.dart';
import '../../tokens/sparse_tokens_store.dart';
import '../bracket_pairs_text_model_part/bracket_pairs_impl.dart';
import '../mirror_text_model.dart';
import '../text_model.dart';
import '../text_model_part.dart';
import 'abstract_syntax_token_backend.dart';
import 'tokenizer_syntax_token_backend.dart';

/// The tokens of a text model, those of the syntax and the semantic ones, with
/// its language.
class TokenizationTextModelPart(
  final TextModel _textModel,
  var String _languageId,
  AttachedViews attachedViews,
  final ILanguageIdCodec _languageIdCodec,
  final ILanguageConfigurationService _languageConfigurationService,
  final BracketPairsTextModelPart _bracketPairs,
) extends TextModelPart implements ITokenizationTextModelPart {
  this {
    registerDisposable(_onDidChangeLanguage);
    registerDisposable(_onDidChangeLanguageConfiguration);
    registerDisposable(_onDidChangeTokens);
    registerDisposable(_onDidChangeFontTokens);

    // Upstream takes the backend for tree-sitter here if the language has a
    // grammar for it, and changes between the two with the language.
    _tokens = registerDisposable(
      TokenizerSyntaxTokenBackend(
        _languageIdCodec,
        _textModel,
        () => _languageId,
        attachedViews,
      ),
    );
    registerDisposable(_tokens.onDidChangeTokens.listen(_tellTokensChanged));
    registerDisposable(
      _tokens.onDidChangeFontTokens.listen((event) {
        if (!_textModel.isDisposing) {
          _onDidChangeFontTokens.fire(event);
        }
      }),
    );
    registerDisposable(
      _tokens.onDidChangeBackgroundTokenizationState.listen(
        (_) => _bracketPairs.handleDidChangeBackgroundTokenizationState(),
      ),
    );
  }

  final _onDidChangeLanguage = Emitter<ModelLanguageChangedEvent>();
  Event<ModelLanguageChangedEvent> get onDidChangeLanguage =>
      _onDidChangeLanguage.event;

  final _onDidChangeLanguageConfiguration =
      Emitter<ModelLanguageConfigurationChangedEvent>();
  Event<ModelLanguageConfigurationChangedEvent>
  get onDidChangeLanguageConfiguration =>
      _onDidChangeLanguageConfiguration.event;

  final _onDidChangeTokens = Emitter<ModelTokensChangedEvent>();
  Event<ModelTokensChangedEvent> get onDidChangeTokens =>
      _onDidChangeTokens.event;

  final _onDidChangeFontTokens = Emitter<ModelFontTokensChangedEvent>();
  Event<ModelFontTokensChangedEvent> get onDidChangeFontTokens =>
      _onDidChangeFontTokens.event;

  late final AbstractSyntaxTokenBackend _tokens;
  late final _semanticTokens = SparseTokensStore(_languageIdCodec);
  bool _isDisposed = false;

  @override
  void dispose() {
    super.dispose();
    _isDisposed = true;
  }

  /// Whether somebody listens from outside of the text model. Its own provider
  /// for the fonts always listens to [onDidChangeFontTokens].
  bool get hasListeners =>
      _onDidChangeLanguage.hasListeners ||
      _onDidChangeLanguageConfiguration.hasListeners ||
      _onDidChangeTokens.hasListeners;

  void handleLanguageConfigurationServiceChange(
    LanguageConfigurationServiceChangeEvent event,
  ) {
    if (event.affects(_languageId)) {
      _onDidChangeLanguageConfiguration.fire(const .new());
    }
  }

  void handleDidChangeContent(ModelContentChangedEvent event) {
    if (event.isFlush) {
      _semanticTokens.flush();
    } else if (!event.isEolChange && !_semanticTokens.isEmpty) {
      for (final ModelContentChange(:range, :text) in event.changes) {
        final (:eolCount, :firstLineLength, :lastLineLength, eol: _) = countEol(
          text,
        );
        _semanticTokens.acceptEdit(
          range,
          eolCount: eolCount,
          firstLineLength: firstLineLength,
          lastLineLength: lastLineLength,
          firstCharCode: text.isEmpty ? 0 : text.codeUnitAt(0),
        );
      }
    }

    _tokens.handleDidChangeContent(event);
  }

  void handleDidChangeAttached() {
    if (!_isDisposed) {
      _tokens.handleDidChangeAttached();
    }
  }

  /// Includes grammar and semantic tokens.
  @override
  LineTokens getLineTokens(int lineNumber) {
    _validateLineNumber(lineNumber);
    return _semanticTokens.addSparseTokens(
      lineNumber,
      _tokens.getLineTokens(lineNumber),
    );
  }

  void _tellTokensChanged(ModelTokensChangedEvent event) {
    if (!_textModel.isDisposing) {
      _bracketPairs.handleDidChangeTokens(event);
      _onDidChangeTokens.fire(event);
    }
  }

  // region Grammar Tokens

  void _validateLineNumber(int lineNumber) {
    if (lineNumber < 1 || lineNumber > _textModel.lineCount) {
      throw BugIndicatingError('Illegal value for lineNumber');
    }
  }

  @override
  bool get hasTokens => _tokens.hasTokens;

  @override
  void resetTokenization() => _tokens.resetTokenization();

  @override
  BackgroundTokenizationState get backgroundTokenizationState =>
      _tokens.backgroundTokenizationState;

  @override
  void forceTokenization(int lineNumber) {
    _validateLineNumber(lineNumber);
    _tokens.forceTokenization(lineNumber);
  }

  @override
  bool hasAccurateTokensForLine(int lineNumber) {
    _validateLineNumber(lineNumber);
    return _tokens.hasAccurateTokensForLine(lineNumber);
  }

  @override
  bool isCheapToTokenize(int lineNumber) {
    _validateLineNumber(lineNumber);
    return _tokens.isCheapToTokenize(lineNumber);
  }

  @override
  void tokenizeIfCheap(int lineNumber) {
    _validateLineNumber(lineNumber);
    _tokens.tokenizeIfCheap(lineNumber);
  }

  @override
  StandardTokenType getTokenTypeIfInsertingCharacter(
    int lineNumber,
    int column,
    String character,
  ) => _tokens.getTokenTypeIfInsertingCharacter(lineNumber, column, character);

  @override
  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines) =>
      _tokens.tokenizeLinesAt(lineNumber, lines);

  // endregion

  // region Semantic Tokens

  @override
  void setSemanticTokens(
    List<SparseMultilineTokens>? tokens, {
    required bool isComplete,
  }) {
    _semanticTokens.set(tokens, isComplete: isComplete, textModel: _textModel);
    _tellTokensChanged(
      ModelTokensChangedEvent(
        semanticTokensApplied: tokens != null,
        ranges: [(fromLineNumber: 1, toLineNumber: _textModel.lineCount)],
      ),
    );
  }

  @override
  bool get hasCompleteSemanticTokens => _semanticTokens.isComplete;

  @override
  bool get hasSomeSemanticTokens => !_semanticTokens.isEmpty;

  @override
  void setPartialSemanticTokens(
    Range range,
    List<SparseMultilineTokens> tokens,
  ) {
    if (hasCompleteSemanticTokens) {
      return;
    }
    final changedRange = _textModel.validateRange(
      _semanticTokens.setPartial(range, tokens),
    );
    _tellTokensChanged(
      ModelTokensChangedEvent(
        semanticTokensApplied: true,
        ranges: [
          (
            fromLineNumber: changedRange.startLineNumber,
            toLineNumber: changedRange.endLineNumber,
          ),
        ],
      ),
    );
  }

  // endregion

  // region Utility Methods

  WordAtPosition? getWordAtPosition(Position position) {
    assertNotDisposed();
    final Position(:lineNumber, :column) = _textModel.validatePosition(
      position,
    );
    final lineTokens = getLineTokens(lineNumber);
    return getWordAtColumn(column, position.column, (offset) {
      final scoped = ScopedLineTokens.atOffset(lineTokens, offset);
      return scoped.getWordScope(
        _languageConfigurationService
            .getLanguageConfiguration(scoped.languageId)
            .wordDefinition,
      );
    });
  }

  WordAtPosition getWordUntilPosition(Position position) {
    final column = position.column;
    final word = getWordAtPosition(position);
    if (word == null) {
      return WordAtPosition(word: '', startColumn: column, endColumn: column);
    }
    return WordAtPosition(
      word: word.word.substring(0, column - word.startColumn),
      startColumn: word.startColumn,
      endColumn: column,
    );
  }

  // endregion

  // region Language Id handling

  @override
  String get languageId => _languageId;

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) {
    final position = _textModel.validatePosition(Position(lineNumber, column));
    final lineTokens = getLineTokens(position.lineNumber);
    return lineTokens.getLanguageId(
      lineTokens.findTokenIndexAtOffset(position.column - 1),
    );
  }

  @override
  void setLanguageId(String languageId, [String? source]) {
    if (_languageId == languageId) {
      // There's nothing to do
      return;
    }
    final event = ModelLanguageChangedEvent(
      oldLanguage: _languageId,
      newLanguage: languageId,
      source: source ?? 'api',
    );
    _languageId = languageId;
    if (!_isDisposed) {
      _tokens.resetTokenization();
    }
    _bracketPairs.handleDidChangeLanguage(event);
    _onDidChangeLanguage.fire(event);
    _onDidChangeLanguageConfiguration.fire(const .new());
  }

  // endregion
}
