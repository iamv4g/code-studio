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

/// A guide has either a [visibleColumn] or a [column].
class IndentGuide({
  required final int? visibleColumn,
  required final int? column,
  required final String className,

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
}

class const IndentGuideHorizontalLine({
  required final bool top,
  required final int endColumn,
});
