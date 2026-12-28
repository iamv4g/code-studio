import 'core/position.dart';

abstract interface class IGuidesTextModelPart {
  ActiveIndentGuideInfo getActiveIndentGuide(
    int lineNumber,
    int minLineNumber,
    int maxLineNumber,
  );

  List<int> getLinesIndentGuides(int startLineNumber, int endLineNumber);

  /// Requests the indent guides for the given range of lines.
  /// `result[i]` will contain the indent guides of the `startLineNumber + i`th
  /// line.
  List<List<IndentGuide>> getLinesBracketGuides(
    int startLineNumber,
    int endLineNumber,
    Position? activePosition,
    BracketGuideOptions options,
  );
}

/// The lines that the active indent guide goes along, and its indent.
typedef ActiveIndentGuideInfo = ({
  int startLineNumber,
  int endLineNumber,
  int indent,
});

enum HorizontalGuidesState { disabled, enabledForActive, enabled }

class const BracketGuideOptions({
  required final bool includeInactive,
  required final HorizontalGuidesState horizontalGuides,
  required final bool highlightActive,
});

/// A guide of the indentation or of a pair of brackets in one line. It has either a
/// [visibleColumn] or a [column].
class IndentGuide({
  required final int? visibleColumn,
  required final int? column,

  /// How many guides or pairs are around it, which gives it its color.
  required final int level,

  /// Whether it is that of the cursor.
  required final bool isActive,
  final bool isOfBrackets = true,

  /// If set, this indent guide is a horizontal guide (no vertical part).
  /// It starts at [visibleColumn] and continues until its end column.
  required final IndentGuideHorizontalLine? horizontalLine,

  /// If set, only show this guide for wrapped lines that don't contain this model
  /// column, but are after it.
  required final int? forWrappedLinesAfterColumn,
  required final int? forWrappedLinesBeforeOrAtColumn,
}) {
  this {
    if ((visibleColumn == null) == (column == null)) {
      throw ArgumentError('Either visibleColumn or column must be set');
    }
  }

  /// The classes that upstream gives it.
  String get className => [
    isOfBrackets ? 'bracket-indent-guide' : 'core-guide-indent',
    'lvl-$colorLevel',
    if (isActive) 'indent-active',
  ].join(' ');

  /// [level] with an end, as upstream has it: with 1, 2, 3, 5 or 6 colors these
  /// go on evenly behind it.
  int get colorLevel => level % 30;
}

class const IndentGuideHorizontalLine({
  required final bool top,
  required final int endColumn,
});
