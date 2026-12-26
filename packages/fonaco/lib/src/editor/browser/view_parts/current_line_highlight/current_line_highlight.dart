import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart'
    show immutable, mapEquals, protected, setEquals, visibleForTesting;

import '../../../../platform/colors.dart';
import '../../view/rendering_context.dart';
import '../../view/view_overlay.dart';

/// Emphasizes the lines with a cursor, behind the text.
class CurrentLineHighlight(super.context) extends ViewOverlay {
  /// What the lines were highlighted for the last time.
  _Cursors _cursors = _Cursors(const []);

  /// The lines in view that are highlighted, each with whether a cursor is in it.
  /// The others are parts of the same line of the text.
  @visibleForTesting
  Map<int, bool> get lines => _lines;
  Map<int, bool> _lines = const {};

  /// The first and the last part of each wrapped line with a cursor. A scroll
  /// does not change them, however many there are.
  List<(int, int)>? _wrappedLines;

  @override
  @protected
  bool concerns(ViewEvent event) {
    if (event is! ViewScrollChangedEvent) {
      _wrappedLines = null;
    }
    return super.concerns(event) ||
        event is ViewCursorStateChangedEvent &&
            _Cursors(event.selections) != _cursors;
  }

  @override
  bool prepareLines(RenderingContext context) {
    final before = _lines;
    _cursors = _Cursors(context.viewport.selections);
    _lines = _isShown ? _findLines(context.viewport) : const {};
    return !mapEquals(before, _lines);
  }

  bool get _isShown {
    final options = context.configuration.options;
    return switch (options.get(.renderLineHighlight)) {
          .line || .all => true,
          .none || .gutter => false,
        } &&
        !_cursors.hasSelection &&
        (isFocused || !options.get(.renderLineHighlightOnlyWhenFocus));
  }

  Map<int, bool> _findLines(ViewportData viewport) {
    final ViewportData(:startLineNumber, :endLineNumber) = viewport;
    final result = <int, bool>{};
    if (context.configuration.options.get(.layoutInfo).isViewportWrapping) {
      for (final (first, last) in _wrappedLines ??= _findWrappedLines()) {
        // A line of the text can have any number of parts.
        for (
          var i = math.max(first, startLineNumber);
          i <= math.min(last, endLineNumber);
          i++
        ) {
          result[i] = false;
        }
      }
    }
    for (final lineNumber in _cursors.lineNumbers) {
      if (startLineNumber <= lineNumber && lineNumber <= endLineNumber) {
        result[lineNumber] = true;
      }
    }
    return result;
  }

  List<(int, int)> _findWrappedLines() {
    final ViewModel(:coordinatesConverter, :model) = context.viewModel;
    final textLines = {
      for (final lineNumber in _cursors.lineNumbers)
        coordinatesConverter
            .convertViewPositionToModelPosition(Position(lineNumber, 1))
            .lineNumber,
    };
    int viewLineOf(int textLine, int column) => coordinatesConverter
        .convertModelPositionToViewPosition(Position(textLine, column))
        .lineNumber;
    return [
      for (final textLine in textLines)
        (
          viewLineOf(textLine, 1),
          viewLineOf(textLine, model.getLineMaxColumn(textLine)),
        ),
    ];
  }

  @override
  void paintLine(Canvas canvas, int lineNumber, Rect box) {
    final hasCursor = _lines[lineNumber];
    if (hasCursor == null) {
      return;
    }
    final theme = context.theme;
    final active = theme.getColor(kEditorLineHighlight);
    final inactive = theme.getColor(kEditorInactiveLineHighlight);
    if (isFocused ? active ?? inactive : inactive case final color?) {
      canvas.drawRect(box, Paint()..color = color.toUi());
    }
    if (hasCursor &&
        (active == null ||
            active.isTransparent ||
            theme.value.defines(kEditorLineHighlightBorder))) {
      if (theme.getColor(kEditorLineHighlightBorder) case final color?) {
        final width = theme.type.isHighContrast ? 1.0 : 2.0;
        canvas.drawRect(
          box.deflate(width / 2),
          Paint()
            ..style = .stroke
            ..strokeWidth = width
            ..color = color.toUi(),
        );
      }
    }
  }
}

/// What of the cursors decides which lines are highlighted.
@immutable
class _Cursors(List<Selection> selections) {
  final Set<int> lineNumbers = {
    for (final Selection(:positionLineNumber) in selections) positionLineNumber,
  };
  final bool hasSelection = selections.any((it) => !it.isEmpty);

  @override
  bool operator ==(Object other) =>
      other is _Cursors &&
      hasSelection == other.hasSelection &&
      setEquals(lineNumbers, other.lineNumbers);

  @override
  int get hashCode =>
      Object.hash(hasSelection, Object.hashAllUnordered(lineNumbers));
}
