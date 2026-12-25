import '../../../base/common/strings.dart' as strings;
import '../config/editor_options.dart';
import '../core/clamped_substring.dart';
import '../core/cursor_columns.dart' as cursor_columns;
import '../core/range.dart';
import '../cursor_common.dart';
import '../model.dart';
import '../tokens/line_tokens.dart';
import 'language_configuration.dart';
import 'language_configuration_registry.dart';
import 'supports/indent_rules.dart';
import 'supports/indentation_line_processor.dart';

/// The lines that the automatic indentation looks at. They can differ from
/// those of a text, to find the indentation that a change of it would need.
abstract interface class IVirtualModel {
  /// The language of the text.
  String get languageId;

  String getLanguageIdAtPosition(int lineNumber, int column);

  /// The accurate tokens of the line [lineNumber].
  IViewLineTokens getLineTokens(int lineNumber);

  String getLineContent(int lineNumber);
}

/// Shows [model] as it is. A subclass changes some lines.
class const TextVirtualModel(final ITextModel model) implements IVirtualModel {
  @override
  String get languageId => model.languageId;

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) =>
      model.getLanguageIdAtPosition(lineNumber, column);

  @override
  IViewLineTokens getLineTokens(int lineNumber) =>
      (model.tokenization..forceTokenization(lineNumber)).getLineTokens(
        lineNumber,
      );

  @override
  String getLineContent(int lineNumber) => model.getLineContent(lineNumber);
}

/// Shows [_modifiedTokens] instead of the line [_modifiedLineNumber].
class const _ModifiedLineModel(
  super.model,
  final int _modifiedLineNumber,
  final IViewLineTokens _modifiedTokens,
) extends TextVirtualModel {
  @override
  IViewLineTokens getLineTokens(int lineNumber) =>
      lineNumber == _modifiedLineNumber
      ? _modifiedTokens
      : super.getLineTokens(lineNumber);

  @override
  String getLineContent(int lineNumber) => lineNumber == _modifiedLineNumber
      ? _modifiedTokens.lineContent
      : super.getLineContent(lineNumber);
}

/// Adds one step to an indentation, or takes one away.
class const IndentConverter({
  required final int tabSize,
  required final int indentSize,
  required final bool insertSpaces,
}) {
  new fromConfiguration(CursorConfiguration config)
    : this(
        tabSize: config.tabSize,
        indentSize: config.indentSize,
        insertSpaces: config.insertSpaces,
      );

  String shiftIndent(String indentation) =>
      shiftIndentBefore(indentation, indentation.length + 1);

  String unshiftIndent(String indentation) =>
      unshiftIndentBefore(indentation, indentation.length + 1);

  /// The indentation that is one step more than what [line] has before
  /// [column].
  String shiftIndentBefore(String line, int column) {
    // Determine the visible column where the content starts
    final start = cursor_columns.visibleColumnFromColumn(line, column, tabSize);
    return insertSpaces
        ? ' ' * cursor_columns.nextIndentTabStop(start, indentSize)
        : '\t' * (cursor_columns.nextRenderTabStop(start, tabSize) ~/ tabSize);
  }

  /// The indentation that is one step less than what [line] has before
  /// [column].
  String unshiftIndentBefore(String line, int column) {
    // Determine the visible column where the content starts
    final start = cursor_columns.visibleColumnFromColumn(line, column, tabSize);
    return insertSpaces
        ? ' ' * cursor_columns.prevIndentTabStop(start, indentSize)
        : '\t' * (cursor_columns.prevRenderTabStop(start, tabSize) ~/ tabSize);
  }
}

/// The indentation that a line gets from those above it.
class const InheritedIndent(
  final String indentation, {

  /// Whether the line needs one step more than [indentation].
  final bool indents = false,

  /// The line that [indentation] comes from, if there is one.
  final int? lineNumber,
}) {
  /// That of the line [lineNumber] of [model].
  new ofLine(IVirtualModel model, int lineNumber, {bool indents = false})
    : this(
        strings.getLeadingWhitespace(model.getLineContent(lineNumber)),
        indents: indents,
        lineNumber: lineNumber,
      );
}

