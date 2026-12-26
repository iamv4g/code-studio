import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show immutable, setEquals;

import '../../../../platform/colors.dart';
import '../../view/rendering_context.dart';
import '../../view/view_overlay.dart';

/// Emphasizes the lines with a cursor, behind the text.
class CurrentLineHighlight(super.context) extends ViewOverlay {
  /// What the lines were highlighted for the last time.
  _Cursors _cursors = _Cursors(const []);

  /// The lines of the view that are highlighted, each with whether a cursor is in
  /// it. The others are parts of the same line of the text.
  Map<int, bool> _lines = const {};

  @override
  bool handleEvent(ViewEvent event) =>
      super.handleEvent(event) ||
      event is ViewCursorStateChangedEvent &&
          _Cursors(event.selections) != _cursors;

  @override
  void prepareRender(RenderingContext context) {
    super.prepareRender(context);
    _cursors = _Cursors(context.viewport.selections);
    _lines = _isShown ? _findLines() : const {};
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

  Map<int, bool> _findLines() {
    final result = <int, bool>{};
    if (context.configuration.options.get(.layoutInfo).isViewportWrapping) {
      final ViewModel(:coordinatesConverter, :model) = context.viewModel;
      for (final lineNumber in _cursors.lineNumbers) {
        final Position(lineNumber: textLine) = coordinatesConverter
            .convertViewPositionToModelPosition(Position(lineNumber, 1));
        final [first, last] = [
          for (final column in [1, model.getLineMaxColumn(textLine)])
            coordinatesConverter
                .convertModelPositionToViewPosition(Position(textLine, column))
                .lineNumber,
        ];
        for (var i = first; i <= last; i++) {
          result[i] = false;
        }
      }
    }
    for (final lineNumber in _cursors.lineNumbers) {
      result[lineNumber] = true;
    }
    return result;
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
