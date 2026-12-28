import 'package:donaco/donaco.dart' show CodeEditor;
import 'package:donaco/view.dart' show OverviewRulerZone, ViewEvent;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/overview_ruler/overview_ruler.dart';

import 'text_canvas.dart';

/// A ruler for the zones of an editor, in the corner of the window, and what it has
/// painted.
class ShownRuler(final WidgetTester _tester) {
  final Finder finder = find.byType(_Ruler);

  /// How often it was painted.
  int paintCount = 0;

  /// What it painted the last time, in logical pixels.
  List<(Rect, Color)> boxes = const [];

  Future<void> show(
    CodeEditor editor,
    List<OverviewRulerZone> zones, {
    double width = 14,
    double height = 240,
    double pixelRatio = 2,
    Widget Function(Widget child) around = _asItIs,
  }) => _tester.pumpWidget(
    Directionality(
      textDirection: .ltr,
      child: MediaQuery(
        data: MediaQueryData(devicePixelRatio: pixelRatio),
        child: around(
          Align(
            alignment: .topLeft,
            child: SizedBox(
              width: width,
              height: height,
              child: _Ruler(
                editor: editor,
                zones: zones,
                onPaint: (ruler) {
                  paintCount++;
                  boxes = paint(ruler);
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );

  static Widget _asItIs(Widget child) => child;

  static List<(Rect, Color)> paint(RenderOverviewRuler ruler) {
    final canvas = _BoxCanvas();
    paintOn(canvas, ruler, .zero);
    return canvas.boxes;
  }

  static void paintOn(
    Canvas canvas,
    RenderOverviewRuler ruler,
    Offset offset,
  ) => ruler.paint(TestRecordingPaintingContext(canvas), offset);

  /// Has it hear [events].
  void tell(List<ViewEvent> events) => _tester
      .renderObject<RenderOverviewRuler>(finder)
      .lineListener
      .handleEvents(events);

  /// The [boxes] after the next frame.
  Future<List<(Rect, Color)>> read() async {
    await _tester.pump();
    return boxes;
  }

  Future<void> hide() => _tester.pumpWidget(const SizedBox());
}

/// Tells when it is painted.
class const _Ruler({
  required super.editor,
  required super.zones,
  required final void Function(RenderOverviewRuler ruler) onPaint,
}) extends OverviewRuler {
  @override
  RenderOverviewRuler createRenderObject(BuildContext context) => _RenderRuler(
    editor,
    zones,
    MediaQuery.devicePixelRatioOf(context),
    onPaint,
  );
}

class _RenderRuler(
  super.editor,
  super.zones,
  super.pixelRatio,
  final void Function(RenderOverviewRuler ruler) _onPaint,
) extends RenderOverviewRuler {
  bool _isAsked = false;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (!_isAsked) {
      _isAsked = true;
      _onPaint(this);
      _isAsked = false;
    }
  }
}

class _BoxCanvas() extends TextCanvas {
  final List<(Rect, Color)> boxes = [];

  @override
  void drawRect(Rect rect, Paint paint) => boxes.add((rect, paint.color));
}
