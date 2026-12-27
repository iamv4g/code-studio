import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../coordinates_converter.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../model.dart';
import '../model/text_model.dart';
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

/// All that decorations do to the text of one line of the view, apart from the
/// texts that they add.
@immutable
class const ViewLineDecorations(
  final List<InlineDecoration> _inline, {
  required final EditorTextDirection _textDirection,
  required final bool _hasVariableFonts,
}) {
  @override
  bool operator ==(Object other) =>
      other is ViewLineDecorations &&
      _textDirection == other._textDirection &&
      _hasVariableFonts == other._hasVariableFonts &&
      const ListEquality<InlineDecoration>().equals(_inline, other._inline);

  @override
  int get hashCode => Object.hash(
    _textDirection,
    _hasVariableFonts,
    const ListEquality<InlineDecoration>().hash(_inline),
  );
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

/// The inline decorations of single lines of the view, which stay the same
/// while the view scrolls.
class KeptInlineDecorations(final int _firstLineNumber, int lineCount) {
  final _lines = List<List<InlineDecoration>?>.filled(lineCount, null);
  final _hasVariableFonts = List.filled(lineCount, false);
}

/// Takes the decorations of a range of the view one by one, in their order.
class ViewDecorationsCollector(
  Range viewRange, [

  /// The lines that are known already. Those that are inside of the range are
  /// read from it.
  final KeptInlineDecorations? _kept,

  /// The first line at the end of the range that is not kept, by default its
  /// last one.
  int? keptEnd,
]) {
  final int _startLineNumber = viewRange.startLineNumber;
  final int _endLineNumber = viewRange.endLineNumber;
  final int _keptEnd = keptEnd ?? viewRange.endLineNumber;
  final _decorations = <ViewModelDecoration>[];

  // A line shares the empty list until it has a decoration.
  final _inlineDecorations = List<List<InlineDecoration>>.filled(
    viewRange.endLineNumber - viewRange.startLineNumber + 1,
    const [],
  );
  var _hasInlineDecorations = false;
  final _hasVariableFonts = List.filled(
    viewRange.endLineNumber - viewRange.startLineNumber + 1,
    false,
  );

  /// Whether a line comes from [_kept], so that nothing may be added to it.
  final List<bool>? _isKept = _kept == null
      ? null
      : List.filled(
          viewRange.endLineNumber - viewRange.startLineNumber + 1,
          false,
        );

  this {
    if (_kept case final kept?) {
      final (:first, :end, :delta) = _innerLines(kept);
      for (var i = first; i < end; i++) {
        if (kept._lines[i + delta] case final line?) {
          _isKept![i] = true;
          _inlineDecorations[i] = line;
          _hasVariableFonts[i] = kept._hasVariableFonts[i + delta];
        }
      }
    }
  }

  ViewDecorationsCollection get collection => ViewDecorationsCollection(
    decorations: _decorations,
    inlineDecorations: _inlineDecorations,
    hasVariableFonts: _hasVariableFonts,
  );

  /// The lines that can be kept, and how far they are from those of [kept].
  ///
  /// Not the first and the last line: which decorations a range has there
  /// depends on its columns and on hidden lines above it. And the range can
  /// begin above [kept], in the same wrapped line.
  ({int first, int end, int delta}) _innerLines(KeptInlineDecorations kept) {
    final delta = _startLineNumber - kept._firstLineNumber;
    return (
      first: math.max(1, -delta),
      end: math.min(_keptEnd - _startLineNumber, kept._lines.length - delta),
      delta: delta,
    );
  }

  /// Whether a line has an inline decoration that does not come from [_kept].
  bool get hasInlineDecorations => _hasInlineDecorations;

  /// Puts the lines into [kept], after the last decoration.
  void keepLines(KeptInlineDecorations kept) {
    final (:first, :end, :delta) = _innerLines(kept);
    for (var i = first; i < end; i++) {
      if (_isOpen(i + _startLineNumber)) {
        kept._lines[i + delta] = _inlineDecorations[i];
        kept._hasVariableFonts[i + delta] = _hasVariableFonts[i];
      }
    }
  }

  /// Adds [decoration], which [options] of the text model describe.
  void add(ViewModelDecoration decoration, ModelDecorationOptions options) {
    _decorations.add(decoration);
    final range = decoration.range;
    if (options.inlineClassName case final className?) {
      InlineDecoration? inlineDecoration;
      final last = math.min(_endLineNumber, range.endLineNumber);
      for (
        var line = math.max(_startLineNumber, range.startLineNumber);
        line <= last;
        line++
      ) {
        if (_isOpen(line)) {
          _addToLine(
            line,
            inlineDecoration ??= InlineDecoration(
              range,
              className,
              options.inlineClassNameAffectsLetterSpacing
                  ? .regularAffectingLetterSpacing
                  : .regular,
            ),
            affectsFont: options.affectsFont,
          );
        }
      }
    }
    if (options.beforeContentClassName case final className?) {
      _addAt(range.startPosition, className, .before, options);
    }
    if (options.afterContentClassName case final className?) {
      _addAt(range.endPosition, className, .after, options);
    }
  }

  void _addAt(
    Position position,
    String className,
    InlineDecorationType type,
    ModelDecorationOptions options,
  ) {
    final line = position.lineNumber;
    if (_startLineNumber <= line && line <= _endLineNumber && _isOpen(line)) {
      _addToLine(
        line,
        InlineDecoration(Range.fromPositions(position), className, type),
        affectsFont: options.affectsFont,
      );
    }
  }

  bool _isOpen(int lineNumber) =>
      !(_isKept?[lineNumber - _startLineNumber] ?? false);

  void _addToLine(
    int lineNumber,
    InlineDecoration decoration, {
    required bool affectsFont,
  }) {
    final index = lineNumber - _startLineNumber;
    _inlineDecorations.addAt(index, decoration);
    _hasInlineDecorations = true;
    if (affectsFont) {
      _hasVariableFonts[index] = true;
    }
  }
}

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
    final collector = ViewDecorationsCollector(viewRange);
    for (final modelDecoration in modelDecorations) {
      if (modelDecoration.isVisibleIn(_model)) {
        collector.add(
          getViewModelDecoration(modelDecoration),
          modelDecoration.options,
        );
      }
    }
    return collector.collection;
  }

  void reset() => _decorationsCache.clear();

  /// [decoration] with its place in the view.
  ViewModelDecoration getViewModelDecoration(ModelDecoration decoration) =>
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
