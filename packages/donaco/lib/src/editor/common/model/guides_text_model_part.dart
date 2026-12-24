import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../base/common/errors.dart';
import '../../../base/common/strings.dart' as strings;
import '../core/cursor_columns.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../languages/language_configuration_registry.dart';
import '../model.dart';
import '../text_model_guides.dart';
import 'text_model_part.dart';
import 'utils.dart';

/// How far the active guide goes in each direction, in lines.
const _kMaxActiveGuideLines = 50000;

/// Computes the vertical and horizontal lines that show the indentation and the
/// pairs of brackets.
class GuidesTextModelPart(
  final ITextModel _textModel,
  final ILanguageConfigurationService _languageConfigurationService,
) extends TextModelPart implements IGuidesTextModelPart {
  _IndentLevels _createIndentLevels() => _IndentLevels(
    _textModel,
    offSide: _languageConfigurationService
        .getLanguageConfiguration(_textModel.languageId)
        .foldingRules
        .offSide,
  );

  void _checkLineNumber(int lineNumber, String name) {
    if (lineNumber < 1 || lineNumber > _textModel.lineCount) {
      throw BugIndicatingError('Illegal value for $name');
    }
  }

  @override
  ActiveIndentGuideInfo getActiveIndentGuide(
    int lineNumber,
    int minLineNumber,
    int maxLineNumber,
  ) {
    assertNotDisposed();
    _checkLineNumber(lineNumber, 'lineNumber');

    final lineCount = _textModel.lineCount;
    final levels = _createIndentLevels();

    // The lines next to this one count even if they are outside of the range.
    final firstLineNumber = math.max(
      math.max(1, lineNumber - _kMaxActiveGuideLines),
      math.min(minLineNumber, lineNumber - 1),
    );
    final lastLineNumber = math.min(
      math.min(lineCount, lineNumber + _kMaxActiveGuideLines),
      math.max(maxLineNumber, lineNumber + 1),
    );

    int findStart(int from, int indent) {
      while (from > firstLineNumber && levels.getLevel(from - 1) >= indent) {
        from--;
      }
      return from;
    }

    int findEnd(int from, int indent) {
      while (from < lastLineNumber && levels.getLevel(from + 1) >= indent) {
        from++;
      }
      return from;
    }

    final indent = levels.getLevel(lineNumber);
    final childIndent = indent + 1;

    final nextLineNumber = lineNumber + 1;
    if (nextLineNumber <= lineCount &&
        levels.getLevel(nextLineNumber) == childIndent) {
      // This is the beginning of a scope, we have special handling here, since
      // we want the child scope indent to be active, not the parent scope
      return (
        startLineNumber: nextLineNumber,
        endLineNumber: findEnd(nextLineNumber, childIndent),
        indent: childIndent,
      );
    }

    final previousLineNumber = lineNumber - 1;
    if (previousLineNumber >= 1 &&
        levels.getLevel(previousLineNumber) == childIndent) {
      // This is the end of a scope, just like above
      return (
        startLineNumber: findStart(previousLineNumber, childIndent),
        endLineNumber: previousLineNumber,
        indent: childIndent,
      );
    }

    if (indent == 0) {
      // No need to continue
      return (
        startLineNumber: lineNumber,
        endLineNumber: lineNumber,
        indent: indent,
      );
    }
    return (
      startLineNumber: findStart(lineNumber, indent),
      endLineNumber: findEnd(lineNumber, indent),
      indent: indent,
    );
  }

  @override
  List<List<IndentGuide>> getLinesBracketGuides(
    int startLineNumber,
    int endLineNumber,
    Position? activePosition,
    BracketGuideOptions options,
  ) {
    final result = [
      for (var i = startLineNumber; i <= endLineNumber; i++) <IndentGuide>[],
    ];

    final bracketPairs = _textModel.bracketPairs
        .getBracketPairsInRangeWithMinIndentation(
          Range(
            startLineNumber,
            1,
            endLineNumber,
            _textModel.getLineMaxColumn(endLineNumber),
          ),
        )
        .toList();

    Range? activeRange;
    if (activePosition != null && bracketPairs.isNotEmpty) {
      final isVisible =
          startLineNumber <= activePosition.lineNumber &&
          activePosition.lineNumber <= endLineNumber;
      // We don't need to query the brackets again if the cursor is in the
      // viewport
      final candidates = isVisible
          ? bracketPairs
          : _textModel.bracketPairs
                .getBracketPairsInRange(Range.fromPositions(activePosition))
                .toList();
      activeRange = candidates
          .lastWhereOrNull(
            (pair) => pair.range.strictContainsPosition(activePosition),
          )
          ?.range;
    }

    final independentColorPoolPerBracketType = _textModel
        .options
        .bracketPairColorizationOptions
        .independentColorPoolPerBracketType;

    for (final pair in bracketPairs) {
      /*


          {
          |
          }

          {
          |
          ----}

        ____{
        |test
        ----}

        renderHorizontalEndLineAtTheBottom:
          {
          |
          |x}
          --
        renderHorizontalEndLineAtTheBottom:
        ____{
        |test
        | x }
        ----
      */
      final closingBracketRange = pair.closingBracketRange;
      if (closingBracketRange == null) {
        continue;
      }

      final isActive = pair.range == activeRange;
      if (!isActive && !options.includeInactive) {
        continue;
      }

      final levelClassName = getBracketGuideClassName(
        independentColorPoolPerBracketType
            ? pair.nestingLevelOfEqualBracketType
            : pair.nestingLevel,
      );
      final className = options.highlightActive && isActive
          ? '$levelClassName $kActiveBracketGuideClassName'
          : levelClassName;

      final start = pair.openingBracketRange.startPosition;
      final end = closingBracketRange.startPosition;

      final horizontalGuides = switch (options.horizontalGuides) {
        .enabled => true,
        .enabledForActive => isActive,
        .disabled => false,
      };

      if (pair.range.isSingleLine) {
        if (horizontalGuides) {
          result[start.lineNumber - startLineNumber].add(
            IndentGuide(
              visibleColumn: null,
              column: pair.openingBracketRange.endColumn,
              className: className,
              horizontalLine: IndentGuideHorizontalLine(
                top: false,
                endColumn: end.column,
              ),
              forWrappedLinesAfterColumn: null,
              forWrappedLinesBeforeOrAtColumn: null,
            ),
          );
        }
        continue;
      }

      final endVisibleColumn = _getVisibleColumn(end);
      final startVisibleColumn = _getVisibleColumn(start);
      final guideVisibleColumn = math.min(
        math.min(startVisibleColumn, endVisibleColumn),
        pair.minVisibleColumnIndentation + 1,
      );

      final hasTextBeforeClosingBracket =
          strings.firstNonWhitespaceIndex(
            _textModel.getLineContent(end.lineNumber),
          ) <
          end.column - 1;

      final guideStart = math.max(start.lineNumber, startLineNumber);
      // Upstream leaves out the last line that was asked for, also when the pair
      // ends below it.
      final guideEnd = math.min(
        end.lineNumber - (hasTextBeforeClosingBracket ? 0 : 1),
        endLineNumber,
      );
      for (var line = guideStart; line <= guideEnd; line++) {
        result[line - startLineNumber].add(
          IndentGuide(
            visibleColumn: guideVisibleColumn,
            column: null,
            className: className,
            horizontalLine: null,
            forWrappedLinesAfterColumn: line == start.lineNumber
                ? start.column
                : null,
            forWrappedLinesBeforeOrAtColumn: line == end.lineNumber
                ? end.column
                : null,
          ),
        );
      }

      if (!horizontalGuides) {
        continue;
      }
      void addHorizontalLine(int line, int endColumn, {required bool top}) =>
          result[line - startLineNumber].add(
            IndentGuide(
              visibleColumn: guideVisibleColumn,
              column: null,
              className: className,
              horizontalLine: IndentGuideHorizontalLine(
                top: top,
                endColumn: endColumn,
              ),
              forWrappedLinesAfterColumn: null,
              forWrappedLinesBeforeOrAtColumn: null,
            ),
          );
      if (start.lineNumber >= startLineNumber &&
          startVisibleColumn > guideVisibleColumn) {
        addHorizontalLine(start.lineNumber, start.column, top: false);
      }
      if (end.lineNumber <= endLineNumber &&
          endVisibleColumn > guideVisibleColumn) {
        addHorizontalLine(
          end.lineNumber,
          end.column,
          top: !hasTextBeforeClosingBracket,
        );
      }
    }

    for (final guides in result) {
      // Those without a visible column come first.
      mergeSort(
        guides,
        compare: (a, b) =>
            (a.visibleColumn ?? -1).compareTo(b.visibleColumn ?? -1),
      );
    }
    return result;
  }

  int _getVisibleColumn(Position position) =>
      visibleColumnFromColumn(
        _textModel.getLineContent(position.lineNumber),
        position.column,
        _textModel.options.tabSize,
      ) +
      1;

  @override
  List<int> getLinesIndentGuides(int startLineNumber, int endLineNumber) {
    assertNotDisposed();
    _checkLineNumber(startLineNumber, 'startLineNumber');
    _checkLineNumber(endLineNumber, 'endLineNumber');

    final levels = _createIndentLevels();
    return [
      for (var line = startLineNumber; line <= endLineNumber; line++)
        levels.getLevel(line),
    ];
  }
}

