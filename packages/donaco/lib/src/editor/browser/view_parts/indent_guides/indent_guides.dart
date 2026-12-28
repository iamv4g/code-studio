import 'dart:math' as math;

import '../../../common/config/editor_options.dart';
import '../../../common/core/position.dart';
import '../../../common/text_model_guides.dart';
import '../../../common/view_model/view_model_impl.dart';

extension GuidesInView on ViewModel {
  /// The guide of the indentation around the cursor, for the lines from
  /// [startLineNumber] to [endLineNumber]. Null if none is highlighted.
  ActiveIndentGuideInfo? findActiveIndentGuide(
    int startLineNumber,
    int endLineNumber, {
    required Position cursor,
    required EditorGuidesOptions options,
  }) => !options.indentation || options.highlightActiveIndentation == .off
      ? null
      : getActiveIndentGuide(
          cursor.lineNumber,
          startLineNumber,
          // With the next line it goes on through injected text at the end of a line,
          // which can be wrapped into a line of its own.
          math.min(endLineNumber + 1, lineCount),
        );

  /// The guides of each line from [startLineNumber] to [endLineNumber], from the
  /// left to the right. [cursor] is where the first cursor is.
  List<List<IndentGuide>> getGuides(
    int startLineNumber,
    int endLineNumber, {
    required Position cursor,
    required EditorGuidesOptions options,
  }) {
    final EditorGuidesOptions(
      :bracketPairs,
      :indentation,
      :highlightActiveIndentation,
    ) = options;
    final ofBrackets = bracketPairs == .none
        ? null
        : getBracketGuidesInRangeByLine(
            startLineNumber,
            endLineNumber,
            cursor,
            BracketGuideOptions(
              highlightActive: options.highlightActiveBracketPair,
              horizontalGuides: switch (options.bracketPairsHorizontal) {
                .none => .disabled,
                .active => .enabledForActive,
                .all => .enabled,
              },
              includeInactive: bracketPairs == .all,
            ),
          );
    if (!indentation) {
      return ofBrackets ??
          [for (var i = startLineNumber; i <= endLineNumber; i++) const []];
    }

    final levels = getLinesIndentGuides(startLineNumber, endLineNumber);
    final active = findActiveIndentGuide(
      startLineNumber,
      endLineNumber,
      cursor: cursor,
      options: options,
    );
    final indentSize = model.options.indentSize;
    final result = <List<IndentGuide>>[];
    for (final (i, levelCount) in levels.indexed) {
      final lineNumber = startLineNumber + i;
      final brackets = ofBrackets?[i] ?? const [];
      final activeLevel =
          active != null &&
              active.startLineNumber <= lineNumber &&
              lineNumber <= active.endLineNumber &&
              (brackets.isEmpty || highlightActiveIndentation == .always)
          ? active.indent - 1
          : null;
      final guides = <IndentGuide>[];
      var next = 0;
      for (var level = 0; level < levelCount; level++) {
        final column = level * indentSize + 1;
        // Those without a visible column come first.
        while (next < brackets.length &&
            (brackets[next].visibleColumn ?? 0) < column) {
          guides.add(brackets[next++]);
        }
        // A guide of brackets takes the place of one of the indentation.
        if (next < brackets.length &&
            brackets[next].visibleColumn == column &&
            brackets[next].horizontalLine == null) {
          continue;
        }
        guides.add(
          IndentGuide(
            visibleColumn: column,
            column: null,
            level: level,
            isActive: level == activeLevel,
            isOfBrackets: false,
            horizontalLine: null,
            forWrappedLinesAfterColumn: null,
            forWrappedLinesBeforeOrAtColumn: null,
          ),
        );
      }
      result.add(guides..addAll(brackets.skip(next)));
    }
    return result;
  }
}
