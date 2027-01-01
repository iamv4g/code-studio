import 'package:donaco/donaco.dart' show FindBoxButton;
import 'package:flutter/widgets.dart';

/// The sign of [button], 16 by 16 pixels.
class const FindBoxIcon(
  final FindBoxButton button, {
  required final Color color,
  final bool isOn = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 16,
    child: switch (button) {
      .matchCase => _text('Aa'),
      .wholeWord => _text('ab', decoration: .underline),
      .regex => _text('.*'),
      .preserveCase => _text('AB'),
      _ => CustomPaint(painter: _Strokes(button, color, isOn: isOn)),
    },
  );

  Widget _text(String text, {TextDecoration? decoration}) => Center(
    child: Text(
      text,
      textScaler: .noScaling,
      softWrap: false,
      overflow: .visible,
      style: TextStyle(
        fontSize: 11,
        height: 1,
        color: color,
        decoration: decoration,
        decorationColor: color,
      ),
    ),
  );
}

class const _Strokes(
  final FindBoxButton button,
  final Color color, {
  required final bool isOn,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = 1.1
      ..strokeCap = .round
      ..strokeJoin = .round;
    final fill = Paint()..color = color;
    void line(List<Offset> points) =>
        canvas.drawPath(Path()..addPolygon(points, false), stroke);
    void arrow() =>
        line(const [Offset(10, 3.5), Offset(12.5, 3.5), Offset(12.5, 7)]);
    switch (button) {
      case .toggleReplace when isOn:
        line(const [Offset(4, 6), Offset(8, 10), Offset(12, 6)]);
      case .toggleReplace:
        line(const [Offset(6, 4), Offset(10, 8), Offset(6, 12)]);
      case .previous:
        line(const [Offset(8, 13), Offset(8, 3)]);
        line(const [Offset(4, 7), Offset(8, 3), Offset(12, 7)]);
      case .next:
        line(const [Offset(8, 3), Offset(8, 13)]);
        line(const [Offset(4, 9), Offset(8, 13), Offset(12, 9)]);
      case .inSelection:
        line(const [Offset(3, 4), Offset(13, 4)]);
        line(const [Offset(3, 8), Offset(13, 8)]);
        line(const [Offset(3, 12), Offset(9, 12)]);
      case .close:
        line(const [Offset(4, 4), Offset(12, 12)]);
        line(const [Offset(12, 4), Offset(4, 12)]);
      case .replace:
        canvas
          ..drawRect(const .fromLTWH(2.5, 2, 5, 4), stroke)
          ..drawRect(const .fromLTWH(8.5, 9.5, 5.5, 4.5), fill);
        arrow();
      case .replaceAll:
        canvas
          ..drawRect(const .fromLTWH(2.5, 2, 5, 4), stroke)
          ..drawRect(const .fromLTWH(8.5, 9.5, 5.5, 4.5), fill)
          ..drawRect(const .fromLTWH(1.5, 9.5, 5.5, 4.5), fill);
        arrow();
      case .matchCase || .wholeWord || .regex || .preserveCase:
        break; // Letters.
    }
  }

  @override
  bool shouldRepaint(_Strokes old) =>
      old.button != button || old.color != color || old.isOn != isOn;
}
