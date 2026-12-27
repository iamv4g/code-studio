@TestOn('vm')
library;

import 'package:donaco/view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_zones/zone_widgets.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

/// Counts what happens to the widget in a zone.
class const _Probe(
  final String name, {
  required final Map<String, int> counts,
  final Widget? child,
}) extends StatefulWidget {
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState() extends State<_Probe> {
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

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  final counts = <String, int>{};
  setUp(counts.clear);

  Widget probe(BuildContext context, ViewZone zone) => _Probe(
    '${zone.content}',
    counts: counts,
    child: SizedBox.expand(key: ValueKey(zone.content)),
  );

  /// Shows an editor of 400 by 240 pixels, with lines of 24 pixels.
  Future<void> show(
    WidgetTester tester, {
    ZoneWidgetBuilder? builder,
    ZoneWidgetBuilder? marginBuilder,
    int lineCount = 1000,
  }) async {
    editor = TestEditor(List.filled(lineCount, 'x' * 100).join('\n'));
    addTearDown(editor.dispose);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Align(
          alignment: .topLeft,
          child: SizedBox(
            width: 400,
            height: 240,
            child: EditorViewport(
              view: editor.view,
              configuration: editor.configuration,
              zoneBuilder: builder ?? probe,
              zoneMarginBuilder: marginBuilder,
            ),
          ),
        ),
      ),
    );
  }

  List<ViewZone> add(List<ViewZone> zones) {
    editor.view.zones.changeZones((change) => zones.forEach(change.add));
    return zones;
  }

  Finder at(Object content) =>
      find.byKey(ValueKey<Object?>(content), skipOffstage: false);
  int count(String what) => counts[what] ?? 0;

  testWidgets('a zone in view has its widget in the same frame', (
    tester,
  ) async {
    await show(tester);
    add([
      ViewZone(afterLineNumber: 2, height: const .lines(2), content: 'a'),
      ViewZone(afterLineNumber: 500, content: 'far'),
    ]);
    await tester.pump();
    final layout = editor.configuration.options.get(.layoutInfo);
    expect(
      tester.getRect(at('a')),
      Rect.fromLTWH(
        layout.contentLeft.toDouble(),
        48,
        (layout.contentWidth - layout.verticalScrollbarWidth).toDouble(),
        48,
      ),
    );
    expect(at('far'), findsNothing);
    expect(counts, {
      'a made': 1,
      'a built': 1,
      'a laid out': 1,
      'a painted': 1,
    });
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('scrolling only moves what is in view', (tester) async {
    await show(tester);
    add([
      for (var line = 1; line <= 1000; line++)
        ViewZone(afterLineNumber: line, content: line),
    ]);
    await tester.pump();
    // Five lines with their zones
    expect(
      [for (var i = 1; i <= 7; i++) count('$i made')],
      [
        1, 1, 1, 1, 1, 0, 0, //
      ],
    );
    var paints = 0;
    editor.view.textLayer.addListener(() => paints++);
    editor.layout.setScrollPosition(.immediate, scrollTop: 10);
    await tester.pump();
    expect(tester.getTopLeft(at(2)).dy, 62);
    expect(counts.keys.where((it) => it.startsWith('2 ')).toSet(), {
      '2 made', '2 built', '2 laid out', '2 painted', //
    });
    expect(
      [count('2 built'), count('2 laid out'), count('2 painted')],
      [
        1, 1, 1, //
      ],
    );
    expect(paints, 1);

    editor.layout.setScrollPosition(.immediate, scrollTop: 24000);
    await tester.pump();
    expect([count('2 gone'), count('501 made')], [1, 1]);
    expect(counts.keys.where((it) => it.endsWith('made')), hasLength(10));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
