import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'config/editor_options.dart';
import 'config/font_info.dart';
import 'core/position.dart';
import 'model.dart';
import 'text_model_events.dart';

/// A text that is injected into a line before the character at [offset].
class const LineInjection(final int offset, final InjectedTextOptions options);

/// How a line of the text becomes one or more lines of the view.
///
/// *input*:
/// ```
/// xxxxxxxxxxxxxxxxxxxxxxxxxxx
/// ```
///
/// -> Applying injections `[i...i]`, *inputWithInjections*:
/// ```
/// xxxxxx[iiiiiiiiii]xxxxxxxxxxxxxxxxx[ii]xxxx
/// ```
///
/// -> breaking at offsets `|` in
/// `xxxxxx[iiiiiii|iii]xxxxxxxxxxx|xxxxxx[ii]xxxx|`:
/// ```
/// xxxxxx[iiiiiii
/// iii]xxxxxxxxxxx
/// xxxxxx[ii]xxxx
/// ```
///
/// -> applying wrappedTextIndentLength, *output*:
/// ```
/// xxxxxx[iiiiiii
///    iii]xxxxxxxxxxx
///    xxxxxx[ii]xxxx
/// ```
class const ModelLineProjectionData({
  /// The injected texts, in their order.
  final List<LineInjection> injections = const [],

  /// Refers to offsets after applying injections to the source.
  /// The last break offset indicates the length of the source after applying
  /// injections.
  required final List<int> breakOffsets,

  /// The visible column of each of [breakOffsets]. Not a whole number behind a
  /// character whose width in the font is none.
  required final List<double> breakOffsetsVisibleColumn,
  required final int wrappedTextIndentLength,
}) {
  int get outputLineCount => breakOffsets.length;

  int getMinOutputOffset(int outputLineIndex) =>
      outputLineIndex > 0 ? wrappedTextIndentLength : 0;

  /// Where an output line starts in the text with injected text.
  int _getStartOffset(int outputLineIndex) =>
      outputLineIndex > 0 ? breakOffsets[outputLineIndex - 1] : 0;

  int getLineLength(int outputLineIndex) =>
      breakOffsets[outputLineIndex] -
      _getStartOffset(outputLineIndex) +
      getMinOutputOffset(outputLineIndex);

  int getMaxOutputOffset(int outputLineIndex) => getLineLength(outputLineIndex);

  int translateToInputOffset(int outputLineIndex, int outputOffset) {
    var offset = _toOffsetWithInjections(outputLineIndex, outputOffset);
    if (injections.isEmpty) {
      return offset;
    }
    for (final injection in injections) {
      if (offset <= injection.offset) {
        break;
      }
      // An offset within injected text becomes the one of the text.
      offset = math.max(
        injection.offset,
        offset - injection.options.content.length,
      );
    }
    return offset;
  }

  OutputPosition translateToOutputPosition(
    int inputOffset, [
    PositionAffinity affinity = .none,
  ]) {
    if (injections.isEmpty) {
      return _toOutputPosition(inputOffset, affinity);
    }
    var offset = inputOffset;
    for (final injection in injections) {
      if (inputOffset < injection.offset ||
          affinity != .right && inputOffset == injection.offset) {
        break;
      }
      offset += injection.options.content.length;
    }
    return _toOutputPosition(offset, affinity);
  }

  OutputPosition _toOutputPosition(
    int offsetWithInjections,
    PositionAffinity affinity,
  ) {
    // The first line that ends behind the offset, or that ends at it when the
    // left side counts
    var low = 0;
    var high = breakOffsets.length - 1;
    while (low < high) {
      final mid = (low + high) >> 1;
      final end = breakOffsets[mid];
      if (offsetWithInjections > end ||
          affinity != .left && offsetWithInjections == end) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return OutputPosition(
      low,
      offsetWithInjections - _getStartOffset(low) + getMinOutputOffset(low),
    );
  }

  OutputPosition normalizeOutputPosition(
    int outputLineIndex,
    int outputOffset,
    PositionAffinity affinity,
  ) {
    if (injections.isNotEmpty) {
      final offset = _toOffsetWithInjections(outputLineIndex, outputOffset);
      final normalized = _normalizeAroundInjections(offset, affinity);
      if (normalized != offset) {
        // injected text caused a change
        return _toOutputPosition(normalized, affinity);
      }
    }

    if (affinity == .left &&
        outputLineIndex > 0 &&
        outputOffset == wrappedTextIndentLength) {
      return OutputPosition(
        outputLineIndex - 1,
        getMaxOutputOffset(outputLineIndex - 1),
      );
    }
    if (affinity == .right &&
        outputLineIndex < outputLineCount - 1 &&
        outputOffset == getMaxOutputOffset(outputLineIndex)) {
      return OutputPosition(outputLineIndex + 1, wrappedTextIndentLength);
    }
    return OutputPosition(outputLineIndex, outputOffset);
  }

  int _toOffsetWithInjections(int outputLineIndex, int outputOffset) =>
      outputLineIndex > 0
      ? breakOffsets[outputLineIndex - 1] +
            math.max(0, outputOffset - wrappedTextIndentLength)
      : outputOffset;

  int _normalizeAroundInjections(
    int offsetWithInjections,
    PositionAffinity affinity,
  ) {
    final found = _findInjection(offsetWithInjections);
    if (found == null) {
      return offsetWithInjections;
    }
    final (:index, :start) = found;
    final LineInjection(:offset, :options) = injections[index];
    final end = start + options.content.length;

    switch (affinity) {
      case .none:
        if (offsetWithInjections == end && options.cursorStops._hasRight) {
          return end;
        }
        var result = start;
        if (options.cursorStops._hasLeft) {
          return result;
        }
        for (var i = index - 1; i >= 0 && injections[i].offset == offset; i--) {
          final InjectedTextOptions(:content, :cursorStops) =
              injections[i].options;
          if (cursorStops._hasRight) {
            break;
          }
          result -= content.length;
          if (cursorStops._hasLeft) {
            break;
          }
        }
        return result;
      // Past all injected texts that touch each other
      case .right || .rightOfInjectedText:
        var result = end;
        for (
          var i = index + 1;
          i < injections.length && injections[i].offset == offset;
          i++
        ) {
          result += injections[i].options.content.length;
        }
        return result;
      case .left || .leftOfInjectedText:
        var result = start;
        for (var i = index - 1; i >= 0 && injections[i].offset == offset; i--) {
          result -= injections[i].options.content.length;
        }
        return result;
    }
  }

  /// The options of the injected text at a place of the output, or null if
  /// there is none.
  InjectedTextOptions? getInjectedText(int outputLineIndex, int outputOffset) {
    final found = _findInjection(
      _toOffsetWithInjections(outputLineIndex, outputOffset),
    );
    return found == null ? null : injections[found.index].options;
  }

  /// The first injected text that begins at or before an offset and ends at or
  /// after it, with where it begins.
  ({int index, int start})? _findInjection(int offsetWithInjections) {
    var lengthBefore = 0;
    for (final (index, LineInjection(:offset, :options))
        in injections.indexed) {
      final start = offset + lengthBefore;
      if (start > offsetWithInjections) {
        // All later injected texts have an even larger offset.
        break;
      }
      final length = options.content.length;
      if (offsetWithInjections <= start + length) {
        return (index: index, start: start);
      }
      lengthBefore += length;
    }
    return null;
  }
}

extension on InjectedTextCursorStops {
  bool get _hasRight => this == .right || this == .both;
  bool get _hasLeft => this == .left || this == .both;
}

@immutable
class const OutputPosition(final int outputLineIndex, final int outputOffset) {
  @override
  bool operator ==(Object other) =>
      other is OutputPosition &&
      outputLineIndex == other.outputLineIndex &&
      outputOffset == other.outputOffset;

  @override
  int get hashCode => Object.hash(outputLineIndex, outputOffset);

  @override
  String toString() => '$outputLineIndex:$outputOffset';

  Position toPosition(int baseLineNumber) =>
      Position(baseLineNumber + outputLineIndex, outputOffset + 1);
}

/// The lines whose breaks an [ILineBreaksComputer] finds.
abstract interface class ILineBreaksComputerContext {
  String getLineContent(int lineNumber);

  /// The texts that are injected into the lines [lineNumbers], by their line.
  /// A line without any is not there.
  Map<int, List<LineInjectedText>> getInjectedTexts(List<int> lineNumbers);
}

abstract interface class ILineBreaksComputerFactory {
  ILineBreaksComputer createLineBreaksComputer(
    ILineBreaksComputerContext context, {
    required FontInfo fontInfo,
    required int tabSize,

    /// The column after which lines are wrapped, or -1 to wrap none.
    required int wrappingColumn,
    required WrappingIndent wrappingIndent,
    required WordBreak wordBreak,
    required bool wrapOnEscapedLineFeeds,
    required bool useTwoCellFullwidthCharacters,
  });
}

/// Finds where lines are wrapped, for many lines at once.
abstract interface class ILineBreaksComputer {
  /// Pass in [previousLineBreakData] if the only difference is in breaking
  /// columns!!!
  void addRequest(
    int lineNumber,
    ModelLineProjectionData? previousLineBreakData,
  );

  /// The result for each request, null for a line that is not wrapped.
  List<ModelLineProjectionData?> finalize();
}
