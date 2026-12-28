import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../common/config/editor_layout_info.dart';
import '../editor_widgets.dart';

enum OverlayCorner { topRight, bottomRight, topCenter }

/// Where an [OverlayWidget] stands in the editor.
@immutable
sealed class const OverlayWidgetPlace() {
  /// In a corner. Those with a [stackOrdinal] stand there one behind the other, the
  /// smallest one at the edge. One without stands at the edge too.
  const factory corner(OverlayCorner corner, {int? stackOrdinal}) =
      OverlayWidgetCorner;

  /// At a place counted from the corner of the editor.
  const factory at({required double left, required double top}) =
      OverlayWidgetOffset;
}

class const OverlayWidgetCorner(
  final OverlayCorner corner, {
  final int? stackOrdinal,
}) extends OverlayWidgetPlace {
  @override
  bool operator ==(Object other) =>
      other is OverlayWidgetCorner &&
      corner == other.corner &&
      stackOrdinal == other.stackOrdinal;

  @override
  int get hashCode => Object.hash(corner, stackOrdinal);
}

class const OverlayWidgetOffset({
  required final double left,
  required final double top,
}) extends OverlayWidgetPlace {
  @override
  bool operator ==(Object other) =>
      other is OverlayWidgetOffset && left == other.left && top == other.top;

  @override
  int get hashCode => Object.hash(left, top);
}

/// Something at a place of the editor that does not scroll with the text, such as the
/// box for a search.
class OverlayWidget({
  /// Without one it is not shown.
  OverlayWidgetPlace? place,

  /// How wide the text has to be at least, in pixels, so that all of the widget can be
  /// scrolled into view.
  double minContentWidth = 0,
  super.overflowsEditor,
  super.content,
}) extends EditorWidget {
  OverlayWidgetPlace? _place = place;
  double _minContentWidth = minContentWidth;

  OverlayWidgetPlace? get place => _place;
  set place(OverlayWidgetPlace? value) {
    if (value != _place) {
      _place = value;
      hasMoved();
    }
  }

  double get minContentWidth => _minContentWidth;
  set minContentWidth(double value) {
    if (value != _minContentWidth) {
      _minContentWidth = value;
      hasMoved();
    }
  }
}

/// The widgets at places of an editor.
class OverlayWidgets() extends EditorWidgets<OverlayWidget> {
  double _minWidth = 0;

  @override
  void update(Iterable<OverlayWidget> widgets) {
    var minWidth = 0.0;
    for (final OverlayWidget(:_minContentWidth) in all) {
      minWidth = math.max(minWidth, _minContentWidth);
    }
    // Another text has not heard of it yet.
    if (minWidth != 0 || _minWidth != 0) {
      _minWidth = minWidth;
      viewModel?.viewLayout.overlayWidgetsMinWidth = minWidth;
    }
  }

  /// The corners of the widgets with these places and sizes, counted from the corner
  /// of an editor with [layoutInfo].
  static List<({double left, double top})> placeAll(
    List<({OverlayWidgetPlace place, double width, double height})> widgets,
    EditorLayoutInfo layoutInfo,
  ) {
    final EditorLayoutInfo(
      width: editorWidth,
      :height,
      :verticalScrollbarWidth,
      :horizontalScrollbarHeight,
      minimap: EditorMinimapLayoutInfo(:minimapLeft, :minimapWidth),
    ) = layoutInfo;
    // The minimap can be on the left side.
    final (left, right) = minimapLeft == 0
        ? (minimapWidth, editorWidth - verticalScrollbarWidth)
        : (0, minimapLeft);
    final inOrder = [for (var i = 0; i < widgets.length; i++) i];
    mergeSort(
      inOrder,
      compare: (a, b) =>
          _ordinalOf(widgets[a].place).compareTo(_ordinalOf(widgets[b].place)),
    );
    final result = List.filled(widgets.length, (left: 0.0, top: 0.0));
    final stacks = List.filled(OverlayCorner.values.length, 0.0);
    for (final i in inOrder) {
      final (:place, width: widgetWidth, height: widgetHeight) = widgets[i];
      switch (place) {
        case OverlayWidgetOffset(:final left, :final top):
          result[i] = (left: left, top: top);
        case OverlayWidgetCorner(:final corner, :final stackOrdinal):
          var distance = 0.0;
          if (stackOrdinal != null) {
            distance = stacks[corner.index];
            stacks[corner.index] += widgetHeight;
          }
          result[i] = (
            left: corner == .topCenter
                ? (left + right - widgetWidth) / 2
                : editorWidth -
                      2 * verticalScrollbarWidth -
                      minimapWidth -
                      widgetWidth,
            top: corner == .bottomRight
                ? height -
                      2 * horizontalScrollbarHeight -
                      widgetHeight -
                      distance
                : distance,
          );
      }
    }
    return result;
  }

  static int _ordinalOf(OverlayWidgetPlace place) => switch (place) {
    OverlayWidgetCorner(:final stackOrdinal?) => stackOrdinal,
    _ => 0,
  };
}
