import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../coordinates_converter.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../model.dart';
import '../model_line_projection_data.dart';
import 'view_model_decoration.dart';

enum InlineDecorationType {
  regular,
  before,
  after,
  regularAffectingLetterSpacing,

  /// A decoration that covers no character, yet is rendered as an element of
  /// its own.
  ///
  /// Used for injected text that only reserves horizontal space, without
  /// content but with a width: there is no character to decorate, so the width
  /// comes from the decoration's class instead. Unlike [before] and [after],
  /// this is not a pseudo element attached to a surrounding decoration, but the
  /// injected content itself.
  widthOnly,
}

/// A decoration of the text itself, with its place in the view.
@immutable
class const InlineDecoration(
  final Range range,
  final String inlineClassName,
  final InlineDecorationType type,
) {
  @override
  bool operator ==(Object other) =>
      other is InlineDecoration &&
      range == other.range &&
      inlineClassName == other.inlineClassName &&
      type == other.type;

  @override
  int get hashCode => Object.hash(range, inlineClassName, type);

  @override
  String toString() => '$range $inlineClassName ${type.name}';
}

/// The decorations in a range of lines of the view.
class const ViewDecorationsCollection({
  /// The decorations in the range of lines (ungrouped).
  required final List<ViewModelDecoration> decorations,

  /// The inline decorations, for each line in the range of lines.
  required final List<List<InlineDecoration>> inlineDecorations,

  /// Whether the decorations affect the fonts, for each line.
  required final List<bool> hasVariableFonts,
});

/// Finds the decorations of the text in a range of the view.
///
/// It keeps the place of each decoration in the view until [reset], which has
/// to be called when decorations change or lines are wrapped or folded in
/// another way.
class InlineModelDecorationsComputer(
  /// Gets the decorations of the text for a range of the view.
  final List<ModelDecoration> Function(
    Range viewRange, {
    required bool onlyMinimapDecorations,
  })
  _getModelDecorations,
  final ITextModel _model,
  final ICoordinatesConverter _coordinatesConverter,
) {
  final Map<String, ViewModelDecoration> _decorationsCache = {};

  /// The inline decorations of a line of the text, for each of its lines in the
  /// view.
  List<List<InlineDecoration>> getInlineDecorations(int modelLineNumber) =>
      getDecorations(
        _coordinatesConverter.convertModelRangeToViewRange(
          Range(
            modelLineNumber,
            1,
            modelLineNumber,
            _model.getLineMaxColumn(modelLineNumber),
          ),
        ),
      ).inlineDecorations;

  ViewDecorationsCollection getDecorations(
    Range viewRange, {
    bool onlyMinimapDecorations = false,
  }) => getDecorationsFromModelDecorations(
    viewRange,
    _getModelDecorations(
      viewRange,
      onlyMinimapDecorations: onlyMinimapDecorations,
    ),
  );

  /// Like [getDecorations], for the model decorations of [viewRange] that the
  /// caller has already read.
  ViewDecorationsCollection getDecorationsFromModelDecorations(
    Range viewRange,
    List<ModelDecoration> modelDecorations,
  ) {
    final Range(:startLineNumber, :endLineNumber) = viewRange;
    final lineCount = endLineNumber - startLineNumber + 1;
    final decorations = <ViewModelDecoration>[];
    // A line shares the empty list until it has a decoration.
    final inlineDecorations = List<List<InlineDecoration>>.filled(
      lineCount,
      const [],
    );
    final hasVariableFonts = List.filled(lineCount, false);

    for (final modelDecoration in modelDecorations) {
      if (!modelDecoration.isVisibleIn(_model)) {
        continue;
      }
      final decoration = _getViewModelDecoration(modelDecoration);
      decorations.add(decoration);

      final range = decoration.range;
      final options = modelDecoration.options;
      if (options.inlineClassName case final className?) {
        final inlineDecoration = InlineDecoration(
          range,
          className,
          options.inlineClassNameAffectsLetterSpacing
              ? .regularAffectingLetterSpacing
              : .regular,
        );
        final last = math.min(endLineNumber, range.endLineNumber);
        for (
          var i = math.max(startLineNumber, range.startLineNumber);
          i <= last;
          i++
        ) {
          inlineDecorations.addAt(i - startLineNumber, inlineDecoration);
          if (options.affectsFont) {
            hasVariableFonts[i - startLineNumber] = true;
          }
        }
      }
      if (options.beforeContentClassName case final className?
          when startLineNumber <= range.startLineNumber &&
              range.startLineNumber <= endLineNumber) {
        final index = range.startLineNumber - startLineNumber;
        inlineDecorations.addAt(
          index,
          InlineDecoration(
            Range.fromPositions(range.startPosition),
            className,
            .before,
          ),
        );
        if (options.affectsFont) {
          hasVariableFonts[index] = true;
        }
      }
      if (options.afterContentClassName case final className?
          when startLineNumber <= range.endLineNumber &&
              range.endLineNumber <= endLineNumber) {
        final index = range.endLineNumber - startLineNumber;
        inlineDecorations.addAt(
          index,
          InlineDecoration(
            Range.fromPositions(range.endPosition),
            className,
            .after,
          ),
        );
        if (options.affectsFont) {
          hasVariableFonts[index] = true;
        }
      }
    }

    return ViewDecorationsCollection(
      decorations: decorations,
      inlineDecorations: inlineDecorations,
      hasVariableFonts: hasVariableFonts,
    );
  }

  void reset() => _decorationsCache.clear();

  ViewModelDecoration _getViewModelDecoration(ModelDecoration decoration) =>
      _decorationsCache[decoration.id] ??= ViewModelDecoration(
        _getViewRange(decoration),
        decoration.options,
      );

  Range _getViewRange(ModelDecoration decoration) {
    final range = decoration.range;
    if (!decoration.options.isWholeLine) {
      // For backwards compatibility reasons, we want injected text before any
      // decoration. Thus, move decorations to the right.
      return _coordinatesConverter.convertModelRangeToViewRange(
        range,
        affinity: .right,
      );
    }
    return Range.fromPositions(
      _coordinatesConverter.convertModelPositionToViewPosition(
        Position(range.startLineNumber, 1),
        affinity: .left,
        belowHiddenRanges: true,
      ),
      _coordinatesConverter.convertModelPositionToViewPosition(
        Position(
          range.endLineNumber,
          _model.getLineMaxColumn(range.endLineNumber),
        ),
        affinity: .right,
      ),
    );
  }
}

