import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../base/common/errors.dart';
import '../../../base/common/strings.dart' as strings;
import '../core/cursor_columns.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../languages/language_configuration_registry.dart';
import '../model.dart';
import '../text_model_events.dart';
import '../text_model_guides.dart';
import 'mirror_text_model.dart';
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
  final _keptIndents = _KeptIndents();

  /// Has to be called after each change of the text, before anybody hears of it.
  void handleDidChangeContent(ModelContentChangedEvent change) =>
      _keptIndents.acceptChange(change);

  _IndentLevels _createIndentLevels() => _IndentLevels(
    _textModel,
    _keptIndents..prepareFor(_textModel),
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
    final TextModelResolvedOptions(:tabSize, :indentSize) = _textModel.options;
    final key = (
      lineNumber: lineNumber,
      versionId: _textModel.versionId,
      tabSize: tabSize,
      indentSize: indentSize,
      offSide: levels.offSide,
    );
    var block = _activeBlock;
    if (block == null || block.key != key) {
      block = _activeBlock = _findActiveBlock(key, levels);
    }

    // The lines next to this one count even if they are outside of the range.
    return block.within(
      math.max(
        math.max(1, lineNumber - _kMaxActiveGuideLines),
        math.min(minLineNumber, lineNumber - 1),
      ),
      math.min(
        math.min(lineCount, lineNumber + _kMaxActiveGuideLines),
        math.max(maxLineNumber, lineNumber + 1),
      ),
      levels,
    );
  }

  /// The block whose active guide was asked for last. It stays the same while the
  /// view scrolls, also when the cursor is thousands of lines away.
  _ActiveBlock? _activeBlock;

  _ActiveBlock _findActiveBlock(_ActiveBlockKey key, _IndentLevels levels) {
    final lineNumber = key.lineNumber;
    final indent = levels.getLevel(lineNumber);
    final childIndent = indent + 1;

    final nextLineNumber = lineNumber + 1;
    if (nextLineNumber <= _textModel.lineCount &&
        levels.getLevel(nextLineNumber) == childIndent) {
      // This is the beginning of a scope, we have special handling here, since
      // we want the child scope indent to be active, not the parent scope
      return _ActiveBlock(key, nextLineNumber, indent: childIndent);
    }

    final previousLineNumber = lineNumber - 1;
    if (previousLineNumber >= 1 &&
        levels.getLevel(previousLineNumber) == childIndent) {
      // This is the end of a scope, just like above
      return _ActiveBlock(key, previousLineNumber, indent: childIndent);
    }

    return _ActiveBlock(key, lineNumber, indent: indent);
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

      final level = independentColorPoolPerBracketType
          ? pair.nestingLevelOfEqualBracketType
          : pair.nestingLevel;
      final isHighlighted = options.highlightActive && isActive;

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
              level: level,
              isActive: isHighlighted,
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
            level: level,
            isActive: isHighlighted,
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
              level: level,
              isActive: isHighlighted,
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

/// All that decides which block has the active guide.
typedef _ActiveBlockKey = ({
  int lineNumber,
  int versionId,
  int tabSize,
  int indentSize,
  bool offSide,
});

/// The lines around the cursor whose guide is highlighted, as far as they were
/// followed until now.
class _ActiveBlock(
  final _ActiveBlockKey key,
  int lineNumber, {
  required final int indent,
}) {
  int _start = lineNumber;
  int _end = lineNumber;

  /// Whether the block is known not to go on above [_start], and below [_end].
  /// Without an indentation nobody asks how far it goes.
  bool _hasStart = indent == 0;
  bool _hasEnd = indent == 0;

  /// The part of it from [first] to [last], which have the line that it was found
  /// from between them.
  ActiveIndentGuideInfo within(int first, int last, _IndentLevels levels) {
    while (!_hasStart && _start > first) {
      if (levels.getLevel(_start - 1) >= indent) {
        _start--;
      } else {
        _hasStart = true;
      }
    }
    while (!_hasEnd && _end < last) {
      if (levels.getLevel(_end + 1) >= indent) {
        _end++;
      } else {
        _hasEnd = true;
      }
    }
    return (
      startLineNumber: math.max(_start, first),
      endLineNumber: math.min(_end, last),
      indent: indent,
    );
  }
}

/// Computes how many guides the lines of a text have.
class _IndentLevels(
  final ITextModel _textModel,
  final _KeptIndents _keptIndents, {
  required final bool offSide,
}) {
  final int _indentSize = _textModel.options.indentSize;

  // The next lines with text around the blank line that was asked for last.
  // Without one the line is outside of the text, and its indentation -1.
  int _lineAbove = 0;
  int _indentAbove = -1;
  int _lineBelow = 0;
  int _indentBelow = -1;

  int getLevel(int lineNumber) {
    final indent = _indentOf(lineNumber);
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
  int _indentOf(int lineNumber) => _keptIndents.getOf(_textModel, lineNumber);

  void _findContentAround(int lineNumber) {
    _indentAbove = -1;
    _lineAbove = lineNumber;
    while (_indentAbove == -1 && --_lineAbove >= 1) {
      _indentAbove = _indentOf(_lineAbove);
    }

    final lineCount = _textModel.lineCount;
    _indentBelow = -1;
    _lineBelow = lineNumber;
    while (_indentBelow == -1 && ++_lineBelow <= lineCount) {
      _indentBelow = _indentOf(_lineBelow);
    }
  }
}

/// The indentations of the lines around those that were asked for last.
///
/// To read a line costs much more in a text that was edited often, and the guides
/// ask for the same lines after each letter.
class _KeptIndents() {
  static const _maxLines = 2000;

  int _versionId = 0;
  int _tabSize = 0;

  /// The line of the first one in [_indents].
  int _first = 1;

  /// Null for a line that was not read, and -1 for a blank one.
  final List<int?> _indents = [];

  /// Forgets all if somebody asks between a change of the text and its event, or with
  /// another size of a tab.
  void prepareFor(ITextModel model) {
    final versionId = model.versionId;
    final tabSize = model.options.tabSize;
    if (versionId != _versionId || tabSize != _tabSize) {
      _indents.clear();
      _versionId = versionId;
      _tabSize = tabSize;
    }
  }

  void acceptChange(ModelContentChangedEvent event) {
    final ModelContentChangedEvent(:changes, :versionId) = event;
    if (_versionId != versionId - 1) {
      _indents.clear();
    } else if (_indents.isNotEmpty) {
      changes.forEach(_acceptChange);
    }
    _versionId = versionId;
  }

  void _acceptChange(ModelContentChange change) {
    final Range(:startLineNumber, :endLineNumber) = change.range;
    final inserted = change.lines.eolCount;
    final start = startLineNumber - _first;
    final end = endLineNumber - _first;
    if (start >= _indents.length) {
      return;
    }
    if (end < 0) {
      _first += inserted - (end - start);
    } else if (start == end && inserted == 0) {
      _indents[start] = null;
    } else if (start >= 0 &&
        end < _indents.length &&
        _indents.length + inserted <= _maxLines) {
      _indents.replaceRange(
        start,
        end + 1,
        Iterable.generate(inserted + 1, (_) => null),
      );
    } else {
      _indents.clear();
    }
  }

  int getOf(ITextModel model, int lineNumber) {
    var index = lineNumber - _first;
    if (index.isNegative || index >= _indents.length) {
      index = _makeRoomFor(lineNumber);
    }
    return _indents[index] ??= computeIndentLevel(
      model.getLineContent(lineNumber),
      _tabSize,
    );
  }

  /// Returns the index of the line in [_indents].
  int _makeRoomFor(int lineNumber) {
    final index = lineNumber - _first;
    if (index >= _maxLines || _indents.length - index > _maxLines) {
      _indents.clear();
    }
    if (_indents.isEmpty) {
      _first = lineNumber;
      _indents.add(null);
      return 0;
    }
    if (index.isNegative) {
      // As many again, so that going up line by line does not move them each time.
      final added = math.min(
        math.max(-index, _indents.length),
        math.min(_first - 1, _maxLines - _indents.length),
      );
      _indents.insertAll(0, Iterable.generate(added, (_) => null));
      _first -= added;
      return lineNumber - _first;
    }
    _indents.addAll(
      Iterable.generate(index + 1 - _indents.length, (_) => null),
    );
    return index;
  }
}
