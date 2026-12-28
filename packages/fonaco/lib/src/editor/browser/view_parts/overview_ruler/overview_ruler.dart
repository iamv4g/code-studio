import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../../platform/colors.dart';

/// Stands for the whole text of [editor], from its first line at the top to its last
/// one at the bottom, and shows where the [zones] are in it.
///
/// It is not the ruler under the scrollbar, and the editor does not know of it: who
/// needs one puts it where it belongs, such as beside two editors that are compared. It
/// takes all the room that it gets. Without an open text it is empty.
class const OverviewRuler({
  required final CodeEditor editor,

  /// Their lines are those of the view, and stay the same numbers when the text changes.
  /// Another list gives others; what changes within the list is not seen.
  required final List<OverviewRulerZone> zones,
  super.key,
}) extends LeafRenderObjectWidget {
  @override
  RenderOverviewRuler createRenderObject(BuildContext context) =>
      RenderOverviewRuler(
        editor,
        zones,
        MediaQuery.devicePixelRatioOf(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderOverviewRuler renderObject,
  ) => renderObject
    ..editor = editor
    ..zones = zones
    ..pixelRatio = MediaQuery.devicePixelRatioOf(context);
}

class RenderOverviewRuler(
  var CodeEditor _editor,
  var List<OverviewRulerZone> _zones,
  var double _pixelRatio,
) extends RenderBox {
  @visibleForTesting
  late final ViewEventHandler lineListener = _LineListener(
    _movesLines,
    _onLinesMoved,
  );

  /// Whose lines it listens to, while it is on the screen.
  ViewModel? _viewModel;
  final _editorListeners = DisposableStore();

  /// Of the layout, when the zones were painted the last time.
  int? _lineHeightChangeCount;

  late OverviewZoneManager _zoneManager = _createZoneManager();

  /// One for each list: it keeps the numbers of the colors, so that otherwise the zones
  /// before would decide which of the new ones is in front.
  OverviewZoneManager _createZoneManager() => OverviewZoneManager(
    (lineNumber) => _editor.viewModel.viewLayout
        .getVerticalOffsetForLineNumber(lineNumber)
        .toDouble(),
  )..setZones(_zones);

  set editor(CodeEditor value) {
    if (value == _editor) {
      return;
    }
    if (attached) {
      _leaveEditor();
    }
    _editor = value;
    if (attached) {
      _listenToEditor();
    }
    markNeedsPaint();
  }

  set zones(List<OverviewRulerZone> value) {
    if (!identical(value, _zones)) {
      _zones = value;
      _zoneManager = _createZoneManager();
      markNeedsPaint();
    }
  }

  set pixelRatio(double value) {
    if (value != _pixelRatio) {
      _pixelRatio = value;
      markNeedsPaint();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listenToEditor();
    // The lines may have moved in between.
    markNeedsPaint();
  }

  @override
  void detach() {
    _leaveEditor();
    super.detach();
  }

  @override
  void dispose() {
    _editorListeners.dispose();
    lineListener.dispose();
    super.dispose();
  }

  void _listenToEditor() {
    _editorListeners
      ..add(
        _editor.onDidChangeText.listen((_) {
          _listenToLines(_editor.viewModel);
          markNeedsPaint();
        }),
      )
      ..add(_editor.onDidDispose.listen((_) => markNeedsPaint()));
    _listenToLines(_editor.viewModel);
  }

  void _leaveEditor() {
    _editorListeners.clear();
    _listenToLines(null);
  }

  /// Each text of an editor has a view model of its own.
  void _listenToLines(ViewModel? viewModel) {
    _viewModel?.removeViewEventHandler(lineListener);
    _viewModel = viewModel?..addViewEventHandler(lineListener);
  }

  bool _movesLines(ViewEvent event) => switch (event) {
    ViewFlushedEvent() ||
    ViewLineMappingChangedEvent() ||
    ViewLinesInsertedEvent() ||
    ViewLinesDeletedEvent() ||
    ViewZonesChangedEvent() ||
    ViewConfigurationChangedEvent() ||
    ViewScrollChangedEvent(
      source: ScrollEvent(scrollHeightChanged: true),
    ) => true,
    // Decorations can have given other heights to lines, with no more room in all.
    ViewDecorationsChangedEvent() =>
      _viewModel!.viewLayout.lineHeightChangeCount != _lineHeightChangeCount,
    _ => false,
  };

  void _onLinesMoved() {
    if (_zones.isNotEmpty) {
      markNeedsPaint();
    }
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  /// What lies over it or beside it, such as a slider, moves without it.
  @override
  bool get isRepaintBoundary => true;

  /// So that who puts it somewhere hears of the mouse on it.
  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_zones.isEmpty || !_editor.hasOpenText) {
      return;
    }
    final ViewLayout(:scrollHeight, :lineHeightChangeCount) =
        _editor.viewModel.viewLayout;
    _lineHeightChangeCount = lineHeightChangeCount;
    _zoneManager
      ..setDomWidth(size.width)
      ..setDomHeight(size.height)
      ..setOuterHeight(scrollHeight.toDouble())
      ..setLineHeight(_editor.getOption(.lineHeight).toDouble())
      // Always, for it has the places computed again: lines can have moved while all
      // sizes are the same.
      ..pixelRatio = _pixelRatio;

    // Two rulers beside each other can meet within a pixel of the screen. It belongs to
    // one of them then, instead of a part of it to each, which would be a paler line.
    final paint = Paint()..isAntiAlias = false;
    for (final ColorZone(:from, :to, :colorId) in _join(
      _zoneManager.resolveColorZones(),
    )) {
      if (_parse(_zoneManager.getColor(colorId)) case final color?) {
        context.canvas.drawRect(
          Rect.fromLTRB(
            offset.dx,
            // In a ruler that is less high than a zone at least is
            offset.dy + math.max(0, from) / _pixelRatio,
            offset.dx + size.width,
            offset.dy + to / _pixelRatio,
          ),
          paint..color = color.toUi(),
        );
      }
    }
  }

  /// Makes one place of those that have the same color and touch each other. A color that
  /// lets something shine through would be stronger where they overlap.
  static Iterable<ColorZone> _join(List<ColorZone> places) sync* {
    ColorZone? last;
    for (final place in places) {
      if (last == null) {
        last = place;
      } else if (place.colorId == last.colorId && place.from <= last.to) {
        last = ColorZone(last.from, math.max(last.to, place.to), last.colorId);
      } else {
        yield last;
        last = place;
      }
    }
    if (last != null) {
      yield last;
    }
  }

  /// Null if [text] is no color.
  static EditorColor? _parse(String text) {
    try {
      return .parse(text);
    } on FormatException {
      return null;
    }
  }
}

/// Calls [_onLinesMoved] when [_movesLines] says of an event that lines of the view can
/// stand elsewhere.
class _LineListener(
  final bool Function(ViewEvent event) _movesLines,
  final void Function() _onLinesMoved,
) extends ViewEventHandler {
  @override
  void handleEvents(List<ViewEvent> events) {
    if (events.any(_movesLines)) {
      _onLinesMoved();
    }
  }
}