/// The decorations of the texts that are injected into a line.
extension InjectedTextInlineDecorations on ModelLineProjectionData {
  /// The inline decorations for each output line, of which the first one is the
  /// line [baseViewLineNumber] of the view. Without injected text the result is
  /// empty.
  List<List<InlineDecoration>> getInlineDecorations(int baseViewLineNumber) {
    if (injections.isEmpty) {
      return const [];
    }
    final result = List<List<InlineDecoration>>.filled(
      breakOffsets.length,
      const [],
    );
    var injectedLengthBefore = 0;
    var index = 0;
    var lineStart = 0;
    for (
      var outputLineIndex = 0;
      outputLineIndex < breakOffsets.length;
      outputLineIndex++
    ) {
      final lineEnd = breakOffsets[outputLineIndex];
      final isLastLine = outputLineIndex == breakOffsets.length - 1;
      for (; index < injections.length; index++) {
        final LineInjection(:offset, :options) = injections[index];
        final length = options.content.length;
        final start = offset + injectedLengthBefore;
        final end = start + length;
        final isWidthOnly = length == 0 && options.widthInEm != null;
        if (start > lineEnd ||
            (isWidthOnly && start == lineEnd && !isLastLine)) {
          // Injected text only starts in later wrapped lines.
          break;
        }
        if (options.inlineClassName case final className?) {
          final indent = getMinOutputOffset(outputLineIndex);
          final startColumn = math.max(start - lineStart, 0) + indent + 1;
          final endColumn = math.min(end, lineEnd) - lineStart + indent + 1;
          if (startColumn != endColumn || isWidthOnly) {
            final viewLineNumber = baseViewLineNumber + outputLineIndex;
            result.addAt(
              outputLineIndex,
              InlineDecoration(
                Range(viewLineNumber, startColumn, viewLineNumber, endColumn),
                className,
                isWidthOnly
                    ? .widthOnly
                    : options.inlineClassNameAffectsLetterSpacing
                    ? .regularAffectingLetterSpacing
                    : .regular,
              ),
            );
          }
        }
        if (end > lineEnd) {
          // Injected text breaks into next line, process it again
          break;
        }
        injectedLengthBefore += length;
      }
      lineStart = lineEnd;
    }
    return result;
  }
}

extension on List<List<InlineDecoration>> {
  /// Adds [decoration] to the list at [index], in place of the constant one that
  /// the lines without decorations share.
  void addAt(int index, InlineDecoration decoration) {
    final line = this[index];
    if (line.isEmpty) {
      this[index] = [decoration];
    } else {
      line.add(decoration);
    }
  }
}
