@TestOn('vm')
library;

import 'package:donaco/donaco.dart' show Range;
import 'package:donaco/view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/editor_input.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_zones/zone_widgets.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';
import '../../../../support/test_input.dart';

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

  /// The focus of the text, and that of something outside of the editor.
  late FocusNode text;
  late FocusNode outside;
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
    text = FocusNode(debugLabel: 'text');
    addTearDown(text.dispose);
    outside = FocusNode(debugLabel: 'outside');
    addTearDown(outside.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: MediaQuery.fromView(
          view: tester.view,
          child: FocusScope(
            child: Stack(
              alignment: .topLeft,
              children: [
                Focus(focusNode: outside, child: const SizedBox()),
                EditorInput(
                  editor: TestCommandEditor(editor),
                  viewModel: editor.viewModel,
                  commands: TestCommands(editor),
                  view: editor.view,
                  clipboard: TestClipboard(),
                  keyBindings: kTestKeyBindings,
                  focusNode: text,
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
              ],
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

  void scrollTo(double top) =>
      editor.layout.setScrollPosition(.immediate, scrollTop: top);
  void fold(List<Range> ranges) => editor.viewModel.setHiddenAreas(ranges);

  group('a widget that is kept', () {
    testWidgets('has its state while it is out of view, and stands still', (
      tester,
    ) async {
      final tickers = <Object?, bool>{};
      await show(
        tester,
        builder: (context, zone) => _Probe(
          '${zone.content}',
          counts: counts,
          child: Builder(
            builder: (context) {
              tickers[zone.content] = TickerMode.valuesOf(context).enabled;
              return SizedBox(key: ValueKey(zone.content));
            },
          ),
        ),
      );
      add([
        ViewZone(afterLineNumber: 1, content: 'kept', keepsWidget: true),
        ViewZone(afterLineNumber: 1, content: 'other'),
        ViewZone(afterLineNumber: 500, content: 'far', keepsWidget: true),
      ]);
      await tester.pump();
      expect(tickers, {'kept': true, 'other': true});
      scrollTo(6000);
      await tester.pump();
      expect((count('kept gone'), count('other gone')), (0, 1));
      expect(count('far made'), 0);
      expect(tickers['kept'], false);
      final before = {...counts};
      scrollTo(6100);
      await tester.pump();
      expect(counts, before);
      scrollTo(0);
      await tester.pump();
      expect((count('kept made'), count('other made')), (1, 2));
      expect((count('kept built'), count('kept laid out')), (1, 1));
      expect(tickers['kept'], true);
    });

    testWidgets('has its state while it is folded, until it is taken away', (
      tester,
    ) async {
      await show(tester);
      final [kept, _] = add([
        ViewZone(afterLineNumber: 3, content: 'kept', keepsWidget: true),
        ViewZone(afterLineNumber: 3, content: 'other'),
      ]);
      await tester.pump();
      fold(const [Range(2, 1, 5, 1)]);
      await tester.pump();
      expect((count('kept gone'), count('other gone')), (0, 1));
      fold(const []);
      await tester.pump();
      expect((count('kept made'), count('other made')), (1, 2));
      scrollTo(6000);
      await tester.pump();
      editor.view.zones.changeZones((change) => change.remove(kept));
      await tester.pump();
      expect(count('kept gone'), 1);
    });
  });

  group('the focus in a zone', () {
    final controllers = <Object?, TextEditingController>{};
    final nodes = <Object?, FocusNode>{};
    setUp(() {
      controllers.clear();
      nodes.clear();
    });

    Widget field(BuildContext context, ViewZone zone) => _Probe(
      '${zone.content}',
      counts: counts,
      child: EditableText(
        key: ValueKey(zone.content),
        controller: controllers[zone.content] ??= TextEditingController(),
        focusNode: nodes[zone.content] ??= FocusNode(),
        style: const TextStyle(fontSize: 14),
        cursorColor: const Color(0xff000000),
        backgroundCursorColor: const Color(0xff000000),
      ),
    );

    Future<List<ViewZone>> showFields(WidgetTester tester) async {
      await show(tester, builder: field);
      addTearDown(() {
        for (final it in [...controllers.values, ...nodes.values]) {
          it.dispose();
        }
      });
      final zones = add([
        for (final name in ['a', 'b'])
          ViewZone(
            afterLineNumber: 3,
            height: const .lines(2),
            content: name,
            keepsWidget: name == 'b',
          ),
      ]);
      await tester.pump();
      return zones;
    }

    Future<void> focus(WidgetTester tester, Object content) async {
      nodes[content]!.requestFocus();
      await tester.pump();
      // The field asks to be shown with the next one.
      await tester.pump();
      expect(nodes[content]!.hasPrimaryFocus, isTrue);
    }

    testWidgets('keeps the widget while it is out of view', (tester) async {
      final system = TestSystem(tester);
      await showFields(tester);
      await focus(tester, 'a');
      scrollTo(6000);
      await tester.pump();
      expect(nodes['a']!.hasPrimaryFocus, isTrue);
      expect(count('a gone'), 0);
      expect(editor.layout.currentScrollTop, 6000);

      // Whoever types there sees it again.
      await system.call(
        'TextInputClient.updateEditingState',
        const TextEditingValue(
          text: 'new',
          selection: .collapsed(offset: 3),
        ).toJSON(),
      );
      await tester.pumpAndSettle();
      expect(controllers['a']!.text, 'new');
      expect(editor.layout.currentScrollTop, inInclusiveRange(1, 120));
      expect(count('a made'), 1);

      scrollTo(6000);
      await tester.pump();
      outside.requestFocus();
      await tester.pump();
      await tester.pump();
      expect((count('a gone'), count('b gone')), (1, 0));
      expect(outside.hasPrimaryFocus, isTrue);
    });

    for (final name in ['a', 'b']) {
      testWidgets('goes to the text when "$name" is folded', (tester) async {
        await showFields(tester);
        await focus(tester, name);
        final selection = editor.viewModel.selection;
        fold(const [Range(2, 1, 5, 1)]);
        await tester.pump();
        await tester.pump();
        expect(text.hasPrimaryFocus, isTrue);
        expect(count('$name gone'), name == 'a' ? 1 : 0);
        expect(editor.viewModel.selection, selection);
        expect(editor.layout.currentScrollTop, 0);
        expect(tester.takeException(), isNull);
      });

      testWidgets('goes to the text when "$name" is taken away, not when it '
          'only moves', (tester) async {
        final zones = await showFields(tester);
        final zone = zones[name == 'a' ? 0 : 1];
        await focus(tester, name);
        editor.view.zones.changeZones(
          (change) => change
            ..remove(zone)
            ..add(zone),
        );
        await tester.pump();
        await tester.pump();
        expect(nodes[name]!.hasPrimaryFocus, isTrue);
        expect(count('$name made'), 1);
        editor.view.zones.changeZones((change) => change.remove(zone));
        await tester.pump();
        await tester.pump();
        expect(text.hasPrimaryFocus, isTrue);
        expect(count('$name gone'), 1);
      });
    }

    testWidgets('stays outside when it was not in the zone', (tester) async {
      final zones = await showFields(tester);
      outside.requestFocus();
      await tester.pump();
      fold(const [Range(2, 1, 5, 1)]);
      await tester.pump();
      editor.view.zones.changeZones((change) => zones.forEach(change.remove));
      await tester.pump();
      await tester.pump();
      expect(outside.hasPrimaryFocus, isTrue);
    });

    testWidgets('does not take a composition along to the text', (
      tester,
    ) async {
      final system = TestSystem(tester);
      await showFields(tester);
      await focus(tester, 'a');
      await system.call(
        'TextInputClient.updateEditingState',
        const TextEditingValue(
          text: 'tiê',
          selection: .collapsed(offset: 3),
          composing: TextRange(start: 0, end: 3),
        ).toJSON(),
      );
      await tester.pump();
      final before = editor.model.getValue();
      system.calls.clear();
      fold(const [Range(2, 1, 5, 1)]);
      await tester.pump();
      await tester.pump();
      expect(text.hasPrimaryFocus, isTrue);
      expect(system.calls, contains('TextInput.clearClient'));
      expect(system.isConnected, isTrue);
      expect(system.value.composing, TextRange.empty);
      expect(editor.model.getValue(), before);
      expect(controllers['a']!.text, 'tiê');
      await system.type('u');
      expect(editor.model.getLineContent(1), 'u${'x' * 100}');
    });
  });
}
