import '../../../../base/common/strings.dart' as strings;
import '../../core/position.dart';
import '../../core/range.dart';
import '../../model.dart';
import '../../tokens/line_tokens.dart';
import '../auto_indent.dart';
import '../language_configuration_registry.dart';
import '../supports.dart';
import 'indent_rules.dart';

/// Asks [IndentRulesSupport] about the lines of a model without the brackets of
/// the language in strings, comments and regular expressions.
///
/// The model must not change while this is in use.
class ProcessedIndentRulesSupport(
  final IVirtualModel _model,
  final IndentRulesSupport _indentRulesSupport,
  ILanguageConfigurationService languageConfigurationService,
) {
  final _processor = _IndentationLineProcessor(languageConfigurationService);

  /// The line that was asked for last. Most lines are asked about several rules
  /// one after the other.
  int? _lineNumber;
  String _line = '';

  String _getProcessedLine(int lineNumber, String? newIndentation) {
    if (lineNumber != _lineNumber) {
      _line = _processor.getProcessedText(_model.getLineTokens(lineNumber));
      _lineNumber = lineNumber;
    }
    return newIndentation == null
        ? _line
        : newIndentation +
              _line.substring(strings.getLeadingWhitespace(_line).length);
  }

  /// Whether the indentation increases after the line [lineNumber], if it had
  /// [newIndentation].
  bool shouldIncrease(int lineNumber, [String? newIndentation]) =>
      _indentRulesSupport.shouldIncrease(
        _getProcessedLine(lineNumber, newIndentation),
      );

  /// Whether the indentation decreases at the line [lineNumber], if it had
  /// [newIndentation].
  bool shouldDecrease(int lineNumber, [String? newIndentation]) =>
      _indentRulesSupport.shouldDecrease(
        _getProcessedLine(lineNumber, newIndentation),
      );

  /// Whether the indentation stays as it is at the line [lineNumber], if it had
  /// [newIndentation].
  bool shouldIgnore(int lineNumber, [String? newIndentation]) =>
      _indentRulesSupport.shouldIgnore(
        _getProcessedLine(lineNumber, newIndentation),
      );

  /// Whether the indentation increases only for the line after [lineNumber], if
  /// that had [newIndentation].
  bool shouldIndentNextLine(int lineNumber, [String? newIndentation]) =>
      _indentRulesSupport.shouldIndentNextLine(
        _getProcessedLine(lineNumber, newIndentation),
      );
}

/// The text around a range without the brackets of the language in strings,
/// comments and regular expressions.
///
/// Each part is made when it is read, so the model must not change before.
class IndentationContext(
  final ITextModel _model,
  final Range _range,
  ILanguageConfigurationService languageConfigurationService,
) {
  final _processor = _IndentationLineProcessor(languageConfigurationService);

  /// What is before the range on its first line, but only in the language at the
  /// range if the line starts with another one.
  late final IViewLineTokens beforeRangeTokens = () {
    final start = _range.startPosition;
    final lineTokens = _getLineTokens(start.lineNumber);
    return _processor.getProcessedTokens(
      lineTokens.sliceAndInflate(
        _isLanguageDifferentFromLineStart(lineTokens, start)
            ? _scopeAt(lineTokens, start).firstCharOffset
            : 0,
        start.column - 1,
        0,
      ),
    );
  }();

  String get beforeRangeText => beforeRangeTokens.lineContent;

  /// What is behind the range on its last line, up to the next language.
  late final String afterRangeText = () {
    final end = _range.endPosition;
    final lineTokens = _getLineTokens(end.lineNumber);
    final scope = _scopeAt(lineTokens, end);
    return _processor.getProcessedText(
      lineTokens.sliceAndInflate(
        end.column - 1,
        scope.firstCharOffset + scope.lineLength,
        0,
      ),
    );
  }();

  /// The line before that of the range. Empty if it ends with another language
  /// than the one at the range, or if another one is before that.
  late final String previousLineText = () {
    final start = _range.startPosition;
    final scope = _scopeAt(_getLineTokens(start.lineNumber), start);
    if (start.lineNumber == 1 || scope.firstCharOffset != 0) return '';

    final previousLine = start.lineNumber - 1;
    final previousScope = _scopeAt(
      _getLineTokens(previousLine),
      Position(previousLine, _model.getLineMaxColumn(previousLine)),
    );
    return previousScope.languageId == scope.languageId
        ? _processor.getProcessedText(previousScope.toIViewLineTokens())
        : '';
  }();

  LineTokens _getLineTokens(int lineNumber) =>
      _getAccurateLineTokens(_model, lineNumber);
}

LineTokens _getAccurateLineTokens(ITextModel model, int lineNumber) =>
    (model.tokenization..forceTokenization(lineNumber)).getLineTokens(
      lineNumber,
    );

ScopedLineTokens _scopeAt(LineTokens lineTokens, Position position) =>
    .atOffset(lineTokens, position.column - 1);

/// Whether the line of [position] starts with another language than the one at
/// [position].
bool isLanguageDifferentFromLineStart(ITextModel model, Position position) =>
    _isLanguageDifferentFromLineStart(
      _getAccurateLineTokens(model, position.lineNumber),
      position,
    );

bool _isLanguageDifferentFromLineStart(
  LineTokens lineTokens,
  Position position,
) {
  final scope = _scopeAt(lineTokens, position);
  return scope.firstCharOffset != 0 &&
      lineTokens.getLanguageId(0) != scope.languageId;
}

/// Takes the brackets of the language out of strings, comments and regular
/// expressions.
class const _IndentationLineProcessor(
  final ILanguageConfigurationService _languageConfigurationService,
) {
  /// The text of [getProcessedTokens].
  String getProcessedText(IViewLineTokens tokens) {
    final count = tokens.count;
    for (var i = 0; i < count; i++) {
      if (ignoreBracketsInToken(tokens.getStandardTokenType(i))) {
        final brackets = _getBrackets(tokens);
        return [
          for (var i = 0; i < count; i++) _getTokenText(tokens, i, brackets),
        ].join();
      }
    }
    return tokens.lineContent;
  }

  IViewLineTokens getProcessedTokens(IViewLineTokens tokens) {
    if (tokens.count == 0) return tokens;
    final brackets = _getBrackets(tokens);
    return LineTokens.fromTextAndMetadata([
      for (var i = 0; i < tokens.count; i++)
        (
          text: _getTokenText(tokens, i, brackets),
          metadata: tokens.getMetadata(i),
        ),
    ], tokens.languageIdCodec);
  }

  RegExp _getBrackets(IViewLineTokens tokens) => _languageConfigurationService
      .getLanguageConfiguration(tokens.getLanguageId(0))
      .bracketsNew
      .bracketRegExp;

  static String _getTokenText(
    IViewLineTokens tokens,
    int tokenIndex,
    RegExp brackets,
  ) {
    final text = tokens.getTokenText(tokenIndex);
    return ignoreBracketsInToken(tokens.getStandardTokenType(tokenIndex))
        ? text.replaceAll(brackets, '')
        : text;
  }
}