/// Computes how many guides the lines of a text have.
class _IndentLevels(
  final ITextModel _textModel, {
  required final bool offSide,
}) {
  final int _tabSize = _textModel.options.tabSize;
  final int _indentSize = _textModel.options.indentSize;

  // The next lines with text around the blank line that was asked for last.
  // Without one the line is outside of the text, and its indentation -1.
  int _lineAbove = 0;
  int _indentAbove = -1;
  int _lineBelow = 0;
  int _indentBelow = -1;

  int getLevel(int lineNumber) {
    final indent = _computeIndent(lineNumber);
    if (indent >= 0) {
      // This line has content (besides whitespace)
      // Use the line's indent
      return _levelsIn(indent);
    }

    if (lineNumber <= _lineAbove || lineNumber >= _lineBelow) {
      _findContentAround(lineNumber);
    }
    if (_indentAbove == -1 || _indentBelow == -1) {
      // At the top or bottom of the file
      return 0;
    }
    if (_indentAbove < _indentBelow) {
      // we are inside the region above
      return 1 + _indentAbove ~/ _indentSize;
    }
    if (_indentAbove == _indentBelow || offSide) {
      // we are in between two regions, or have the same level as the region
      // below
      return _levelsIn(_indentBelow);
    }
    // we are inside the region that ends below
    return 1 + _indentBelow ~/ _indentSize;
  }

  /// The number of indentations in [indent], also the last one that has only a
  /// part of it.
  int _levelsIn(int indent) => (indent + _indentSize - 1) ~/ _indentSize;

  /// Returns -1 for a blank line.
  int _computeIndent(int lineNumber) =>
      computeIndentLevel(_textModel.getLineContent(lineNumber), _tabSize);

  void _findContentAround(int lineNumber) {
    _indentAbove = -1;
    _lineAbove = lineNumber;
    while (_indentAbove == -1 && --_lineAbove >= 1) {
      _indentAbove = _computeIndent(_lineAbove);
    }

    final lineCount = _textModel.lineCount;
    _indentBelow = -1;
    _lineBelow = lineNumber;
    while (_indentBelow == -1 && ++_lineBelow <= lineCount) {
      _indentBelow = _computeIndent(_lineBelow);
    }
  }
}

/// The class of the guide of the pair of brackets around the cursor.
const kActiveBracketGuideClassName = 'indent-active';

/// The classes of the guide of a pair of brackets with [level] pairs around it.
String getBracketGuideClassName(int level) =>
    // To support a dynamic amount of colors up to 6 colors,
    // we use a number that is a lcm of all numbers from 1 to 6.
    'bracket-indent-guide lvl-${level % 30}';