/// Finds the indentation of lines with the rules of their language. If
/// [_autoIndent] is not [EditorAutoIndentStrategy.full], only
/// [getIndentMetadata] has an answer.
class const AutoIndent(
  final EditorAutoIndentStrategy _autoIndent,
  final ILanguageConfigurationService _languageConfigurationService,
) {
  IndentRulesSupport? _getRules(String languageId) =>
      _autoIndent >= .full ? _getRulesOfLanguage(languageId) : null;

  IndentRulesSupport? _getRulesOfLanguage(String languageId) =>
      _languageConfigurationService
          .getLanguageConfiguration(languageId)
          .indentRulesSupport;

  ProcessedIndentRulesSupport _process(
    IVirtualModel model,
    IndentRulesSupport rules,
  ) => ProcessedIndentRulesSupport(model, rules, _languageConfigurationService);

  /// Get inherited indentation from above lines.
  /// 1. Find the nearest preceding line which doesn't match
  ///    unIndentedLinePattern.
  /// 2. If this line matches indentNextLinePattern or increaseIndentPattern, it
  ///    means that the indent level of [lineNumber] should be 1 greater than
  ///    this line.
  /// 3. If this line doesn't match any indent rules
  ///    a. check whether the line above it matches indentNextLinePattern
  ///    b. If not, the indent level of this line is the result
  ///    c. If so, it means the indent of this line is *temporary*, go upward
  ///       until we find a line whose indent is not temporary (the same workflow
  ///       a -> b -> c).
  /// 4. Otherwise, we fail to get an inherited indent from aboves. Return null
  ///    and we should not touch the indent of [lineNumber]
  ///
  /// This function only return the inherited indent based on above lines, it
  /// doesn't check whether current line should decrease or not.
  InheritedIndent? getInheritIndentForLine(
    IVirtualModel model,
    int lineNumber, {
    bool honorIntentionalIndent = true,
  }) {
    final rules = _getRules(model.languageId);
    if (rules == null) return null;

    // Use no indent if this is the first non-blank line
    if (_isBlankBefore(model, lineNumber)) return const .new('');

    final processed = _process(model, rules);
    final preceding = _getPrecedingValidLine(model, lineNumber, processed);
    if (preceding == null) return null;

    if (processed.shouldIncrease(preceding) ||
        processed.shouldIndentNextLine(preceding)) {
      return .ofLine(model, preceding, indents: true);
    }
    // If the preceding line does not decrease the indentation either, it does
    // not affect the current line, and then we should get a correct inherited
    // indentation from above lines.
    if (processed.shouldDecrease(preceding) || preceding == 1) {
      return .ofLine(model, preceding);
    }

    final previousLine = preceding - 1;
    final previousText = model.getLineContent(previousLine);
    // Each rule goes through the whole line, and most lines fail the first.
    if (rules.shouldIndentNextLine(previousText) &&
        !rules.shouldIncrease(previousText) &&
        !rules.shouldDecrease(previousText)) {
      return .ofLine(model, _findStartOfTemporary(processed, previousLine));
    }

    if (honorIntentionalIndent) return .ofLine(model, preceding);

    // Search from the preceding line until we find one whose indent is not
    // temporary
    for (var i = preceding; i > 0; i--) {
      if (processed.shouldIncrease(i)) {
        return .ofLine(model, i, indents: true);
      }
      if (processed.shouldIndentNextLine(i)) {
        return .ofLine(model, _findStartOfTemporary(processed, i));
      }
      if (processed.shouldDecrease(i)) return .ofLine(model, i);
    }
    return .ofLine(model, 1);
  }

  static bool _isBlankBefore(IVirtualModel model, int lineNumber) {
    for (var i = lineNumber - 1; i > 0; i--) {
      if (model.getLineContent(i).isNotEmpty) return false;
    }
    return true;
  }

  /// Returns the first of the lines up to [lineNumber] that each indent only the
  /// line after them.
  static int _findStartOfTemporary(
    ProcessedIndentRulesSupport processed,
    int lineNumber,
  ) {
    var start = lineNumber;
    while (start > 1 && processed.shouldIndentNextLine(start - 1)) {
      start--;
    }
    return start;
  }

  static final _whitespace = RegExp(r'^\s*$');

  /// Get nearest preceding line which doesn't match unIndentPattern or contains
  /// all whitespace.
  ///
  /// At the boundary of an embedded language it is the last line of the same
  /// one, also if that is not valid. Null if there is none.
  static int? _getPrecedingValidLine(
    IVirtualModel model,
    int lineNumber,
    ProcessedIndentRulesSupport processed,
  ) {
    final languageId = model.getLanguageIdAtPosition(lineNumber, 0);
    int? result;
    for (var i = lineNumber - 1; i >= 1; i--) {
      if (model.getLanguageIdAtPosition(i, 0) != languageId) return result;
      // This comes first because it makes the tokens of the line, and the language
      // of those above can depend on them.
      if (!processed.shouldIgnore(i) &&
          !_whitespace.hasMatch(model.getLineContent(i))) {
        return i;
      }
      result = i;
    }
    return null;
  }

  /// The indentation that fits for the line [lineNumber] by the rules of
  /// [languageId]. Null if there are none for it.
  String? getGoodIndentForLine(
    IVirtualModel model,
    String languageId,
    int lineNumber,
    IndentConverter indentConverter,
  ) {
    final rules = _getRules(languageId);
    if (rules == null) return null;
    final inherited = getInheritIndentForLine(model, lineNumber);
    if (inherited == null) return null;

    bool shouldDecrease() => _process(model, rules).shouldDecrease(lineNumber);

    final inheritLine = inherited.lineNumber;
    if (inheritLine != null &&
        _isWhitespaceBetween(model, inheritLine, lineNumber - 1)) {
      final line = model.getLineContent(inheritLine);
      final enterResult = _languageConfigurationService
          .getLanguageConfiguration(languageId)
          .onEnter(
            _autoIndent,
            previousLineText: '',
            beforeEnterText: line,
            afterEnterText: '',
          );
      if (enterResult != null) {
        var indentation = _withoutEnd(
          strings.getLeadingWhitespace(line),
          enterResult.removeText,
        );
        indentation = switch (enterResult.indentAction) {
          .indent || .indentOutdent => indentConverter.shiftIndent(indentation),
          .outdent => indentConverter.unshiftIndent(indentation),
          .none => indentation,
        };
        if (shouldDecrease()) {
          indentation = indentConverter.unshiftIndent(indentation);
        }
        return strings.getLeadingWhitespace(
          '$indentation${enterResult.appendText}',
        );
      }
    }

    return switch ((inherited.indents, shouldDecrease())) {
      (true, false) => indentConverter.shiftIndent(inherited.indentation),
      (false, true) => indentConverter.unshiftIndent(inherited.indentation),
      (true, true) || (false, false) => inherited.indentation,
    };
  }

  /// Whether the lines from [start] up to [end], without it, are only white
  /// space.
  ///
  /// Upstream means the lines between, but begins with the inherited one. So a
  /// blank line below that one ends the rules for Enter, here as well.
  static bool _isWhitespaceBetween(IVirtualModel model, int start, int end) {
    for (var i = start; i < end; i++) {
      if (!_whitespace.hasMatch(model.getLineContent(i))) return false;
    }
    return true;
  }

  /// The indentation of the line before and of the one after an Enter that
  /// replaces [range]. Null if the language has no rules for it.
  ({String beforeEnter, String afterEnter})? getIndentForEnter(
    ITextModel model,
    Range range,
    IndentConverter indentConverter,
  ) {
    final start = range.startPosition;
    final rules = _getRules(
      model.getLanguageIdAtPosition(start.lineNumber, start.column),
    );
    if (rules == null) return null;

    final context = IndentationContext(
      model,
      range,
      _languageConfigurationService,
    );
    // Before the rest, because it makes the tokens up to the end of the range,
    // and the language of the next line depends on them.
    final afterRangeText = context.afterRangeText;
    // In a line with several languages the indentation stays.
    final currentIndent = isLanguageDifferentFromLineStart(model, start)
        ? strings.getLeadingWhitespace(model.getLineContent(start.lineNumber))
        : null;
    final beforeEnter =
        currentIndent ?? strings.getLeadingWhitespace(context.beforeRangeText);

    final inherited = getInheritIndentForLine(
      _ModifiedLineModel(model, start.lineNumber, context.beforeRangeTokens),
      start.lineNumber + 1,
    );
    if (inherited == null) {
      return (beforeEnter: beforeEnter, afterEnter: beforeEnter);
    }

    var afterEnter = currentIndent ?? inherited.indentation;
    if (inherited.indents) {
      afterEnter = indentConverter.shiftIndent(afterEnter);
    }
    if (rules.shouldDecrease(afterRangeText)) {
      afterEnter = indentConverter.unshiftIndent(afterEnter);
    }
    return (beforeEnter: beforeEnter, afterEnter: afterEnter);
  }

  /// The new indentation of the line if [character] is typed over [range]. Null
  /// if it stays.
  ///
  /// We should always allow intentional indentation. It means, if users change
  /// the indentation of the line and the content of this line doesn't match
  /// decreaseIndentPattern, we should not adjust the indentation.
  String? getIndentActionForType(
    ITextModel model,
    Range range,
    String character,
    IndentConverter indentConverter,
    AutoClosingPairs autoClosingPairs,
  ) {
    if (!(_autoIndent >= .full)) return null;
    final Range(startPosition: start, startLineNumber: lineNumber) = range;
    // This comes before the language at the range, because it makes the tokens
    // of the line.
    if (isLanguageDifferentFromLineStart(model, start)) {
      // This line has mixed languages and indentation rules will not work
      return null;
    }
    final rules = _getRules(
      model.getLanguageIdAtPosition(lineNumber, start.column),
    );
    if (rules == null) return null;

    final context = IndentationContext(
      model,
      range,
      _languageConfigurationService,
    );
    final before = context.beforeRangeText;
    final after = context.afterRangeText;
    final withCharacter = '$before$character$after';

    InheritedIndent? getInherited() => getInheritIndentForLine(
      TextVirtualModel(model),
      lineNumber,
      honorIntentionalIndent: false,
    );

    // If previous content already matches decreaseIndentPattern, it means
    // indentation of this line should already be adjusted. Users might change
    // the indentation by purpose and we should honor that instead of
    // readjusting.
    if (rules.shouldDecrease(withCharacter) &&
        !rules.shouldDecrease('$before$after')) {
      // After typing the character, the content matches decreaseIndentPattern,
      // we should adjust the indent to a good manner.
      return switch (getInherited()) {
        null => null,
        InheritedIndent(indents: true, :final indentation) => indentation,
        InheritedIndent(:final indentation) => indentConverter.unshiftIndent(
          indentation,
        ),
      };
    }

    // The first character of a line below one such as `if (x)`, which opens a
    // bracket and so does not need the indentation of a single statement.
    if (!range.isEmpty ||
        lineNumber == 1 ||
        !(autoClosingPairs.autoClosingPairsOpenByEnd[character]?.isNotEmpty ??
            false) ||
        !_whitespace.hasMatch('$before$after') ||
        !rules.shouldIndentNextLine(model.getLineContent(lineNumber - 1)) ||
        !rules.shouldIncrease(withCharacter)) {
      return null;
    }
    final indentation = getInherited()?.indentation;
    // If the inferred current indentation is not equal to the actual current
    // indentation, then the indentation has been intentionally changed, in that
    // case keep it
    return indentation != null &&
            indentConverter.shiftIndent(indentation) ==
                strings.getLeadingWhitespace(model.getLineContent(lineNumber))
        ? indentation
        : null;
  }

  /// What the rules say about the line [lineNumber] of [model]. Null without
  /// rules or without such a line.
  IndentMetadata? getIndentMetadata(ITextModel model, int lineNumber) =>
      lineNumber < 1 || lineNumber > model.lineCount
      ? null
      : _getRulesOfLanguage(model.languageId)
            ?.getIndentMetadata(model.getLineContent(lineNumber));
}

/// Takes [count] characters away from the end of [indentation].
String _withoutEnd(String indentation, int count) =>
    indentation.clampedSubstring(0, indentation.length - count);
