import 'package:flutter/widgets.dart';

/// Counts what happens to it, such as the widget in a zone.
class const Probe(
  final String name, {
  required final Map<String, int> counts,
  final Widget? child,
}) extends StatefulWidget {
  @override
  State<Probe> createState() => _ProbeState();
}

class _ProbeState() extends State<Probe> {
  void _count(String what) => widget.counts.update(
    '${widget.name} $what',
    (count) => count + 1,
    ifAbsent: () => 1,
  );

  @override
  void initState() {
    super.initState();
    _count('made');
  }

  @override
  void dispose() {
    _count('gone');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _count('built');
    return LayoutBuilder(
      builder: (_, constraints) {
        _count('laid out');
        return CustomPaint(
          painter: _Painter(() => _count('painted')),
          child: widget.child,
        );
      },
    );
  }
}

class _Painter(final void Function() _onPaint) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => _onPaint();

  @override
  bool shouldRepaint(_Painter oldDelegate) => false;

  @override
  bool? hitTest(Offset position) => false;
}
