@TestOn('vm')
library;

import 'dart:ui' show Tristate;

import 'package:donaco/donaco.dart'
    show EditorLayoutInfo, Range, SingleEditOperation, ViewZone, ViewZoneWidth;
import 'package:donaco/view.dart' hide Scrollable;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/editor_input.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/editor/browser/view.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_zones/zone_widgets.dart';

import '../../../../../../donaco/test/base/test/common/utils.dart';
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

/// One that is kept, and counts how often somebody asks for that.
class _CountingZone() extends ViewZone {
  this : super(afterLineNumber: 1);

  int count = 0;

  @override
  bool get keepsWidget {
    count++;
    return true;
  }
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

/// Does something when it goes.
class const _Ends(final void Function() run) extends StatefulWidget {
  @override
  State<_Ends> createState() => _EndsState();
}

class _EndsState() extends State<_Ends> {
  @override
  void dispose() {
    widget.run();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

List<RenderObject> _childrenOf(RenderObject parent) {
  final result = <RenderObject>[];
  parent.visitChildren(result.add);
  return result;
}

/// Does something when it is made.
class const _Starts(final void Function() run) extends StatefulWidget {
  @override
  State<_Starts> createState() => _StartsState();
}

class _StartsState() extends State<_Starts> {
  @override
  void initState() {
    super.initState();
    widget.run();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;

  /// Puts another viewport in the place of the one that is shown.
  late Widget Function(Widget viewport) wrap;

  /// Something else beside the editor.
  Widget? beside;

  /// The focus of the text, and that of something outside of the editor.
  late FocusNode text;
  late FocusNode outside;
  final counts = <String, int>{};
  setUp(() {
    counts.clear();
    clicksOnButton = 0;
    beside = null;
  });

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
    Widget wrapViewport(Widget viewport) => Directionality(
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
                child: SizedBox(width: 400, height: 240, child: viewport),
              ),
              ?beside,
            ],
          ),
        ),
      ),
    );
    wrap = wrapViewport;
    await tester.pumpWidget(
      wrap(
        EditorViewport(
          view: editor.view,
          configuration: editor.configuration,
          zoneBuilder: builder ?? probe,
          zoneMarginBuilder: marginBuilder,
        ),
      ),
    );
  }

  List<ViewZone> add(List<ViewZone> zones) {
    editor.view.zones.changeZones((change) => zones.forEach(change.add));
    return zones;
  }

  void scrollTo(double top) =>
      editor.layout.setScrollPosition(.immediate, scrollTop: top);
  void fold(List<Range> ranges) => editor.viewModel.setHiddenAreas(ranges);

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

  testWidgets('a frame does not look at those that are kept out of view', (
    tester,
  ) async {
    await show(tester, builder: (_, _) => const SizedBox());
    final zone = _CountingZone();
    add([zone, ViewZone(afterLineNumber: 60)]);
    await tester.pump();
    scrollTo(1000);
    await tester.pump();
    zone.count = 0;
    for (var i = 1; i <= 5; i++) {
      scrollTo(1000.0 + i);
      await tester.pump();
    }
    expect(zone.count, 0);
    // But it is there again, and goes when it is taken away.
    scrollTo(0);
    await tester.pump();
    scrollTo(1000);
    await tester.pump();
    final before = tester.allElements.length;
    editor.view.zones.changeZones((change) => change.remove(zone));
    await tester.pump();
    expect(tester.allElements.length, lessThan(before));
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

  testWidgets('the zones are painted where they are', (tester) async {
    await show(tester);

    /// How far down each zone is in the picture.
    List<double> painted() => [
      for (final element
          in find
              .descendant(
                of: find.byType(ZoneWidgets),
                matching: find.byType(RepaintBoundary),
              )
              .evaluate())
        (element.renderObject!.debugLayer! as OffsetLayer).offset.dy,
    ];

    final [first, second] = add([
      ViewZone(afterLineNumber: 2, content: 'a'),
      ViewZone(afterLineNumber: 3, content: 'b'),
    ]);
    await tester.pump();
    expect(painted(), [48, 96]);
    scrollTo(10);
    await tester.pump();
    expect(painted(), [38, 86]);
    editor.model.applyEdits(const [
      SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n'),
    ]);
    await tester.pump();
    expect(painted(), [62, 110]);
    editor.view.zones.changeZones((change) => change.remove(first));
    await tester.pump();
    expect(painted(), [86]);
    editor.view.zones.changeZones((change) => change.remove(second));
    await tester.pump();
    expect(painted(), isEmpty);
    // Nothing of them is left in the picture.
    expect(counts['a painted'], 1);
  });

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

    Widget bareField(Object? name) => EditableText(
      key: ValueKey(name),
      controller: controllers[name] ??= TextEditingController(),
      focusNode: nodes[name] ??= FocusNode(),
      autofocus: name == 'auto',
      style: const TextStyle(fontSize: 14),
      cursorColor: const Color(0xff000000),
      backgroundCursorColor: const Color(0xff000000),
    );

    // The probe makes its child only when it is laid out, after all zones are built.
    Widget field(BuildContext _, ViewZone zone) => switch (zone.content) {
      'new' || 'auto' => bareField(zone.content),
      final name => _Probe('$name', counts: counts, child: bareField(name)),
    };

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
      for (final top in const [80.0, 100.0, 120.0, 6000.0]) {
        scrollTo(top);
        await tester.pumpAndSettle();
        expect(editor.layout.currentScrollTop, top);
      }
      expect(nodes['a']!.hasPrimaryFocus, isTrue);
      expect(count('a gone'), 0);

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

    testWidgets('builds and lays out nothing while the zone is in view', (
      tester,
    ) async {
      await showFields(tester);
      final zones = tester.renderObject(find.byType(ZoneWidgets));
      for (final node in [nodes['a']!, nodes['b']!, outside]) {
        node.requestFocus();
        await tester.idle();
        expect(node.hasPrimaryFocus, isTrue);
        expect(zones.debugNeedsLayout, isFalse);
        await tester.pumpAndSettle();
      }
      expect((count('a built'), count('b built')), (1, 1));
    });

    testWidgets('does not come by the Tab key to what is out of view', (
      tester,
    ) async {
      await showFields(tester);
      Future<List<String>> reachable() async {
        final result = <String>[];
        outside.requestFocus();
        await tester.pump();
        for (var i = 0; i < 6; i++) {
          final focus = FocusManager.instance;
          focus.primaryFocus!.nextFocus();
          await tester.pump();
          if (outside.hasPrimaryFocus) {
            break;
          }
          result.add(
            [
                  for (final MapEntry(:key, :value) in nodes.entries)
                    if (value.hasPrimaryFocus) '$key',
                  if (text.hasPrimaryFocus) 'text',
                ].singleOrNull ??
                'something else',
          );
        }
        return result;
      }

      expect(await reachable(), ['text', 'a', 'b']);
      outside.requestFocus();
      await tester.pump();
      scrollTo(6000);
      await tester.pump();
      expect(await reachable(), ['text']);

      // Nor after it had the focus there
      scrollTo(0);
      await tester.pump();
      await focus(tester, 'b');
      scrollTo(6000);
      await tester.pump();
      expect(nodes['b']!.hasPrimaryFocus, isTrue);
      expect(await reachable(), ['text']);
      expect(editor.layout.currentScrollTop, 6000);
      scrollTo(0);
      await tester.pump();
      expect(await reachable(), ['text', 'a', 'b']);
    });

    testWidgets('can be given by a program to a field out of view, but not to '
        'one that is folded', (tester) async {
      await showFields(tester);
      scrollTo(6000);
      await tester.pump();
      nodes['b']!.requestFocus();
      await tester.pumpAndSettle();
      expect(nodes['b']!.hasPrimaryFocus, isTrue);
      expect(tester.getTopLeft(at('b')).dy, inInclusiveRange(0, 216));

      outside.requestFocus();
      await tester.pump();
      fold(const [Range(2, 1, 5, 1)]);
      await tester.pump();
      nodes['b']!.requestFocus();
      await tester.pumpAndSettle();
      expect(text.hasPrimaryFocus, isTrue);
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

    // Flutter gives the focus to one with autofocus only if nothing else has it.
    for (final name in ['new', 'auto']) {
      testWidgets('goes to a field that comes in the same frame, "$name"', (
        tester,
      ) async {
        final [zone, _] = await showFields(tester);
        await focus(tester, 'a');
        editor.view.zones.changeZones(
          (change) => change
            ..remove(zone)
            ..add(ViewZone(afterLineNumber: 1, content: name)),
        );
        if (name == 'new') {
          (nodes[name] = FocusNode()).requestFocus();
        }
        await tester.pumpAndSettle();
        expect(nodes[name]!.hasPrimaryFocus, name == 'new');
        expect(text.hasPrimaryFocus, name == 'auto');
        expect(count('a gone'), 1);
      });

      testWidgets(
        'goes to a field around the editor that opens then, "$name"',
        (tester) async {
          final [zone, _] = await showFields(tester);
          await focus(tester, 'a');
          editor.view.zones.changeZones((change) => change.remove(zone));
          beside = SizedBox(height: 20, child: bareField(name));
          if (name == 'new') {
            nodes[name]!.requestFocus();
          }
          await tester.pumpWidget(
            wrap(tester.widget(find.byType(EditorViewport))),
          );
          await tester.pumpAndSettle();
          expect(nodes[name]!.hasPrimaryFocus, name == 'new');
          expect(text.hasPrimaryFocus, name == 'auto');
        },
      );
    }

    for (final isFar in [true, false]) {
      testWidgets('goes to the text, not to the field that had it before, '
          '${isFar ? 'far away' : 'also in view'}', (tester) async {
        await showFields(tester);
        final [other] = add([
          ViewZone(afterLineNumber: isFar ? 500 : 4, content: 'c'),
        ]);
        await tester.pump();
        await focus(tester, 'b');
        scrollTo(isFar ? 11900 : 0);
        await tester.pump();
        await focus(tester, 'c');
        editor.view.zones.changeZones((change) => change.remove(other));
        await tester.pumpAndSettle();
        expect(text.hasPrimaryFocus, isTrue);
      });
    }

    for (final isInZone in [true, false]) {
      testWidgets(
        isInZone
            ? 'goes to the text when its builder is taken away'
            : 'stays outside when a builder is taken away',
        (tester) async {
          await showFields(tester);
          isInZone ? await focus(tester, 'a') : outside.requestFocus();
          await tester.pumpAndSettle();
          await tester.pumpWidget(
            wrap(
              EditorViewport(
                view: editor.view,
                configuration: editor.configuration,
                zoneMarginBuilder: (_, _) => const SizedBox(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect((isInZone ? text : outside).hasPrimaryFocus, isTrue);
        },
      );
    }

    testWidgets('goes on with a field that moves to another zone', (
      tester,
    ) async {
      final key = GlobalKey();
      final a = ViewZone(afterLineNumber: 1, content: 'a');
      await show(
        tester,
        builder: (context, _) =>
            KeyedSubtree(key: key, child: field(context, a)),
      );
      addTearDown(() {
        nodes['a']!.dispose();
        controllers['a']!.dispose();
      });
      final [zone] = add([ViewZone(afterLineNumber: 2)]);
      await tester.pump();
      await focus(tester, 'a');
      editor.view.zones.changeZones(
        (change) => change
          ..remove(zone)
          ..add(ViewZone(afterLineNumber: 3)),
      );
      await tester.pumpAndSettle();
      expect(nodes['a']!.hasPrimaryFocus, isTrue);
      expect(tester.getTopLeft(find.byKey(key)).dy, 72);
    });

    testWidgets('goes on with a field that moves out of the editor', (
      tester,
    ) async {
      final key = GlobalKey();
      Widget keyed() => KeyedSubtree(key: key, child: bareField('a'));
      await show(tester, builder: (_, _) => keyed());
      addTearDown(() {
        nodes['a']!.dispose();
        controllers['a']!.dispose();
      });
      final [zone] = add([ViewZone(afterLineNumber: 2)]);
      await tester.pump();
      await focus(tester, 'a');
      editor.view.zones.changeZones((change) => change.remove(zone));
      beside = SizedBox(height: 20, child: keyed());
      await tester.pumpWidget(wrap(tester.widget(find.byType(EditorViewport))));
      await tester.pumpAndSettle();
      expect(nodes['a']!.hasPrimaryFocus, isTrue);
    });

    testWidgets('leaves a folded zone also from a scope of its own', (
      tester,
    ) async {
      await show(tester, builder: (_, _) => FocusScope(child: bareField('a')));
      addTearDown(() {
        nodes['a']!.dispose();
        controllers['a']!.dispose();
      });
      add([ViewZone(afterLineNumber: 3, keepsWidget: true)]);
      await tester.pump();
      await focus(tester, 'a');
      fold(const [Range(2, 1, 5, 1)]);
      await tester.pumpAndSettle();
      expect(text.hasPrimaryFocus, isTrue);
    });

    testWidgets('goes on by the Tab key in a menu above the editor', (
      tester,
    ) async {
      final menu = OverlayPortalController()..show();
      await show(tester, builder: (_, _) => const SizedBox());
      addTearDown(() {
        for (final it in [...controllers.values, ...nodes.values]) {
          it.dispose();
        }
      });
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Overlay.wrap(
            child: wrap(
              EditorViewport(
                view: editor.view,
                configuration: editor.configuration,
                zoneBuilder: (_, _) => OverlayPortal(
                  controller: menu,
                  overlayChildBuilder: (_) => Column(
                    children: [
                      for (final name in ['a', 'b'])
                        SizedBox(height: 20, child: bareField(name)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      add([ViewZone(afterLineNumber: 1)]);
      await tester.pumpAndSettle();
      nodes['a']!.requestFocus();
      await tester.pumpAndSettle();
      nodes['a']!.nextFocus();
      await tester.pumpAndSettle();
      expect(nodes['b']!.hasPrimaryFocus, isTrue);
    });

    for (final isForward in [true, false]) {
      testWidgets('goes on by the Tab key from a group out of view, '
          '${isForward ? 'forward' : 'back'}', (tester) async {
        await show(
          tester,
          builder: (_, zone) =>
              FocusTraversalGroup(child: bareField(zone.content)),
        );
        addTearDown(() {
          for (final it in [...controllers.values, ...nodes.values]) {
            it.dispose();
          }
        });
        add([
          for (final name in ['a', 'b'])
            ViewZone(afterLineNumber: 3, content: name, keepsWidget: true),
        ]);
        await tester.pump();
        await focus(tester, 'a');
        scrollTo(6000);
        await tester.pumpAndSettle();
        expect(
          isForward ? nodes['a']!.nextFocus() : nodes['a']!.previousFocus(),
          isTrue,
        );
        await tester.pumpAndSettle();
        expect((isForward ? outside : text).hasPrimaryFocus, isTrue);
        expect(editor.layout.currentScrollTop, 6000);
      });
    }

    testWidgets('is the same in the margin', (tester) async {
      await show(tester, marginBuilder: field);
      addTearDown(() {
        nodes['a']!.dispose();
        controllers['a']!.dispose();
      });
      final [zone] = add([
        ViewZone(afterLineNumber: 2, height: const .lines(2), content: 'a'),
      ]);
      await tester.pump();
      await focus(tester, 'a');
      scrollTo(6000);
      await tester.pump();
      expect(nodes['a']!.hasPrimaryFocus, isTrue);
      editor.view.zones.changeZones((change) => change.remove(zone));
      await tester.pumpAndSettle();
      expect(text.hasPrimaryFocus, isTrue);
    });

    testWidgets('shows the cursor of a field that is wider than the view', (
      tester,
    ) async {
      controllers['a'] = TextEditingController(text: 'w' * 60);
      await show(tester, builder: field);
      addTearDown(() {
        nodes['a']!.dispose();
        controllers['a']!.dispose();
      });
      final [zone] = add([
        ViewZone(afterLineNumber: 2, content: 'a', width: .text),
      ]);
      await tester.pump();
      final area = editor.view.zoneContentArea;
      Future<Rect> showCursor(int offset) async {
        final state = tester.state<EditableTextState>(find.byType(EditableText))
          ..bringIntoView(TextPosition(offset: offset));
        await tester.pumpAndSettle();
        final it = state.renderEditable;
        return MatrixUtils.transformRect(
          it.getTransformTo(null),
          it.getLocalRectForCaret(TextPosition(offset: offset)),
        );
      }

      for (final offset in [60, 0, 40, 5]) {
        final Rect(:left, :right) = await showCursor(offset);
        expect(left, greaterThanOrEqualTo(area.left));
        expect(right, lessThanOrEqualTo(area.right));
      }
      expect(editor.layout.currentScrollTop, 0);
      // One as wide as the view does not move with the text.
      editor.layout.setScrollPosition(.immediate, scrollLeft: 100);
      editor.view.zones.changeZones(
        (change) => change
          ..remove(zone)
          ..add(ViewZone(afterLineNumber: 2, content: 'a')),
      );
      await tester.pump();
      await showCursor(60);
      expect(editor.layout.currentScrollLeft, 100);
    });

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

    testWidgets('leaves the text of the editor as it is, whatever key is '
        'pressed in a field', (tester) async {
      final system = TestSystem(tester);
      await showFields(tester);
      editor.viewModel.type('new', 'keyboard');
      await focus(tester, 'a');
      final before = editor.model.getValue();
      final selection = editor.viewModel.selection;
      Future<void> pressAll() async {
        for (final (code, modifiers) in <(String, List<String>)>[
          ('KeyA', []),
          ('ArrowLeft', []),
          ('ArrowRight', []),
          ('ArrowUp', []),
          ('ArrowDown', []),
          ('Home', []),
          ('End', ['shift']),
          ('Backspace', []),
          ('Delete', []),
          ('Escape', []),
          ('KeyA', ['ctrlCmd']),
          ('KeyZ', ['ctrlCmd']),
          ('KeyV', ['ctrlCmd']),
          ('KeyX', ['ctrlCmd']),
          ('Tab', []),
        ]) {
          await pressKey(tester, code, modifiers);
          await tester.pump();
          expect(editor.model.getValue(), before, reason: '$modifiers $code');
          expect(editor.viewModel.selection, selection, reason: code);
        }
      }

      // Empty at first, then with a text
      await pressAll();
      await focus(tester, 'a');
      await system.call(
        'TextInputClient.updateEditingState',
        const TextEditingValue(
          text: 'ab',
          selection: .collapsed(offset: 2),
        ).toJSON(),
      );
      expect(controllers['a']!.text, 'ab');
      await pressAll();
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

  testWidgets('a zone of one pixel is shown, one without a height is not', (
    tester,
  ) async {
    await show(tester);
    add([
      for (final height in const [0, 1])
        ViewZone(
          afterLineNumber: 1,
          height: .pixels(height.toDouble()),
          content: height,
        ),
    ]);
    await tester.pump();
    expect(at(0), findsNothing);
    expect(tester.getSize(at(1)).height, 1);
  });

  group('without a zone', () {
    test('nobody is asked for places, also not at first', () {
      final editor = TestEditor('x');
      addTearDown(editor.dispose);
      var asked = 0;
      editor.view
        ..onZonesNeedPlaces = (() => asked++)
        ..render()
        ..tellOfZones();
      expect(asked, 0);
      final zone = ViewZone(afterLineNumber: 1);
      editor.view.zones.changeZones((change) => change.add(zone));
      editor.view
        ..tellOfZones()
        ..tellOfZones();
      expect(asked, 2);
      editor.view.zones.changeZones((change) => change.remove(zone));
      // Once more, so that it goes
      editor.view
        ..tellOfZones()
        ..tellOfZones();
      expect(asked, 3);
    });

    testWidgets('nothing more happens in a frame', (tester) async {
      await show(tester);
      final zones = tester.renderObject(find.byType(ZoneWidgets));
      final [zone] = add([ViewZone(afterLineNumber: 500, content: 'a')]);
      await tester.pump();
      editor.view.zones.changeZones((change) => change.remove(zone));
      await tester.pump();
      var asked = 0;
      editor.view.onZonesNeedPlaces = () => asked++;
      scrollTo(6000);
      await tester.pump();
      editor.viewModel.type('x', 'keyboard');
      await tester.pump();
      expect((asked, zones.isRepaintBoundary), (0, false));
      expect(counts, isEmpty);
    });

    testWidgets('in view there is no layer', (tester) async {
      await show(tester);
      add([ViewZone(afterLineNumber: 1, content: 'a')]);
      await tester.pump();
      final zones = tester.renderObject(find.byType(ZoneWidgets));
      expect(zones.isRepaintBoundary, isTrue);
      scrollTo(6000);
      await tester.pump();
      expect(zones.isRepaintBoundary, isFalse);
      expect(count('a gone'), 1);
    });
  });

  group('a builder', () {
    testWidgets('that fails leaves an empty zone', (tester) async {
      final errors = expectReportedErrors();
      await show(
        tester,
        builder: (context, zone) =>
            zone.content == 'bad' ? throw 'fails' : probe(context, zone),
      );
      add([
        ViewZone(afterLineNumber: 1, content: 'bad'),
        ViewZone(afterLineNumber: 2, content: 'good'),
      ]);
      await tester.pump();
      expect(errors, ['fails']);
      expect(tester.getTopLeft(at('good')).dy, 72);
      scrollTo(10);
      await tester.pump();
      expect(errors, ['fails']);
    });

    testWidgets('that changes the text is reported, and shown a frame later', (
      tester,
    ) async {
      final errors = expectReportedErrors();
      await show(
        tester,
        builder: (context, zone) {
          editor.model.applyEdits(const [
            SingleEditOperation(range: Range(1, 1, 1, 1), text: 'new\n'),
          ]);
          return probe(context, zone);
        },
      );
      add([ViewZone(afterLineNumber: 1, content: 'a')]);
      await tester.pump();
      expect(errors, [isA<StateError>()]);
      expect(tester.getTopLeft(at('a')).dy, 24);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(tester.getTopLeft(at('a')).dy, 48);
      await tester.pumpAndSettle();
      expect((errors.length, count('a built')), (1, 1));
      expect(editor.model.lineCount, 1001);
    });

    testWidgets('is reported too when its widget changes something', (
      tester,
    ) async {
      final errors = expectReportedErrors();
      await show(
        tester,
        builder: (context, zone) => zone.content == 'a'
            ? _Starts(
                () => editor.view.zones.changeZones(
                  (change) => change.add(
                    ViewZone(afterLineNumber: 1, content: 'new', ordinal: -1),
                  ),
                ),
              )
            : probe(context, zone),
      );
      add([
        ViewZone(afterLineNumber: 1, content: 'a'),
        ViewZone(afterLineNumber: 2, content: 'b'),
      ]);
      await tester.pump();
      expect(errors, [isA<StateError>()]);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(tester.getTopLeft(at('new')).dy, 24);
      expect(tester.getTopLeft(at('b')).dy, 96);
      await tester.pumpAndSettle();
      expect(errors, hasLength(1));
    });

    for (final when in ['when it is laid out', 'when it goes']) {
      testWidgets('shows what its widget changes $when', (tester) async {
        expectReportedErrors();
        late ViewZone other;
        void removeOther() =>
            editor.view.zones.changeZones((change) => change.remove(other));
        await show(
          tester,
          builder: (context, zone) => switch (zone.content) {
            'layout' => LayoutBuilder(builder: (_, _) => _Starts(removeOther)),
            'dispose' => _Ends(removeOther),
            _ => probe(context, zone),
          },
        );
        final [changing, _, _] = add([
          ViewZone(
            afterLineNumber: 1,
            content: when.contains('laid') ? 'layout' : 'dispose',
          ),
          other = ViewZone(afterLineNumber: 2, content: 'other'),
          ViewZone(afterLineNumber: 3, content: 'last'),
        ]);
        await tester.pump();
        if (when == 'when it goes') {
          editor.view.zones.changeZones((change) => change.remove(changing));
          await tester.pump();
        }
        expect(tester.binding.hasScheduledFrame, isTrue);
        await tester.pump();
        expect(at('other'), findsNothing);
        expect(
          tester.getTopLeft(at('last')).dy,
          when == 'when it goes' ? 72 : 96,
        );
        await tester.pumpAndSettle();
        expect(editor.view.needsRender, isFalse);
      });
    }

    testWidgets(
      'is not asked for a zone that has gone, also when something that '
      'it reads changes',
      (tester) async {
        final asked = <Object?>[];
        Widget build(BuildContext context, ViewZone zone) {
          asked.add((
            zone.content,
            DefaultTextStyle.of(context).style.fontSize,
          ));
          return const SizedBox();
        }

        await show(tester, builder: build);
        final viewport = tester.widget(find.byType(EditorViewport));
        Future<void> showWith(double fontSize) => tester.pumpWidget(
          wrap(
            DefaultTextStyle(
              style: TextStyle(fontSize: fontSize),
              child: viewport,
            ),
          ),
        );
        final [zone, _] = add([
          for (final name in ['a', 'b'])
            ViewZone(afterLineNumber: 1, content: name),
        ]);
        await showWith(1);
        expect(asked, [('a', 1), ('b', 1)]);
        asked.clear();
        editor.view.zones.changeZones((change) => change.remove(zone));
        await showWith(2);
        expect(asked, [('b', 2)]);
      },
    );

    testWidgets('is asked only for zones that are in view', (tester) async {
      await show(tester);
      final [gone, _, _] = add([
        ViewZone(afterLineNumber: 1, content: 'gone'),
        ViewZone(afterLineNumber: 2, content: 'kept', keepsWidget: true),
        ViewZone(afterLineNumber: 200, content: 'other'),
      ]);
      await tester.pump();
      scrollTo(4800);
      await tester.pump();
      final asked = <Object?>[];
      Future<void> showAgain() => tester.pumpWidget(
        wrap(
          EditorViewport(
            view: editor.view,
            configuration: editor.configuration,
            zoneBuilder: (context, zone) {
              asked.add(zone.content);
              return probe(context, zone);
            },
          ),
        ),
      );
      await showAgain();
      expect(asked, ['other']);
      // The one that is kept hears of the new builder when it is seen again, once.
      scrollTo(0);
      await tester.pump();
      expect(asked, ['other', 'gone', 'kept']);
      scrollTo(10);
      await tester.pump();
      scrollTo(4800);
      await tester.pump();
      scrollTo(0);
      await tester.pump();
      expect(asked, ['other', 'gone', 'kept', 'other', 'gone']);
      expect(count('kept made'), 1);
      asked.clear();
      editor.view.zones.changeZones((change) => change.remove(gone));
      await showAgain();
      expect(asked, ['kept']);
    });

    testWidgets('that takes away its zone and adds another does not go on for '
        'ever', (tester) async {
      final errors = expectReportedErrors();
      final other = ViewZone(afterLineNumber: 4, content: 'other');
      await show(
        tester,
        builder: (context, zone) {
          if (zone != other) {
            editor.view.zones.changeZones(
              (change) => change
                ..remove(zone)
                ..add(other),
            );
          }
          return probe(context, zone);
        },
      );
      add([ViewZone(afterLineNumber: 1, content: 'a')]);
      await tester.pumpAndSettle();
      expect(errors, [isA<StateError>()]);
      expect(at('a'), findsNothing);
      expect(tester.getTopLeft(at('other')).dy, 96);
    });

    testWidgets('is asked again when it is another one', (tester) async {
      await show(tester);
      add([ViewZone(afterLineNumber: 1, content: 'a')]);
      await tester.pump();
      Widget viewport({
        ZoneWidgetBuilder? builder,
        ZoneWidgetBuilder? margin,
      }) => Directionality(
        textDirection: .ltr,
        child: EditorViewport(
          view: editor.view,
          configuration: editor.configuration,
          zoneBuilder: builder,
          zoneMarginBuilder: margin,
        ),
      );
      await tester.pumpWidget(viewport(builder: probe, margin: probe));
      expect(count('a made'), 3);
      await tester.pumpWidget(
        viewport(
          builder: (_, _) => const SizedBox(key: ValueKey<Object?>('b')),
        ),
      );
      expect(count('a gone'), 3);
      expect(at('b'), findsOneWidget);
      await tester.pumpWidget(viewport());
      expect(find.byType(ZoneWidgets), findsNothing);
    });
  });

  testWidgets('a program that reads the screen finds only what is in view', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await show(
      tester,
      builder: (_, zone) =>
          Semantics(label: '${zone.content}', child: const SizedBox.expand()),
    );
    add([
      ViewZone(afterLineNumber: 1, content: 'near', keepsWidget: true),
      ViewZone(afterLineNumber: 2, content: 'beside'),
      ViewZone(afterLineNumber: 500, content: 'far', keepsWidget: true),
    ]);
    await tester.pump();
    expect(find.semantics.byLabel('near'), findsOne);
    expect(find.semantics.byLabel('far'), findsNothing);
    // Nothing of the editor's own is told with it.
    expect(
      find.semantics
          .byLabel('near')
          .evaluate()
          .single
          .flagsCollection
          .isFocused,
      Tristate.none,
    );
    scrollTo(12000);
    await tester.pump();
    expect(find.semantics.byLabel('near'), findsNothing);
    expect(find.semantics.byLabel('far'), findsOne);
    semantics.dispose();
  });

  testWidgets('a zone comes and goes in one frame', (tester) async {
    await show(tester);
    final [zone] = add([ViewZone(afterLineNumber: 1, content: 'a')]);
    editor.view.zones.changeZones((change) => change.remove(zone));
    await tester.pump();
    expect(counts, isEmpty);
  });

  testWidgets('a zone is as wide as the view or the text, or as the margin', (
    tester,
  ) async {
    await show(
      tester,
      marginBuilder: (_, zone) =>
          SizedBox(key: ValueKey<Object?>((zone.content,))),
    );
    add([
      ViewZone(afterLineNumber: 1, content: 'view'),
      ViewZone(afterLineNumber: 1, content: 'text', width: .text),
    ]);
    await tester.pump();
    final EditorLayoutInfo(
      :contentLeft,
      :contentWidth,
      :verticalScrollbarWidth,
    ) = editor.configuration.options.get(
      .layoutInfo,
    );
    final (left, width) = (
      contentLeft.toDouble(),
      (contentWidth - verticalScrollbarWidth).toDouble(),
    );
    final all = editor.layout.scrollWidth.toDouble();
    expect(all, greaterThan(1000));
    for (final scrollLeft in [0.0, 100.0]) {
      editor.layout.setScrollPosition(.immediate, scrollLeft: scrollLeft);
      await tester.pump();
      expect(tester.getRect(at('view')), Rect.fromLTWH(left, 24, width, 24));
      expect(
        tester.getRect(at('text')),
        Rect.fromLTWH(left - scrollLeft, 48, all, 24),
      );
      for (final (i, name) in ['view', 'text'].indexed) {
        expect(
          tester.getRect(at((name,))),
          Rect.fromLTWH(0, 24.0 + 24 * i, left, 24),
        );
      }
    }
    // Neither covers the margin or the scrollbar in the picture.
    final layer = tester.renderObject(find.byType(ZoneWidgets)).debugLayer;
    final painted = <Rect, List<Offset>>{};
    for (var clip = layer!.firstChild; clip != null; clip = clip.nextSibling) {
      final offsets = painted[(clip as ClipRectLayer).clipRect!] = [];
      for (
        var child = clip.firstChild;
        child != null;
        child = child.nextSibling
      ) {
        offsets.add((child as OffsetLayer).offset);
      }
    }
    final EditorLayoutInfo(:height) = editor.configuration.options.get(
      .layoutInfo,
    );
    expect(painted, {
      Rect.fromLTWH(left, 0, width, height.toDouble()): [
        Offset(left, 24),
        Offset(left - 100, 48),
      ],
      Rect.fromLTWH(0, 0, left, height.toDouble()): const [
        Offset(0, 24),
        Offset(0, 48),
      ],
    });
    // Nor for a program that reads the screen.
    final zones = tester.renderObject(find.byType(ZoneWidgets));
    expect({
      for (final child in _childrenOf(zones))
        zones.describeApproximatePaintClip(child),
    }, painted.keys.toSet());
  });

  testWidgets('a zone takes the mouse only where it is seen', (tester) async {
    await show(
      tester,
      builder: (_, _) => const ColoredBox(color: Color(0xff000000)),
    );
    add([ViewZone(afterLineNumber: 1, width: .text)]);
    editor.layout.setScrollPosition(.immediate, scrollLeft: 100);
    await tester.pump();
    final RenderBox box = tester.renderObject(find.byType(ZoneWidgets));
    final Rect(:left, :right) = editor.view.zoneContentArea;
    expect(
      [
        for (final (x, y) in [
          (left, 24.0), (right - 1, 47.0), //
          (left - 1, 30.0), (right + 1, 30.0), (left, 23.0), (left, 48.0),
        ])
          box.hitTest(BoxHitTestResult(), position: Offset(x, y)),
      ],
      [true, true, false, false, false, false],
    );
  });

  testWidgets('the zones move with the editor in the tree', (tester) async {
    final key = GlobalKey();
    await show(tester);
    add([ViewZone(afterLineNumber: 1, content: 'a')]);
    Widget viewport() => EditorViewport(
      key: key,
      view: editor.view,
      configuration: editor.configuration,
      zoneBuilder: probe,
    );
    await tester.pumpWidget(wrap(viewport()));
    counts.clear();
    await tester.pumpWidget(
      wrap(
        Align(
          alignment: .topLeft,
          child: ClipRect(child: Opacity(opacity: 0.5, child: viewport())),
        ),
      ),
    );
    expect(counts['a made'], isNull);
    final zones = tester.renderObject(find.byType(ZoneWidgets));
    expect(_childrenOf(zones).single.depth, greaterThan(zones.depth));
    scrollTo(10);
    await tester.pump();
    expect(tester.getTopLeft(at('a')).dy, 14);
    // Nothing of it stays with a view that is not shown.
    await tester.pumpWidget(const SizedBox());
    expect(editor.view.onZonesNeedPlaces, isNull);
  });

  testWidgets('another view in the same place shows its own zones', (
    tester,
  ) async {
    await show(tester);
    add([ViewZone(afterLineNumber: 1, content: 'old')]);
    await tester.pump();
    final other = TestEditor(List.filled(1000, 'x').join('\n'));
    addTearDown(other.dispose);
    final zone = ViewZone(
      afterLineNumber: 2,
      content: 'new',
      keepsWidget: true,
    );
    other.view.zones.changeZones((change) => change.add(zone));
    await tester.pumpWidget(
      wrap(
        EditorViewport(
          view: other.view,
          configuration: other.configuration,
          zoneBuilder: probe,
        ),
      ),
    );
    expect(at('old'), findsNothing);
    expect(tester.getTopLeft(at('new')).dy, 48);
    expect(editor.view.onZonesNeedPlaces, isNull);
    other.layout.setScrollPosition(.immediate, scrollTop: 10);
    await tester.pump();
    expect(tester.getTopLeft(at('new')).dy, 38);
    other.layout.setScrollPosition(.immediate, scrollTop: 5000);
    await tester.pump();
    expect(count('new gone'), 0);
    // A widget that is kept goes with its view.
    Widget viewport(TestEditor editor) => wrap(
      EditorViewport(
        view: editor.view,
        configuration: editor.configuration,
        zoneBuilder: probe,
      ),
    );
    await tester.pumpWidget(viewport(editor));
    expect(count('new gone'), 1);
    expect(at('old'), findsOneWidget);
    await tester.pumpWidget(viewport(other));
    // The old one can be shown elsewhere, and then has nothing to do with this one.
    void elsewhere() {}
    other.view.onZonesNeedPlaces = elsewhere;
    await tester.pumpWidget(const SizedBox());
    expect(other.view.onZonesNeedPlaces, elsewhere);
  });

  testWidgets('a zone has a place while it has a room', (tester) async {
    await show(tester);
    final [low, folded, text] = add([
      ViewZone(afterLineNumber: 1, height: const .pixels(1)),
      ViewZone(afterLineNumber: 3),
      ViewZone(afterLineNumber: 500, width: .text),
    ]);
    final EditorView(:placeOfZone, :zonesInView, :zoneContentArea) =
        editor.view;
    final Rect(:left, :width) = zoneContentArea;
    expect(placeOfZone(low), Rect.fromLTWH(left, 24, width, 1));
    expect(placeOfZone(folded), Rect.fromLTWH(left, 73, width, 24));
    expect(
      placeOfZone(text),
      Rect.fromLTWH(
        left,
        500 * 24 + 25,
        editor.layout.scrollWidth.toDouble(),
        24,
      ),
    );
    expect(zonesInView, {low: placeOfZone(low), folded: placeOfZone(folded)});
    fold(const [Range(2, 1, 5, 1)]);
    expect(placeOfZone(folded), isNull);
    editor.view.zones.changeZones((change) => change.remove(low));
    expect(placeOfZone(low), isNull);
    expect(placeOfZone(ViewZone(afterLineNumber: 1)), isNull);
  });

  testWidgets('no zone is less than nothing wide', (tester) async {
    await show(tester);
    add([ViewZone(afterLineNumber: 1, content: 'a')]);
    // Only the margin has room.
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Align(
          alignment: .topLeft,
          child: SizedBox(
            width: 60,
            height: 240,
            child: EditorViewport(
              view: editor.view,
              configuration: editor.configuration,
              zoneBuilder: probe,
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(at('a')).width, 0);
  });

  testWidgets('a widget out of view is where its zone is', (tester) async {
    await show(
      tester,
      marginBuilder: (_, zone) => Center(
        child: SizedBox.square(
          key: ValueKey<Object?>((zone.content,)),
          dimension: 10,
        ),
      ),
    );
    add([
      ViewZone(afterLineNumber: 1, content: 'other'),
      ViewZone(
        afterLineNumber: 2,
        height: const .lines(2),
        content: 'a',
        keepsWidget: true,
      ),
    ]);
    await tester.pump();
    final [text, margin] = [
      for (final it in [at('a'), at(('a',))]) tester.getRect(it),
    ];
    expect(text.top, 72);
    expect(margin.center.dy, 96);
    expect(margin.center.dx, text.left / 2);
    scrollTo(6000);
    await tester.pump();
    final place = tester.renderObject<RenderBox>(at('a'));
    expect(place.localToGlobal(.zero), text.topLeft.translate(0, -6000));
    // Flat, also for a parent that turns the editor in space.
    expect(
      place.getTransformTo(tester.renderObject(find.byType(ZoneWidgets))),
      Matrix4.translationValues(text.left, text.top - 6000, 0),
    );
    // Whoever looks for it finds it.
    tester.renderObject(at(('a',))).showOnScreen();
    await tester.pump();
    expect(tester.getRect(at(('a',))), Rect.fromLTWH(margin.left, 0, 10, 10));
  });

  testWidgets('a widget is shown also right after a scroll', (tester) async {
    await show(tester);
    final [zone, _] = add([
      ViewZone(afterLineNumber: 2, content: 'a'),
      ViewZone(afterLineNumber: 3, content: 'text', width: .text),
    ]);
    await tester.pump();
    scrollTo(6000);
    tester.renderObject(at('a')).showOnScreen();
    expect(editor.layout.currentScrollTop, 48);
    await tester.pump();
    expect(tester.getTopLeft(at('a')).dy, 0);
    // One that is folded away is nowhere.
    fold(const [Range(2, 1, 5, 1)]);
    scrollTo(480);
    tester.renderObject(at('a')).showOnScreen();
    expect(editor.layout.currentScrollTop, 480);
    expect(editor.view.placeOfZone(zone), isNull);
  });

  testWidgets('to show something the editor scrolls by what is missing', (
    tester,
  ) async {
    await show(tester, builder: (_, _) => const SizedBox());
    add([ViewZone(afterLineNumber: 1, minWidth: 2000)]);
    await tester.pump();
    final EditorView(zoneContentArea: area, :reveal) = editor.view;
    editor.layout.setScrollPosition(
      .immediate,
      scrollLeft: 100,
      scrollTop: 200,
    );
    for (final (rect, by) in [
      (area, Offset.zero),
      (area.inflate(5), Offset.zero),
      (area.deflate(5), Offset.zero),
      (area.topLeft & const Size(10, 10), Offset.zero),
      for (final by in const [
        Offset(1, 0),
        Offset(0, 1),
        Offset(-1, 0),
        Offset(0, -1),
        Offset(-7, 30),
      ])
        (area.shift(by), by),
      // Larger than the view: the end that is nearer.
      (
        Rect.fromLTRB(area.left, area.top + 3, area.right, area.bottom + 50),
        const Offset(0, 3),
      ),
      (
        Rect.fromLTRB(area.left, area.top - 50, area.right, area.bottom - 3),
        const Offset(0, -3),
      ),
    ]) {
      final layout = editor.layout;
      final (left, top) = (layout.currentScrollLeft, layout.currentScrollTop);
      expect(reveal(rect, isInText: true), by, reason: '$rect');
      expect(layout.currentScrollLeft, left + by.dx);
      expect(layout.currentScrollTop, top + by.dy);
    }
    await tester.pump();
  });

  testWidgets('to show something the text moves to the side only if the zone '
      'moves with it', (tester) async {
    Widget far(BuildContext _, ViewZone zone) => Stack(
      clipBehavior: .none,
      children: [
        Positioned(
          left: 600,
          width: 10,
          height: 10,
          child: SizedBox(key: ValueKey(zone.content)),
        ),
      ],
    );
    await show(
      tester,
      builder: far,
      marginBuilder: (context, zone) =>
          far(context, ViewZone(afterLineNumber: 1, content: (zone.content,))),
    );
    add([
      for (final width in ViewZoneWidth.values)
        ViewZone(afterLineNumber: 1, width: width, content: width),
    ]);
    await tester.pump();
    for (final (name, scrollLeft) in <(Object, int)>[
      (ViewZoneWidth.view, 0),
      ((ViewZoneWidth.view,), 0),
      ((ViewZoneWidth.text,), 0),
      (ViewZoneWidth.text, 610 - editor.view.zoneContentArea.width.toInt()),
    ]) {
      tester.renderObject(at(name)).showOnScreen();
      await tester.pump();
      expect(editor.layout.currentScrollLeft, scrollLeft, reason: '$name');
    }
  });

  testWidgets('a widget is shown by what is around the editor too', (
    tester,
  ) async {
    await show(tester);
    final outer = ScrollController(initialScrollOffset: 9000);
    addTearDown(outer.dispose);
    // Of the 240 pixels of the editor only the upper half is in view.
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Align(
          alignment: .topLeft,
          child: SizedBox(
            width: 400,
            height: 120,
            child: SingleChildScrollView(
              controller: outer,
              child: Container(
                height: 240,
                margin: const .symmetric(vertical: 9000),
                child: EditorViewport(
                  view: editor.view,
                  configuration: editor.configuration,
                  zoneBuilder: probe,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    add([ViewZone(afterLineNumber: 100, content: 'a', keepsWidget: true)]);
    scrollTo(2400);
    await tester.pump();
    // The editor brings it to its lower edge, which has to come into view then.
    scrollTo(0);
    await tester.pump();
    tester.renderObject(at('a')).showOnScreen();
    await tester.pump();
    expect((editor.layout.currentScrollTop, outer.offset), (2184, 9120));
    expect(tester.getTopLeft(at('a')).dy, 96);
    // And from below to its upper edge
    scrollTo(6000);
    await tester.pump();
    tester.renderObject(at('a')).showOnScreen();
    await tester.pump();
    expect((editor.layout.currentScrollTop, outer.offset), (2400, 9000));
    expect(tester.getTopLeft(at('a')).dy, 0);
  });

  testWidgets('a view that comes again shows the zones with new widgets', (
    tester,
  ) async {
    await show(tester);
    final content = Object();
    add([ViewZone(afterLineNumber: 1, content: content, keepsWidget: true)]);
    await tester.pump();
    final view = tester.widget<EditorViewport>(find.byType(EditorViewport));
    await tester.pumpWidget(const SizedBox());
    expect(count('$content gone'), 1);
    scrollTo(0);
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: MediaQuery.fromView(view: tester.view, child: view),
      ),
    );
    expect(count('$content made'), 2);
    expect(tester.getTopLeft(at(content)).dy, 24);
  });

  group('over a zone', () {
    /// A zone behind the first line, from 24 to 96, with [child].
    Future<ViewZone> showZone(
      WidgetTester tester, {
      Widget? child,
      bool sendsClicksToText = false,
    }) async {
      await show(tester, builder: (_, _) => child);
      final [zone] = add([
        ViewZone(
          afterLineNumber: 1,
          height: const .lines(3),
          sendsClicksToText: sendsClicksToText,
        ),
      ]);
      await tester.pump();
      return zone;
    }

    const middle = Offset(200, 60);
    const box = ColoredBox(color: Color(0xff00ff00));

    /// The names of the events of the mouse, and whether they were on the zone.
    List<(String, bool)> listen() {
      final told = <(String, bool)>[];
      void Function(EditorMouseEvent) add(String name) =>
          (event) => told.add((name, event.target is ViewZoneTarget));
      editor.view.mouse!.events
        ..onDown.listen(add('down'))
        ..onUp.listen(add('up'))
        ..onMove.listen(add('move'))
        ..onLeave.listen((_) => told.add(('leave', false)))
        ..onContextMenu.listen(add('menu'));
      return told;
    }

    testWidgets('a button takes the click, and the text hears nothing', (
      tester,
    ) async {
      var clicks = 0;
      await showZone(
        tester,
        child: GestureDetector(onTap: () => clicks++, child: box),
      );
      final told = listen();
      final selection = editor.viewModel.selection;
      await tester.tapAt(middle, kind: .mouse);
      await tester.tapAt(middle);
      await tester.pump(const Duration(seconds: 1));
      expect(clicks, 2);
      expect(told, isEmpty);
      expect(text.hasFocus, isFalse);
      expect(editor.viewModel.selection, selection);
    });

    for (final (name, child, sends) in [
      ('is empty', null, false),
      ('is one of the text', box, true),
      ('has a button of the text', _button, true),
    ]) {
      testWidgets('that $name the text hears of the click', (tester) async {
        await showZone(tester, child: child, sendsClicksToText: sends);
        final told = listen();
        await tester.tapAt(const Offset(200, 90), kind: .mouse);
        await tester.pump();
        expect(told, [('down', true), ('up', true)]);
        expect(text.hasPrimaryFocus, sends);
        expect(editor.viewModel.selection.positionLineNumber, sends ? 2 : 1);
      });
    }

    for (final (name, child) in [
      ('is empty', null),
      ('only has a color', box),
      ('has a widget with a pointer', const MouseRegion(child: box)),
    ]) {
      testWidgets('that $name the application hears of the mouse', (
        tester,
      ) async {
        await showZone(tester, child: child);
        final told = listen();
        final mouse = await tester.createGesture(kind: .mouse);
        await mouse.addPointer(location: const Offset(200, 12));
        await mouse.moveTo(middle);
        await tester.pump();
        expect(told, [('move', true)]);
        told.clear();
        for (final button in [kPrimaryMouseButton, kMiddleMouseButton]) {
          await tester.tapAt(middle, kind: .mouse, buttons: button);
        }
        expect(told.where((it) => it.$1 != 'move'), [
          for (var i = 0; i < 2; i++) ...[('down', true), ('up', true)],
        ]);
        expect(text.hasFocus, isFalse);
        told.clear();
        await mouse.moveTo(const Offset(500, 60));
        expect(told, [('leave', false)]);
        await mouse.removePointer();
      });
    }

    testWidgets(
      'the application hears of moves on a button, not of its click',
      (tester) async {
        await showZone(tester, child: _button);
        final told = listen();
        final mouse = await tester.createGesture(kind: .mouse);
        await mouse.addPointer(location: const Offset(200, 12));
        await mouse.moveTo(middle);
        expect(told, [('move', true)]);
        told.clear();
        await mouse.down(middle);
        await mouse.up();
        expect(told, isEmpty);
        expect(clicksOnButton, 1);
        await mouse.removePointer();
      },
    );

    for (final (name, child) in [('empty', null), ('coloured', box)]) {
      testWidgets('that is $name the right button asks for the menu', (
        tester,
      ) async {
        await showZone(tester, child: child);
        final told = listen();
        final gesture = await tester.startGesture(
          middle,
          kind: .mouse,
          buttons: kSecondaryMouseButton,
        );
        await gesture.up();
        await tester.pump();
        expect(told.where((it) => it.$1 == 'menu'), [('menu', true)]);
        await tester.longPressAt(middle);
        expect(told.where((it) => it.$1 == 'menu'), hasLength(2));
        expect(text.hasFocus, isFalse);
      });
    }

    testWidgets('a widget can have a menu of its own', (tester) async {
      var menus = 0;
      await showZone(
        tester,
        child: GestureDetector(onSecondaryTapUp: (_) => menus++, child: box),
      );
      final told = listen();
      await tester.tapAt(middle, kind: .mouse, buttons: kSecondaryMouseButton);
      await tester.pump();
      expect(menus, 1);
      expect(told, isEmpty);
    });

    testWidgets('a selection goes on that began in the text', (tester) async {
      await showZone(tester, child: _button);
      final gesture = await tester.startGesture(
        const Offset(120, 12),
        kind: .mouse,
      );
      await gesture.moveTo(middle);
      await tester.pump();
      await gesture.moveTo(const Offset(120, 130));
      await tester.pump();
      expect(editor.viewModel.selection.startLineNumber, 1);
      expect(editor.viewModel.selection.endLineNumber, 3);
      await gesture.up();
      expect(text.hasFocus, isTrue);
    });

    testWidgets('the wheel, a trackpad and a finger scroll the text', (
      tester,
    ) async {
      await showZone(tester, child: _button);
      double top() => editor.layout.currentScrollTop.toDouble();
      await tester.sendEventToBinding(
        const PointerScrollEvent(position: middle, scrollDelta: Offset(0, 10)),
      );
      await tester.pump();
      final afterWheel = top();
      expect(afterWheel, greaterThan(0));

      final fingers = await tester.createGesture(kind: .trackpad);
      await fingers.panZoomStart(const Offset(200, 40));
      await fingers.panZoomUpdate(
        const Offset(200, 40),
        pan: const Offset(0, -10),
      );
      await fingers.panZoomUpdate(
        const Offset(200, 40),
        pan: const Offset(0, -20),
      );
      await tester.pump();
      final afterTrackpad = top();
      expect(afterTrackpad, greaterThan(afterWheel));
      await fingers.panZoomEnd();
      scrollTo(0);
      await tester.pumpAndSettle();

      final finger = await tester.startGesture(middle);
      await finger.moveBy(const Offset(0, -30));
      await finger.moveBy(const Offset(0, -10));
      await tester.pump();
      expect(top(), 40);
      await finger.up();
      await tester.pumpAndSettle();
      expect(clicksOnButton, 0);
    });

    testWidgets('a list in it scrolls first', (tester) async {
      await showZone(
        tester,
        child: ListView(
          padding: .zero,
          children: [for (var i = 0; i < 20; i++) const SizedBox(height: 20)],
        ),
      );
      final list = tester.state<ScrollableState>(find.byType(Scrollable));
      await tester.sendEventToBinding(
        const PointerScrollEvent(position: middle, scrollDelta: Offset(0, 10)),
      );
      await tester.pump();
      expect((list.position.pixels, editor.layout.currentScrollTop), (10, 0));
      final finger = await tester.startGesture(middle);
      await finger.moveBy(const Offset(0, -30));
      await finger.moveBy(const Offset(0, -10));
      await tester.pump();
      expect(list.position.pixels, greaterThan(10));
      expect(editor.layout.currentScrollTop, 0);
      await finger.up();
      await tester.pumpAndSettle();
    });

    testWidgets('the pointer is that of the widget', (tester) async {
      Future<MouseCursor?> cursorOver(
        Widget? child, {
        bool sends = false,
      }) async {
        await showZone(tester, child: child, sendsClicksToText: sends);
        final mouse = await tester.createGesture(kind: .mouse);
        await mouse.addPointer(location: middle);
        await tester.pump();
        final cursor = RendererBinding.instance.mouseTracker
            .debugDeviceActiveCursor(1);
        await mouse.removePointer();
        await tester.pumpWidget(const SizedBox());
        return cursor;
      }

      const hand = MouseRegion(cursor: SystemMouseCursors.click, child: box);
      expect(await cursorOver(hand), SystemMouseCursors.click);
      expect(await cursorOver(box), SystemMouseCursors.basic);
      final empty = await cursorOver(null);
      expect(await cursorOver(hand, sends: true), empty);
    });

    testWidgets('the scrollbars are above it', (tester) async {
      var clicks = 0;
      await show(
        tester,
        builder: (_, _) =>
            GestureDetector(onTapDown: (_) => clicks++, child: box),
      );
      add([ViewZone(afterLineNumber: 1, height: const .lines(30))]);
      await tester.pump();
      final mouse = await tester.createGesture(kind: .mouse);
      await mouse.addPointer(location: middle);
      await tester.pumpAndSettle();
      // On the horizontal one, over the zone
      await mouse.down(const Offset(300, 235));
      await tester.pumpAndSettle();
      expect(editor.layout.currentScrollLeft, greaterThan(0));
      expect(clicks, 0);
      await mouse.up();
    });
  });
}

int clicksOnButton = 0;
final Widget _button = GestureDetector(
  onTap: () => clicksOnButton++,
  child: const ColoredBox(color: Color(0xff0000ff)),
);
