import 'dart:math' as math;

import '../../../../base/common/char_code.dart';
import '../../../../base/common/strings.dart';
import '../../../../base/common/uint.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/core/ranges/offset_range.dart';
import '../../../common/view_layout/view_line_renderer.dart';
import '../../../common/view_layout/view_lines_viewport_data.dart';

extension WhitespaceSigns on RenderLineInput {
  /// The offsets of the spaces and tabs that have a sign with [mode].
  ///
  /// [selected] tells for [RenderWhitespace.selection] what of the line is
  /// selected, in the order of the text, see [SelectedParts.findSelectedParts].
  List<int> findWhitespace(
    RenderWhitespace mode, {
    List<OffsetRange> selected = const [],
  }) {
    final text = lineContent;
    final end = stopRenderingLineAfter == -1
        ? text.length
        : math.min(stopRenderingLineAfter, text.length);
    final result = <int>[];
    void addFrom(int start, int end, {bool Function(int offset)? where}) {
      for (var i = math.max(start, fauxIndentLength); i < end; i++) {
        final char = text.codeUnitAt(i);
        if ((char == CharCode.space || char == CharCode.tab) &&
            (where == null || where(i))) {
          result.add(i);
        }
      }
    }

    switch (mode) {
      case .none:
        break;
      case .all:
        addFrom(0, end);
      case .selection:
        // Selections can overlap: with `multiCursorMergeOverlapping` off, or when they
        // touch at an injected text and the line is wrapped inside it.
        var next = 0;
        for (final OffsetRange(:start, :endExclusive) in selected) {
          addFrom(math.max(start, next), math.min(endExclusive, end));
          next = math.max(next, endExclusive);
        }
      case .trailing:
        // The line of the text goes on in the next one.
        if (!continuesWithWrappedLine) {
          addFrom(lastNonWhitespaceIndex(text) + 1, end);
        }
      case .boundary:
        final first = firstNonWhitespaceIndex(text);
        final last = lastNonWhitespaceIndex(text);
        bool isSpace(int offset) =>
            offset >= 0 &&
            offset < end &&
            text.codeUnitAt(offset) == CharCode.space;
        addFrom(
          0,
          end,
          where: (i) {
            if (!isSpace(i)) {
              return true;
            }
            // A single one between two words has no sign, also where the line is
            // wrapped between them.
            if (first <= i && i <= last) {
              return isSpace(i - 1) || isSpace(i + 1);
            }
            return !(continuesWithWrappedLine && i == end - 1) ||
                isSpace(i - 1) ||
                i > 0 && text.codeUnitAt(i - 1) == CharCode.tab;
          },
        );
    }
    return result;
  }
}

extension SelectedParts on ViewportData {
  /// What is selected of each line in view, in the order of the text. A line that
  /// is selected to its end, or on from its start, has a part without that border,
  /// and a line without a selection is left out.
  Map<int, List<OffsetRange>> findSelectedParts() {
    final result = <int, List<OffsetRange>>{};
    for (final selection in selections) {
      if (selection.isEmpty) {
        continue;
      }
      final last = math.min(selection.endLineNumber, endLineNumber);
      for (
        var i = math.max(selection.startLineNumber, startLineNumber);
        i <= last;
        i++
      ) {
        final start = i == selection.startLineNumber
            ? selection.startColumn - 1
            : 0;
        final end = i == selection.endLineNumber
            ? selection.endColumn - 1
            : kMaxSafeSmallInteger;
        if (start < end) {
          (result[i] ??= []).add(OffsetRange(start, end));
        }
      }
    }
    // The first selection can stand behind the others.
    for (final parts in result.values) {
      parts.sort((a, b) => a.start - b.start);
    }
    return result;
  }
}
