import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart'
    show immutable, mapEquals, protected, setEquals, visibleForTesting;

import '../../../../platform/colors.dart';
import '../../view/rendering_context.dart';
import '../../view/view_overlay.dart';

/// Emphasizes the lines with a cursor.
base mixin _LineHighlight on ViewOverlay {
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
            _Cursors(event.selections) != _cursors ||
        // Its text can end in another row, although there are as many rows: a
        // decoration adds the others. That of a single row cannot.
        event is ViewLinesChangedEvent && event.count > 1 && _isWrapping;
  }

  @override
  bool prepareLines(RenderingContext context) {
    final before = (_lines, _isShownBehindText);
    _cursors = _Cursors(context.viewport.selections);
    _isShownBehindText = _isToBeShownBehindText;
    _lines = _isShown ? _findLines(context.viewport) : const {};
    return !mapEquals(before.$1, _lines) ||
        _lines.isNotEmpty && before.$2 != _isShownBehindText;
  }

  bool get _isShown;

  bool _isShownBehindText = false;
  bool get _isToBeShownBehindText =>
      switch (_options.get(.renderLineHighlight)) {
        .line || .all => true,
        .none || .gutter => false,
      } &&
      !_cursors.hasSelection &&
      _isShownWithFocus;

  bool get _isShownInMargin =>
      switch (_options.get(.renderLineHighlight)) {
        .gutter || .all => true,
        .none || .line => false,
      } &&
      _isShownWithFocus;

  bool get _isShownWithFocus =>
      isFocused || !_options.get(.renderLineHighlightOnlyWhenFocus);

  ComputedEditorOptions get _options => context.configuration.options;
  bool get _isWrapping => _options.get(.layoutInfo).isViewportWrapping;

  Map<int, bool> _findLines(ViewportData viewport) {
    final ViewportData(:startLineNumber, :endLineNumber) = viewport;
    final result = <int, bool>{};
    if (_isWrapping) {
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
        if (_hasBorder) {
          _paintBorder(
            canvas,
            box,
            color.toUi(),
            width: snapLine(theme.type.isHighContrast ? 1 : 2),
          );
        }
      }
    }
  }

  bool get _hasBorder => true;

  /// Whether nothing goes on right of it.
  bool get _hasEnd => true;

  /// Paints lines along the sides of [box], inside of it.
  void _paintBorder(
    Canvas canvas,
    Rect box,
    Color color, {
    required double width,
  }) {
    final Rect(:left, :top, :right, :bottom) = box;
    // One shape, so that a color that shines through is painted once.
    final path = Path()
      ..addRect(.fromLTRB(left, top, right, top + width))
      ..addRect(.fromLTRB(left, bottom - width, right, bottom))
      ..addRect(.fromLTRB(left, top, left + width, bottom));
    if (_hasEnd) {
      path.addRect(.fromLTRB(right - width, top, right, bottom));
    }
    canvas.drawPath(path, Paint()..color = color);
  }
}

/// Emphasizes the lines with a cursor, behind the text.
final class CurrentLineHighlight(super.context)
    extends ViewOverlay
    with _LineHighlight {
  @override
  bool get _isShown => _isShownBehindText;
}

/// Emphasizes the lines with a cursor in the margin, also while something is
/// selected.
final class CurrentLineMarginHighlight(super.context)
    extends MarginOverlay
    with _LineHighlight {
  @override
  bool get _isShown => _isShownInMargin;

  /// With the focus there is none if the line has a color.
  @override
  bool get _hasBorder =>
      !isFocused || context.theme.getColor(kEditorLineHighlight) == null;

  /// Behind the text it goes on, with nothing between them.
  @override
  bool get _hasEnd => !_isShownBehindText;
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
