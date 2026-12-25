import 'dart:math' as math;

import '../config/editor_configuration.dart';
import '../coordinates_converter.dart';
import '../core/range.dart';
import '../model.dart';
import 'inline_decorations.dart';
import 'view_model_decoration.dart';
import 'view_model_lines.dart';

/// The decorations of the text in the view of one editor.
///
/// It keeps those of the last viewport, until [reset].
class ViewModelDecorations({
  required final int _editorId,
  required final ITextModel _model,
  required final IEditorConfiguration _configuration,
  required final IViewModelLines _lines,
  required final ICoordinatesConverter _coordinatesConverter,
}) {
  late final _computer = InlineModelDecorationsComputer(
    _getModelDecorations,
    _model,
    _coordinatesConverter,
  );

  ({Range viewRange, ViewDecorationsCollection decorations})? _viewport;
  _WiderRange? _widerRange;

  /// Has to be called when the decorations change, or where the lines are.
  void reset() {
    _computer.reset();
    _viewport = null;
    _widerRange = null;
  }

  bool get _filterOutValidation {
    final options = _configuration.options;
    return switch (options.get(.renderValidationDecorations)) {
      .editable => options.get(.readOnly),
      .on => false,
      .off => true,
    };
  }

  bool get _filterFontDecorations =>
      !_configuration.options.get(.allowVariableFonts);

  List<ModelDecoration> _getModelDecorations(
    Range viewRange, {
    bool onlyMinimapDecorations = false,
  }) => _lines.getDecorationsInRange(
    viewRange,
    ownerId: _editorId,
    filterOutValidation: _filterOutValidation,
    filterFontDecorations: _filterFontDecorations,
    onlyMinimapDecorations: onlyMinimapDecorations,
    onlyMarginDecorations: false,
  );

  List<ViewModelDecoration> getMinimapDecorationsInRange(Range viewRange) =>
      _computer
          .getDecorations(viewRange, onlyMinimapDecorations: true)
          .decorations;

  ViewDecorationsCollection getDecorationsOnLine(
    int lineNumber, {
    bool onlyMinimapDecorations = false,
  }) => _computer.getDecorations(
    _getLinesRange(lineNumber, lineNumber),
    onlyMinimapDecorations: onlyMinimapDecorations,
  );

  Range _getLinesRange(int from, int to) => Range(
    from,
    _lines.getViewLineMinColumn(from),
    to,
    _lines.getViewLineMaxColumn(to),
  );

  ViewDecorationsCollection getDecorationsViewportData(Range viewRange) {
    if (_viewport case (viewRange: final cached, :final decorations)
        when cached == viewRange) {
      return decorations;
    }
    final decorations = _computer.getDecorationsFromModelDecorations(
      viewRange,
      _readWiderRange(viewRange) ?? _getModelDecorations(viewRange),
    );
    _viewport = (viewRange: viewRange, decorations: decorations);
    return decorations;
  }

  /// Scrolling asks for the decorations of a different viewport on every frame. So when only the viewport moved
  /// since the last query, this reads the model decorations of a range one viewport height beyond each side of it,
  /// and answers the next viewports inside that range from them, without querying the model again.
  /// Returns the model decorations of [viewRange], or null to read them from the model for exactly [viewRange]:
  /// after decorations or the line mapping changed (typing), so that changes don't pay for the wider range.
  List<ModelDecoration>? _readWiderRange(Range viewRange) {
    final modelRange = _lines.getDecorationsModelRange(viewRange);
    if (modelRange == null) {
      return null;
    }
    final filters = (
      validation: _filterOutValidation,
      fonts: _filterFontDecorations,
    );
    if (_widerRange case final widerRange?
        when widerRange.covers(modelRange, filters)) {
      return widerRange.getDecorationsInRange(modelRange);
    }
    final Range(:startLineNumber, :endLineNumber) = viewRange;
    final previous = _viewport?.viewRange;
    if (previous == null ||
        startLineNumber > previous.endLineNumber ||
        endLineNumber < previous.startLineNumber) {
      // Something changed since the last query, or the viewport jumped by more than its height.
      return null;
    }
    final lineCount = endLineNumber - startLineNumber + 1;
    final widerViewRange = _getLinesRange(
      math.max(1, startLineNumber - lineCount),
      math.min(_lines.viewLineCount, endLineNumber + lineCount),
    );
    final widerModelRange = _lines.getDecorationsModelRange(widerViewRange);
    if (widerModelRange == null || !widerModelRange.containsRange(modelRange)) {
      _widerRange = null;
      return null;
    }
    final widerRange = _widerRange = _WiderRange(
      _model,
      widerModelRange,
      _getModelDecorations(widerViewRange),
      filters,
    );
    return widerRange.getDecorationsInRange(modelRange);
  }
}

typedef _Filters = ({bool validation, bool fonts});

/// The model decorations of a model range, from which those of the model ranges inside it are read without querying the model.
/// Like the decorations of the last viewport, these are not refreshed when the model moves its tracked ranges, which it does
/// without notifying, and which render nothing.
class _WiderRange(
  final ITextModel _model,
  final Range _range,
  final List<ModelDecoration> _decorations,
  final _Filters _filters,
) {
  final int _versionId = _model.versionId;

  /// Whether these can tell the decorations of [range]: the model's text did not change since they were read
  /// (edits notify decoration changes only after the content change), they were read with the same [filters],
  /// and [range] is inside the range they were read for.
  bool covers(Range range, _Filters filters) =>
      _model.versionId == _versionId &&
      filters == _filters &&
      _range.containsRange(range);

  /// The decorations that the model returns for [range], a range this [covers], in the same order:
  /// those that intersect or touch it. Null when the model's sources of decorations could disagree on it.
  List<ModelDecoration>? getDecorationsInRange(Range range) {
    final start = range.startPosition;
    final end = range.endPosition;
    final endsInsideLine = end.column < _model.getLineMaxColumn(end.lineNumber);
    final result = <ModelDecoration>[];
    for (final decoration in _decorations) {
      final decorationStart = decoration.range.startPosition;
      final decorationEnd = decoration.range.endPosition;
      if (end.isBefore(decorationStart) || decorationEnd.isBefore(start)) {
        continue;
      }
      if (endsInsideLine && decorationStart == end) {
        // Bracket pair colorization stops at the first node that reaches the end of the range,
        // so it may leave out a bracket that starts exactly there (at a wrapped line's end).
        return null;
      }
      if (decorationEnd == start && !decoration.range.isEmpty) {
        // Font token decorations leave out those that end exactly at the start of the range.
        return null;
      }
      result.add(decoration);
    }
    return result;
  }
}
