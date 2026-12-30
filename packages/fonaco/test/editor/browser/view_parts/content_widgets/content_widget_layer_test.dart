@TestOn('vm')
library;

import 'dart:async';

import 'package:donaco/donaco.dart'
    show
        ContentWidget,
        ContentWidgetPosition,
        ContentWidgetPreference,
        ContentWidgetSide,
        EditorMinimapOptions,
        EditorOptions,
        Position,
        Range,
        SingleEditOperation;
import 'package:donaco/view.dart'
    show ContentWidgetTarget, ScrollbarTarget, TextTarget;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view.dart';
import 'package:fonaco/src/editor/browser/view_parts/content_widgets/content_widget_layer.dart';

import '../../../../../../donaco/test/base/test/common/utils.dart';
import '../../../../support/probe.dart';
import '../../../../support/shown_editor.dart';
import '../../../../support/test_font.dart';

ContentWidget _widgetAt(
  int lineNumber,
  int column, {
  ContentWidgetPreference preference = .below,
  Object? content = 'a',
  bool focusesText = false,
  bool keepsWidget = false,
  bool overflowsEditor = false,
}) => ContentWidget(
  position: ContentWidgetPosition(
    Position(lineNumber, column),
    preference: preference,
  ),
  focusesText: focusesText,
  keepsWidget: keepsWidget,
  overflowsEditor: overflowsEditor,
  content: content,
);

void main() {
  setUpAll(loadTestFont);

  final counts = <String, int>{};
  final sizes = <Object?, Size>{};
  setUp(() {
    counts.clear();
    sizes.clear();
  });
  Finder at(Object content) =>
      find.byKey(ValueKey<Object?>(content), skipOffstage: false);
  int count(String what) => counts[what] ?? 0;

  /// 50 by 30 pixels, or as large as [sizes] says.
  Widget probe(BuildContext _, ContentWidget widget) => Probe(
    '${widget.content}',
    counts: counts,
    child: SizedBox.fromSize(
      key: ValueKey(widget.content),
      size: sizes[widget.content] ?? const Size(50, 30),
    ),
  );

  testWidgets('is at its place in the first picture', (tester) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    shown
      ..add(_widgetAt(2, 3))
      ..add(_widgetAt(5, 1, preference: .above, content: 'b'))
      ..add(_widgetAt(3, 6, preference: .exact, content: 'c'))
      ..add(_widgetAt(500, 1, content: 'far'));
    await tester.pump();
    final left = shown.contentLeft;
    expect(tester.getRect(at('a')), Rect.fromLTWH(left + 24, 48, 50, 30));
    expect(tester.getRect(at('b')), Rect.fromLTWH(left, 96 - 30, 50, 30));
    expect(tester.getRect(at('c')), Rect.fromLTWH(left + 60, 48, 50, 30));
    expect(at('far'), findsNothing);
    expect(counts, {
      for (final name in ['a', 'b', 'c'])
        for (final what in ['made', 'built', 'laid out', 'painted'])
          '$name $what': 1,
    });
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('only moves with the text', (tester) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    final widget = shown.add(_widgetAt(4, 3));
    await tester.pump();
    final before = Map.of(counts);
    shown.scrollTo(top: 10);
    await tester.pump();
    expect(tester.getTopLeft(at('a')).dy, 96 - 10);
    shown.editor.model.applyEdits([
      const SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n'),
    ]);
    await tester.pump();
    expect(tester.getTopLeft(at('a')).dy, 120 - 10);
    widget.position = const ContentWidgetPosition(
      Position(2, 1),
      preference: .below,
    );
    await tester.pump();
    expect(tester.getTopLeft(at('a')), Offset(shown.contentLeft, 48 - 10));
    expect(counts, before);
  });

  testWidgets('grows and changes its side in one picture', (tester) async {
    late StateSetter setState;
    var height = 30.0;
    final shown = ShownEditor(
      tester,
      contentWidgetBuilder: (_, widget) => StatefulBuilder(
        builder: (_, set) {
          setState = set;
          return SizedBox(
            key: const ValueKey<Object?>('a'),
            width: 50,
            height: height,
          );
        },
      ),
    );
    await shown.show();
    final widget = shown.add(_widgetAt(8, 1, preference: .belowElseAbove));
    final sides = <ContentWidgetSide?>[];
    final listener = widget.onDidChangeSide.listen(sides.add);
    addTearDown(listener.dispose);
    await tester.pump();
    expect(tester.getTopLeft(at('a')).dy, 192);
    expect(widget.side, ContentWidgetSide.below);
    setState(() => height = 60);
    await tester.pump();
    expect(tester.getTopLeft(at('a')).dy, 168 - 60);
    expect(widget.side, ContentWidgetSide.above);
    expect(sides, [ContentWidgetSide.below, ContentWidgetSide.above]);
    shown.scrollTo(top: 5000);
    await tester.pump();
    expect(widget.side, isNull);
    expect(sides.last, isNull);
    await tester.pumpAndSettle();
    expect(sides, hasLength(3));
  });

  testWidgets('is painted by its side in the same picture', (tester) async {
    final painted = <ContentWidgetSide?>[];
    final shown = ShownEditor(
      tester,
      contentWidgetBuilder: (_, widget) => CustomPaint(
        painter: _SidePainter(() => painted.add(widget.side)),
        child: const SizedBox(width: 50, height: 60),
      ),
    );
    await shown.show();
    shown.add(_widgetAt(5, 1, preference: .belowElseAbove));
    await tester.pump();
    expect(painted, [ContentWidgetSide.below]);
    // There is no room below any more.
    shown.editor.model.applyEdits([
      const SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n\n\n\n'),
    ]);
    await tester.pump();
    expect(painted, [ContentWidgetSide.below, ContentWidgetSide.above]);
  });

  testWidgets('is not larger than the text in view, and stays in it', (
    tester,
  ) async {
    sizes['a'] = const Size(9999, 9999);
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    shown
      ..add(_widgetAt(1, 1))
      ..add(_widgetAt(3, 20, content: 'b'));
    await tester.pump();
    final area = shown.editor.view.contentArea;
    expect(tester.getSize(at('a')), area.size);
    expect(tester.getRect(at('b')).right, area.right);
    shown.scrollTo(left: 300);
    await tester.pump();
    expect(tester.getRect(at('b')).left, area.left);
  });

  testWidgets('is gone when it is taken away, folded or out of view', (
    tester,
  ) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    final widget = shown.add(_widgetAt(3, 1));
    shown.add(_widgetAt(3, 1, content: 'kept', keepsWidget: true));
    await tester.pump();
    shown.scrollTo(top: 5000);
    await tester.pump();
    expect([count('a gone'), count('kept gone')], [1, 0]);
    shown.scrollTo(top: 0);
    await tester.pump();
    expect([count('a made'), count('kept made')], [2, 1]);
    shown.editor.viewModel.setHiddenAreas([const Range(3, 1, 3, 1)]);
    await tester.pump();
    expect([count('a gone'), count('kept gone')], [2, 0]);
    shown.editor.viewModel.setHiddenAreas([]);
    await tester.pump();
    shown.editor.view.contentWidgets.remove(widget);
    await tester.pump();
    expect([count('a made'), count('a gone')], [3, 3]);
    expect(at('kept'), findsOneWidget);
  });

  testWidgets('one that is kept out of view goes when it is taken away', (
    tester,
  ) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    final widget = shown.add(_widgetAt(3, 1, keepsWidget: true));
    await tester.pump();
    shown.scrollTo(top: 5000);
    await tester.pump();
    expect([count('a made'), count('a gone')], [1, 0]);
    shown.editor.view.contentWidgets.remove(widget);
    await tester.pump();
    expect([count('a made'), count('a gone')], [1, 1]);
  });

  testWidgets('one that comes in the middle of a frame is in the next one', (
    tester,
  ) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    await tester.pumpAndSettle();
    // After the editor has been laid out
    tester.binding.addPersistentFrameCallback((_) {
      if (sizes.remove('comes') != null) {
        shown.add(_widgetAt(3, 1));
      }
    });
    sizes['comes'] = .zero;
    tester.binding.scheduleFrame();
    await tester.pump();
    expect(at('a'), findsNothing);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(at('a'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('without one nothing happens', (tester) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    final layer = shown.editor.view.contentWidgetLayer;
    final widget = shown.add(_widgetAt(3, 1));
    await tester.pump();
    shown.editor.view.contentWidgets.remove(widget);
    await tester.pump();
    var asked = 0;
    layer.onNeedsPlaces = () => asked++;
    shown.scrollTo(top: 50);
    await tester.pump();
    shown.editor.viewModel.type('x', 'keyboard');
    await tester.pump();
    expect(asked, 0);
  });

  testWidgets('one that wants a frame while it is laid out makes no more of '
      'them than it asks for', (tester) async {
    var builds = 0;
    final shown = ShownEditor(
      tester,
      // Never twice as large.
      contentWidgetBuilder: (_, widget) => LayoutBuilder(
        builder: (_, _) => SizedBox(width: 50.0 + builds++, height: 30),
      ),
    );
    await shown.show();
    shown.add(_widgetAt(3, 1));
    await tester.pumpAndSettle();
    expect(builds, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  group('the mouse', () {
    Widget button(BuildContext _, ContentWidget _) =>
        const SizedBox(key: ValueKey<Object?>('a'), width: 50, height: 30);

    testWidgets('on it moves no cursor and leaves the focus', (tester) async {
      final shown = ShownEditor(tester, contentWidgetBuilder: button);
      await shown.show();
      shown.add(_widgetAt(3, 1));
      await tester.pump();
      final before = shown.editor.viewModel.selections;
      await tester.tapAt(tester.getCenter(at('a')), kind: .mouse);
      await tester.pump();
      expect(shown.editor.viewModel.selections, before);
      expect(shown.textFocus.hasFocus, isFalse);
    });

    testWidgets('and a finger on its empty places do nothing to the text', (
      tester,
    ) async {
      final shown = ShownEditor(tester, contentWidgetBuilder: button);
      await shown.show();
      shown.add(_widgetAt(3, 1));
      await tester.pump();
      final before = shown.editor.viewModel.selections;
      await tester.tapAt(tester.getCenter(at('a')));
      await tester.pumpAndSettle();
      expect(shown.editor.viewModel.selections, before);
      expect(shown.textFocus.hasFocus, isFalse);
      // Beside it the text hears of the finger.
      await tester.tapAt(tester.getCenter(at('a')) + const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(shown.editor.viewModel.selections, isNot(before));
    });

    testWidgets('has the pointer of the widget, and the scrollbar is above', (
      tester,
    ) async {
      sizes['a'] = const Size(100, 9999);
      var presses = 0;
      final shown = ShownEditor(
        tester,
        contentWidgetBuilder: (context, widget) => Listener(
          behavior: .opaque,
          onPointerDown: (_) => presses++,
          child: probe(context, widget),
        ),
      );
      await shown.show();
      shown.add(_widgetAt(1, 1));
      await tester.pump();
      final view = shown.editor.view;
      final Rect(:left, :right) = tester.getRect(at('a'));
      expect(
        view.getPointerPlaceAt(Offset(left + 50, 50)),
        PointerPlace.elsewhere,
      );
      expect(
        view.getPointerPlaceAt(Offset(right + 10, 50)),
        PointerPlace.onText,
      );
      final onScrollbar = Offset(left + 50, 238);
      // The scrollbar is seen for a moment at first.
      expect(view.scrollbar.contains(onScrollbar), isTrue);
      expect(view.getTargetAt(onScrollbar), isA<ScrollbarTarget>());
      await tester.tapAt(onScrollbar, kind: .mouse);
      expect(presses, 0);
      await tester.tapAt(Offset(left + 50, 50), kind: .mouse);
      expect(presses, 1);
      await tester.pumpAndSettle();
    });

    testWidgets('is behind the ruler under the scrollbar', (tester) async {
      const white = Color(0xffffffff);
      var presses = 0;
      final shown = ShownEditor(
        tester,
        // With it their room ends before the ruler.
        options: EditorOptions(
          minimap: const EditorMinimapOptions(enabled: false),
        ),
        contentWidgetBuilder: (_, _) => Listener(
          behavior: .opaque,
          onPointerDown: (_) => presses++,
          child: const ColoredBox(
            color: white,
            child: SizedBox(width: 9999, height: 100),
          ),
        ),
      );
      await shown.show();
      final view = shown.editor.view;
      shown.add(_widgetAt(1, 1, preference: .exact));
      // Until the scrollbar is not seen any more.
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final width = view.layoutInfo.width.toDouble();
      final onRuler = Offset(width - 5, 0);
      final besideIt = Offset(width - 40, 0);
      expect(view.scrollbar.contains(onRuler), isFalse);
      expect(view.getTargetAt(onRuler), isA<ScrollbarTarget>());
      expect(view.getTargetAt(besideIt), isA<ContentWidgetTarget>());
      await tester.tapAt(onRuler, kind: .mouse);
      expect(presses, 0);
      await tester.tapAt(besideIt, kind: .mouse);
      expect(presses, 1);

      // The mark of the cursor in the first line is seen.
      final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      // In pixels of the screen.
      final scale = tester.view.devicePixelRatio;
      final image = layer.toImageSync(Offset.zero & Size(width * scale, 1));
      final bytes = (await tester.runAsync(image.toByteData))!;
      image.dispose();
      Color colorAt(Offset place) {
        final at = (place.dx * scale).toInt() * 4;
        return Color.fromARGB(
          bytes.getUint8(at + 3),
          bytes.getUint8(at),
          bytes.getUint8(at + 1),
          bytes.getUint8(at + 2),
        );
      }

      expect(colorAt(besideIt), white);
      expect(colorAt(onRuler), isNot(white));
      await tester.pumpAndSettle();
    });

    for (final buttons in [kPrimaryButton, kSecondaryButton]) {
      testWidgets('gives the text the focus if it shall, with $buttons', (
        tester,
      ) async {
        final shown = ShownEditor(tester, contentWidgetBuilder: button);
        await shown.show();
        shown.add(_widgetAt(3, 1, focusesText: true));
        await tester.pump();
        final before = shown.editor.viewModel.selections;
        final mouse = await tester.startGesture(
          tester.getCenter(at('a')),
          kind: .mouse,
          buttons: buttons,
        );
        await tester.pump();
        expect(shown.textFocus.hasPrimaryFocus, isTrue);
        await mouse.up();
        await tester.pump();
        expect(shown.editor.viewModel.selections, before);
      });
    }

    testWidgets('finds it where it is after a scroll, before the picture', (
      tester,
    ) async {
      final shown = ShownEditor(tester, contentWidgetBuilder: button);
      await shown.show();
      shown.add(_widgetAt(3, 9));
      await tester.pump();
      final view = shown.editor.view;
      final place = tester.getCenter(at('a'));
      expect(view.getTargetAt(place), isA<ContentWidgetTarget>());
      shown.scrollTo(top: 48);
      expect(view.getTargetAt(place), isA<TextTarget>());
      expect(
        view.getTargetAt(place - const Offset(0, 48)),
        isA<ContentWidgetTarget>(),
      );
      // The line above it is gone from the view, and with it the widget.
      shown.scrollTo(top: 5000);
      expect(view.getTargetAt(place), isA<TextTarget>());
      await tester.pump();
    });

    testWidgets('scrolls the text over it with the wheel and a finger', (
      tester,
    ) async {
      final shown = ShownEditor(tester, contentWidgetBuilder: button);
      await shown.show();
      shown.add(_widgetAt(3, 1));
      await tester.pump();
      final place = tester.getCenter(at('a'));
      await tester.sendEventToBinding(
        PointerScrollEvent(position: place, scrollDelta: const Offset(0, 10)),
      );
      await tester.pumpAndSettle();
      expect(shown.layout.currentScrollTop, greaterThan(0));
      shown.scrollTo(top: 0);
      await tester.pump();
      final finger = await tester.startGesture(place);
      await finger.moveBy(const Offset(0, -30));
      await finger.moveBy(const Offset(0, -10));
      await tester.pump();
      expect(shown.layout.currentScrollTop, 40);
      await finger.up();
      await tester.pumpAndSettle();
    });
  });

  group('the focus', () {
    late FocusNode field;
    late ShownEditor shown;
    late ContentWidget widget;
    Future<void> showField(WidgetTester tester) async {
      field = FocusNode();
      addTearDown(field.dispose);
      shown = ShownEditor(
        tester,
        contentWidgetBuilder: (_, _) => Focus(
          focusNode: field,
          child: const SizedBox(
            key: ValueKey<Object?>('a'),
            width: 50,
            height: 30,
          ),
        ),
      );
      await shown.show();
      widget = shown.add(_widgetAt(3, 1));
      await tester.pump();
      field.requestFocus();
      await tester.pump();
      expect(field.hasPrimaryFocus, isTrue);
    }

    testWidgets('keeps it while it is out of view', (tester) async {
      await showField(tester);
      shown.scrollTo(top: 5000);
      await tester.pump();
      expect(field.hasPrimaryFocus, isTrue);
      expect(tester.getTopLeft(at('a')).dx, shown.contentLeft);
      // Who types there has to see it.
      tester.renderObject(at('a')).showOnScreen();
      await tester.pump();
      expect(tester.getTopLeft(at('a')).dy, inInclusiveRange(0, 210));
      expect(field.hasPrimaryFocus, isTrue);
    });

    testWidgets('comes into view from where it is after a scroll, and only up '
        'and down', (tester) async {
      await showField(tester);
      shown.scrollTo(top: 40, left: 60);
      await tester.pump();
      // At 72 without a scroll. There is no picture of this one yet.
      shown.scrollTo(top: 100);
      tester
          .renderObject(at('a'))
          .showOnScreen(rect: const Rect.fromLTWH(-90, 0, 10, 10));
      await tester.pump();
      expect(tester.getTopLeft(at('a')).dy, 0);
      expect(shown.layout.currentScrollLeft, 60);
    });

    testWidgets('scrolls what is around the editor to the side', (
      tester,
    ) async {
      final shown = ShownEditor(tester, contentWidgetBuilder: probe);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      // As wide as the window of the editor in it, which is 400 pixels
      await shown.show(
        around: (child) => SingleChildScrollView(
          scrollDirection: .horizontal,
          controller: scroll,
          child: Padding(
            padding: const .only(left: 300),
            child: SizedBox(width: 400, height: 240, child: child),
          ),
        ),
      );
      shown.add(_widgetAt(2, 6));
      await tester.pump();
      tester.renderObject(at('a')).showOnScreen();
      await tester.pump();
      expect(scroll.offset, 300 + shown.contentLeft + 60 + 50 - 400);
    });

    for (final (name, end) in <(String, void Function())>[
      ('taken away', () => shown.editor.view.contentWidgets.remove(widget)),
      ('without a place', () => widget.position = null),
      (
        'folded',
        () => shown.editor.viewModel.setHiddenAreas([const Range(3, 1, 3, 1)]),
      ),
    ]) {
      testWidgets('goes to the text when it is $name', (tester) async {
        await showField(tester);
        end();
        await tester.pump();
        expect(shown.textFocus.hasPrimaryFocus, isTrue);
        expect(at('a'), findsNothing);
      });
    }
  });

  testWidgets('one that fails keeps nothing else from the picture', (
    tester,
  ) async {
    final errors = expectReportedErrors();
    final shown = ShownEditor(
      tester,
      contentWidgetBuilder: (context, widget) =>
          widget.content == 'bad' ? throw 'fails' : probe(context, widget),
    );
    await shown.show();
    shown
      ..add(_widgetAt(2, 1, content: 'bad'))
      ..add(_widgetAt(3, 1));
    await tester.pump();
    expect(errors, ['fails']);
    expect(tester.getTopLeft(at('a')).dy, 72);
  });

  testWidgets('each is one thing for a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    final shown = ShownEditor(
      tester,
      hasWindow: true,
      contentWidgetBuilder: (_, widget) => Column(
        mainAxisSize: .min,
        children: [
          Text('${widget.content}'),
          Text('more of ${widget.content}'),
        ],
      ),
    );
    await shown.show();
    shown
      ..add(_widgetAt(2, 1, content: 'a'))
      ..add(_widgetAt(2, 20, content: 'b'))
      ..add(_widgetAt(8, 1, content: 'c', overflowsEditor: true))
      ..add(_widgetAt(8, 20, content: 'd', overflowsEditor: true));
    await tester.pump();
    await tester.pump();
    for (final name in ['a', 'b', 'c', 'd']) {
      expect(find.semantics.byLabel('$name\nmore of $name'), findsOne);
    }
    semantics.dispose();
  });

  testWidgets('has its size and place in an editor that is shown larger', (
    tester,
  ) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show(scale: 2, at: const Offset(10.5, 20));
    shown.add(_widgetAt(2, 3));
    await tester.pump();
    expect(
      tester.getRect(at('a')),
      Rect.fromLTWH(10.5 + (shown.contentLeft + 24) * 2, 20 + 96, 100, 60),
    );
  });

  testWidgets(
    'one that is kept out of view can change its size again and again',
    (tester) async {
      final height = ValueNotifier(30.0);
      addTearDown(height.dispose);
      final shown = ShownEditor(
        tester,
        contentWidgetBuilder: (_, widget) => ValueListenableBuilder(
          valueListenable: height,
          builder: (_, height, _) => SizedBox(
            key: ValueKey(widget.content),
            width: 50,
            height: height,
          ),
        ),
      );
      await shown.show();
      shown.add(_widgetAt(2, 1, preference: .above, keepsWidget: true));
      await tester.pump();
      shown.scrollTo(top: 2400);
      await tester.pump();
      for (final next in [40.0, 50.0, 20.0]) {
        height.value = next;
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(tester.getSize(at('a')).height, next);
      }
      shown.scrollTo(top: 0);
      await tester.pump();
      expect(
        tester.getRect(at('a')),
        Rect.fromLTWH(shown.contentLeft, 4, 50, 20),
      );
      height.value = 24;
      await tester.pump();
      expect(
        tester.getRect(at('a')),
        Rect.fromLTWH(shown.contentLeft, 0, 50, 24),
      );
    },
  );

  testWidgets('without the builder it has no side, and that is told', (
    tester,
  ) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    final widget = shown.add(_widgetAt(2, 1));
    final told = <ContentWidgetSide?>[];
    addTearDown(widget.onDidChangeSide.listen(told.add).dispose);
    await tester.pump();
    shown.contentWidgetBuilder = null;
    await shown.show();
    expect(widget.side, isNull);
    expect(told, [ContentWidgetSide.below, null]);
    shown.contentWidgetBuilder = probe;
    await shown.show();
    await tester.pump();
    expect(told, [ContentWidgetSide.below, null, ContentWidgetSide.below]);
  });

  testWidgets('keeps its side when something else shows the editor', (
    tester,
  ) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    final widget = shown.add(_widgetAt(2, 1));
    final told = <ContentWidgetSide?>[];
    addTearDown(widget.onDidChangeSide.listen(told.add).dispose);
    await tester.pump();
    await shown.show(key: UniqueKey());
    expect(count('a gone'), 1);
    await tester.pump();
    expect(widget.side, ContentWidgetSide.below);
    expect(told, [ContentWidgetSide.below]);
  });

  testWidgets('is not in a view that another one has taken the place of', (
    tester,
  ) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    final widget = shown.add(_widgetAt(2, 1));
    await tester.pump();
    final view = shown.editor.view;
    expect(view.findContentWidgets((_) => true).single.widget, widget);
    view.leave();
    expect(view.findContentWidgets((_) => true), isEmpty);
  });

  testWidgets('keeps its state when the editor gets other builders', (
    tester,
  ) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    shown.add(_widgetAt(2, 1));
    await tester.pump();
    shown.zoneBuilder = (_, _) => null;
    await shown.show();
    shown.overlayWidgetBuilder = (_, _) => null;
    await shown.show();
    shown.zoneBuilder = null;
    await shown.show();
    expect([count('a made'), count('a gone')], [1, 0]);
  });

  testWidgets('a finger can tremble while it taps', (tester) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    shown.add(_widgetAt(5, 1, focusesText: true));
    await tester.pump();
    for (final (distance, isTap) in [
      (kTouchSlop + 1, false),
      (kTouchSlop, true),
    ]) {
      final finger = await tester.startGesture(tester.getCenter(at('a')));
      await finger.moveBy(Offset(distance, 0));
      await finger.up();
      await tester.pump();
      expect(shown.textFocus.hasFocus, isTap, reason: '$distance pixels');
    }
  });

  testWidgets('a finger gives the text the focus only by a tap', (
    tester,
  ) async {
    final shown = ShownEditor(tester, contentWidgetBuilder: probe);
    await shown.show();
    shown
      ..add(_widgetAt(5, 1, focusesText: true))
      ..add(_widgetAt(5, 20, content: 'b'));
    await tester.pump();
    await tester.drag(at('a'), const Offset(0, -40));
    await tester.pumpAndSettle();
    expect(shown.layout.currentScrollTop, greaterThan(20));
    expect(shown.textFocus.hasFocus, isFalse);
    await tester.tap(at('b'));
    await tester.pump();
    expect(shown.textFocus.hasFocus, isFalse);
    await tester.tap(at('a'));
    await tester.pump();
    expect(shown.textFocus.hasFocus, isTrue);
  });

  group('one that overflows the editor', () {
    ShownEditor editorIn(
      WidgetTester tester, {
      ContentWidgetBuilder? builder,
    }) => ShownEditor(
      tester,
      hasWindow: true,
      contentWidgetBuilder: builder ?? probe,
    );

    ContentWidget overflowing(
      int lineNumber, {
      int column = 1,
      ContentWidgetPreference preference = .below,
      Object content = 'a',
      bool focusesText = false,
    }) => _widgetAt(
      lineNumber,
      column,
      preference: preference,
      content: content,
      focusesText: focusesText,
      overflowsEditor: true,
    );

    testWidgets('is beside the editor in the first picture, and only moves '
        'with the text', (tester) async {
      final shown = editorIn(tester);
      await shown.show(at: const Offset(20, 30));
      final widget = shown.add(overflowing(10));
      shown.add(_widgetAt(10, 1, content: 'inside'));
      await tester.pump();
      final left = 20 + shown.contentLeft;
      expect(tester.getRect(at('a')), Rect.fromLTWH(left, 270, 50, 30));
      expect(widget.side, ContentWidgetSide.below);
      expect(tester.getRect(at('inside')).top, 270);
      final before = {...counts};
      expect(before, {
        for (final name in ['a', 'inside'])
          for (final what in ['made', 'built', 'laid out', 'painted'])
            '$name $what': 1,
      });
      // At rest nothing asks for a picture.
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      shown.scrollTo(top: 20);
      await tester.pump();
      expect(tester.getRect(at('a')).top, 250);
      expect(counts, before);
      shown.scrollTo(top: 2400);
      await tester.pump();
      expect(at('a'), findsNothing);
      expect(widget.side, isNull);
    });

    testWidgets('grows, changes its side and moves in one picture', (
      tester,
    ) async {
      final shown = editorIn(tester);
      await shown.show(at: const Offset(0, 300));
      final widget = shown.add(overflowing(8, preference: .belowElseAbove));
      await tester.pump();
      // The window ends at 600, and 22 pixels of it stay free.
      expect(tester.getRect(at('a')).top, 492);
      sizes['a'] = const Size(60, 200);
      widget.position = const ContentWidgetPosition(
        Position(9, 1),
        preference: .belowElseAbove,
      );
      await shown.show(at: const Offset(0, 300));
      expect(
        tester.getRect(at('a')),
        Rect.fromLTWH(shown.contentLeft, 292, 60, 200),
      );
      expect(widget.side, ContentWidgetSide.above);
    });

    testWidgets('goes along with a page that scrolls', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final shown = editorIn(tester);
      await shown.show(
        page: (child) => SingleChildScrollView(
          controller: scroll,
          child: Padding(
            padding: const .only(top: 200, bottom: 1000),
            child: child,
          ),
        ),
      );
      shown.add(overflowing(9));
      await tester.pump();
      expect(tester.getRect(at('a')).top, 200 + 216);
      final before = {...counts};
      scroll.jumpTo(90);
      await tester.pump();
      expect(tester.getRect(at('a')).top, 110 + 216);
      expect(counts, before);
    });

    testWidgets('has its own size beside an editor that is shown larger', (
      tester,
    ) async {
      final shown = editorIn(tester);
      await shown.show(scale: 1.5, at: const Offset(10, 20));
      shown.add(overflowing(10, column: 3));
      await tester.pump();
      expect(
        tester.getRect(at('a')),
        Rect.fromLTWH(10 + (shown.contentLeft + 24) * 1.5, 380, 50, 30),
      );
    });

    testWidgets('has the window without what the keyboard covers', (
      tester,
    ) async {
      final shown = editorIn(tester);
      final widget = shown.add(overflowing(10, preference: .belowElseAbove));
      sizes['a'] = const Size(1000, 80);
      await shown.show();
      final width = tester.getSize(at('a')).width;
      expect(tester.getRect(at('a')), Rect.fromLTWH(15, 240, width, 80));
      expect(width, 800 - 30);
      final built = count('a built');
      final view = tester.view;
      tester.view.viewInsets = FakeViewPadding(
        bottom: 300 * view.devicePixelRatio,
      );
      tester.view.viewPadding = FakeViewPadding(
        left: 40 * view.devicePixelRatio,
        bottom: 20 * view.devicePixelRatio,
      );
      addTearDown(tester.view.reset);
      await shown.show();
      expect(widget.side, ContentWidgetSide.above);
      expect(tester.getRect(at('a')).left, 55);
      expect(tester.getRect(at('a')).bottom, 216);
      expect(count('a built'), lessThanOrEqualTo(built + 1));
    });

    testWidgets('has the window without what the system covers at each edge', (
      tester,
    ) async {
      final shown = editorIn(tester);
      final widget = shown.add(overflowing(10, preference: .aboveElseBelow));
      sizes['a'] = const Size(1000, 80);
      addTearDown(tester.view.reset);
      for (final (:left, :top, :right, :bottom, :side) in const [
        (left: 0, top: 114, right: 0, bottom: 0, side: ContentWidgetSide.above),
        (
          left: 0,
          top: 115,
          right: 60,
          bottom: 0,
          side: ContentWidgetSide.below,
        ),
        (
          left: 40,
          top: 0,
          right: 0,
          bottom: 500,
          side: ContentWidgetSide.above,
        ),
      ]) {
        final ratio = tester.view.devicePixelRatio;
        tester.view.viewPadding = FakeViewPadding(
          left: left * ratio,
          top: top * ratio,
          right: right * ratio,
          bottom: bottom * ratio,
        );
        await shown.show();
        expect(widget.side, side);
        final Rect(left: start, right: end) = tester.getRect(at('a'));
        expect((start, end), (left + 15, 800 - right - 15));
      }
    });

    testWidgets('has the part of the window where the Overlay is', (
      tester,
    ) async {
      final shown = editorIn(tester);
      shown.add(overflowing(3));
      sizes['a'] = const Size(1000, 1000);
      addTearDown(tester.view.reset);
      final covered = FakeViewPadding(
        left: 50 * tester.view.devicePixelRatio,
        top: 50 * tester.view.devicePixelRatio,
        right: 50 * tester.view.devicePixelRatio,
        bottom: 50 * tester.view.devicePixelRatio,
      );
      for (final isPadding in [true, false]) {
        tester.view
          ..viewPadding = isPadding ? covered : FakeViewPadding.zero
          ..viewInsets = isPadding ? FakeViewPadding.zero : covered;
        await shown.show(
          page: (child) => Padding(
            padding: const .fromLTRB(10, 20, 30, 40),
            child: Overlay.wrap(
              child: Align(alignment: .topLeft, child: child),
            ),
          ),
        );
        await tester.pump();
        final Rect(:left, :right, :height) = tester.getRect(at('a'));
        expect((left, right), (50 + 15, 800 - 50 - 15));
        expect(height, 600 - 2 * (50 + 22));
      }
    });

    testWidgets('that is kept out of view goes when it is taken away', (
      tester,
    ) async {
      final shown = editorIn(tester);
      final widget = shown.add(
        ContentWidget(
          position: const ContentWidgetPosition(
            Position(3, 1),
            preference: .below,
          ),
          overflowsEditor: true,
          keepsWidget: true,
          content: 'a',
        ),
      );
      shown.add(overflowing(100, content: 'other'));
      await shown.show();
      shown.scrollTo(top: 2300);
      await tester.pump();
      expect(at('other'), findsOneWidget);
      expect(count('a gone'), 0);
      shown.editor.view.contentWidgets.remove(widget);
      await tester.pump();
      expect(count('a gone'), 1);
    });

    testWidgets('touches the editor when its place is scrolled to the side', (
      tester,
    ) async {
      final shown = editorIn(tester);
      shown
        ..add(overflowing(3))
        ..add(overflowing(5, column: 90, content: 'far'));
      await shown.show(at: const Offset(200, 0));
      await tester.pump();
      expect(tester.getRect(at('far')).left, 600);
      shown.scrollTo(left: 300);
      await tester.pump();
      expect(tester.getRect(at('a')).right, 200);
    });

    testWidgets('is at its place in an editor without room for the text', (
      tester,
    ) async {
      final shown = ShownEditor(
        tester,
        hasWindow: true,
        contentWidgetBuilder: probe,
        options: EditorOptions(lineNumbersMinChars: 40),
      );
      // The margin is wider than the editor.
      expect(shown.editor.view.layoutInfo.contentWidth, isNegative);
      expect(shown.editor.view.contentArea.width, 0);
      shown
        ..add(overflowing(3, column: 12))
        ..scrollTo(left: 300);
      for (final scale in const [1.0, 1.5]) {
        await shown.show(scale: scale, at: const Offset(20, 0));
        await tester.pump();
        expect(
          tester.getTopLeft(at('a')),
          Offset(20 + (shown.contentLeft + 11 * 12 - 300) * scale, 72 * scale),
        );
      }
    });

    testWidgets('is in front of the ruler and the scrollbar', (tester) async {
      final shown = editorIn(tester);
      sizes['a'] = const Size(400, 40);
      final widget = shown.add(overflowing(3, focusesText: true));
      await shown.show();
      final view = shown.editor.view;
      final place = Offset(395, tester.getCenter(at('a')).dy);
      final mouse = await tester.createGesture(kind: .mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(600, 500));
      for (final isScrollbarSeen in [false, true]) {
        if (isScrollbarSeen) {
          await mouse.moveTo(const Offset(201, 20));
        }
        await tester.pumpAndSettle(const Duration(seconds: 2));
        expect(view.scrollbar.contains(place), isScrollbarSeen);
        // The ruler is there while the scrollbar is not seen.
        expect(view.isOnScrollbar(place), isTrue);
        expect(view.getTargetAt(place), isA<ContentWidgetTarget>());
        expect(view.widgetAt(place), widget);
        shown.textFocus.unfocus();
        await tester.pump();
        await tester.tapAt(place);
        await tester.pump();
        expect(shown.layout.currentScrollTop, 0);
        expect(shown.textFocus.hasPrimaryFocus, isTrue);
      }
    });

    testWidgets('has the mouse beside the editor, and tells what it does not '
        'take', (tester) async {
      final shown = editorIn(tester);
      final events = <Object>[];
      await shown.show();
      final mouse = shown.editor.view.mouse!;
      addTearDown(mouse.events.onDown.listen(events.add).dispose);
      final widget = shown.add(overflowing(10, focusesText: true));
      await tester.pump();
      final selection = shown.editor.viewModel.selections;
      final place = tester.getCenter(at('a'));
      expect(place.dy, greaterThan(240));
      await tester.tapAt(place, kind: .mouse);
      await tester.pump();
      expect(shown.textFocus.hasPrimaryFocus, isTrue);
      expect(shown.editor.viewModel.selections, selection);
      expect(shown.editor.view.widgetAt(place), widget);
      expect(
        shown.editor.view.getTargetAt(place),
        isA<ContentWidgetTarget>().having((it) => it.widget, 'widget', widget),
      );
      expect(events, isNotEmpty);
      // The wheel and the trackpad scroll the text over it, but a finger does not.
      final finger = await tester.startGesture(place);
      await finger.moveBy(const Offset(0, -30));
      await finger.moveBy(const Offset(0, -10));
      await finger.up();
      await tester.pumpAndSettle();
      expect(shown.layout.currentScrollTop, 0);
      await tester.sendEventToBinding(
        PointerScrollEvent(position: place, scrollDelta: const Offset(0, 10)),
      );
      await tester.pumpAndSettle();
      final byWheel = shown.layout.currentScrollTop;
      expect(byWheel, greaterThan(0));
      final fingers = await tester.createGesture(kind: .trackpad);
      await fingers.panZoomStart(tester.getCenter(at('a')));
      await fingers.panZoomUpdate(
        tester.getCenter(at('a')),
        pan: const Offset(0, -30),
      );
      await fingers.panZoomEnd();
      await tester.pumpAndSettle();
      expect(shown.layout.currentScrollTop, greaterThan(byWheel));
    });

    for (final (name, hide) in <(String, Widget Function(Widget, bool))>[
      (
        'Visibility',
        (child, isVisible) =>
            Visibility.maintain(visible: isVisible, child: child),
      ),
      (
        'Offstage',
        (child, isVisible) => Offstage(offstage: !isVisible, child: child),
      ),
      (
        'IndexedStack',
        (child, isVisible) => IndexedStack(
          index: isVisible ? 0 : 1,
          children: [child, const SizedBox(width: 9, height: 9)],
        ),
      ),
      (
        'Transform',
        (child, isVisible) =>
            Transform.scale(scale: isVisible ? 1 : 0, child: child),
      ),
    ]) {
      testWidgets('is hidden with the editor in $name, and keeps its state', (
        tester,
      ) async {
        final shown = editorIn(tester);
        Future<void> show({required bool isVisible}) =>
            shown.show(page: (child) => hide(child, isVisible));
        final inView = find.byKey(const ValueKey<Object?>('a'));
        await show(isVisible: true);
        final widget = shown.add(overflowing(10));
        await tester.pump();
        expect(inView, findsOneWidget);
        final place = tester.getRect(inView);
        final painted = count('a painted');
        await show(isVisible: false);
        await tester.pump();
        expect(inView, findsNothing);
        expect(widget.side, isNull);
        await tester.tapAt(place.center);
        await tester.pumpAndSettle();
        expect(count('a painted'), painted);
        await show(isVisible: true);
        expect(tester.getRect(inView), place);
        expect(widget.side, ContentWidgetSide.below);
        // It can have gone out of view, and then its state goes as always.
        await show(isVisible: false);
        shown.scrollTo(top: 2400);
        await show(isVisible: true);
        await tester.pump();
        expect(at('a'), findsNothing);
        expect(count('a made'), 1);
        expect(count('a gone'), 1);
      });
    }

    testWidgets('is hidden in a tab and in a list that keep the editor', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final shown = editorIn(tester);
      await shown.show(
        page: (child) => ListView(
          controller: scroll,
          children: [
            _KeptAlive(child: child),
            for (var i = 0; i < 30; i++) const SizedBox(height: 200),
          ],
        ),
      );
      final widget = shown.add(overflowing(5));
      await tester.pump();
      final inView = find.byKey(const ValueKey<Object?>('a'));
      final place = tester.getRect(inView);
      scroll.jumpTo(3000);
      await tester.pump();
      expect(inView, findsNothing);
      expect(widget.side, isNull);
      scroll.jumpTo(0);
      await tester.pump();
      expect(tester.getRect(inView), place);
      expect(count('a made'), 1);
      // It goes when the text was scrolled meanwhile.
      scroll.jumpTo(3000);
      await tester.pump();
      shown.scrollTo(top: 2400);
      await tester.pump();
      expect(count('a gone'), 0);
      scroll.jumpTo(0);
      await tester.pump();
      expect(at('a'), findsNothing);
      expect(count('a gone'), 1);
      semantics.dispose();
    });

    testWidgets(
      'comes in with the page, and keeps its state and the focus below another '
      'page',
      (tester) async {
        final field = FocusNode();
        final other = FocusNode();
        addTearDown(field.dispose);
        addTearDown(other.dispose);
        final navigator = GlobalKey<NavigatorState>();
        final shown = editorIn(
          tester,
          builder: (context, widget) =>
              Focus(focusNode: field, child: probe(context, widget)),
        );
        // Pages of Material and Cupertino slide in like this. What moves them must not
        // be asked for its size at every time.
        PageRoute<void> pageOf(Widget child) => PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => child,
          transitionsBuilder: (_, animation, _, child) => SlideTransition(
            position: animation.drive(
              Tween(begin: const Offset(0, 0.25), end: Offset.zero),
            ),
            child: child,
          ),
        );
        await shown.show(
          page: (child) => Navigator(
            key: navigator,
            onGenerateRoute: (_) =>
                pageOf(Align(alignment: .topLeft, child: child)),
          ),
        );
        shown.add(overflowing(10));
        await tester.pumpAndSettle();
        final inView = find.byKey(const ValueKey<Object?>('a'));
        expect(tester.getRect(inView).top, 240);
        field.requestFocus();
        await tester.pump();
        unawaited(
          navigator.currentState!.push(
            pageOf(
              Focus(focusNode: other, autofocus: true, child: const SizedBox()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(inView, findsNothing);
        expect(other.hasPrimaryFocus, isTrue);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        expect(tester.getRect(inView).top, 240);
        expect(count('a made'), 1);
        expect(field.hasPrimaryFocus, isTrue);
      },
    );

    testWidgets('lies below the dialogs of the navigator around the editor', (
      tester,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      final shown = editorIn(tester);
      await shown.show(
        page: (child) => Padding(
          padding: const .only(left: 20, top: 30, bottom: 100),
          child: Navigator(
            key: navigator,
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (_, _, _) =>
                  Align(alignment: .topLeft, child: child),
            ),
          ),
        ),
      );
      final widget = shown.add(overflowing(10, preference: .belowElseAbove));
      await tester.pumpAndSettle();
      // It has the room of that navigator, which ends at 500.
      expect(tester.getRect(at('a')).top, 270);
      expect(tester.getRect(at('a')).left, 20 + shown.contentLeft);
      sizes['a'] = const Size(50, 215);
      widget.position = const ContentWidgetPosition(
        Position(10, 1),
        preference: .belowElseExact,
      );
      await tester.pump();
      expect(widget.side, ContentWidgetSide.below);
      var taps = 0;
      unawaited(
        navigator.currentState!.push(
          RawDialogRoute<void>(
            pageBuilder: (_, _, _) => GestureDetector(
              behavior: .opaque,
              onTap: () => taps++,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(at('a')));
      expect(taps, 1);
    });

    testWidgets(
      'has its places in a part of the window, also above the keyboard',
      (tester) async {
        final shown = editorIn(tester);
        final widget = shown.add(overflowing(10, preference: .belowElseAbove));
        tester.view.viewInsets = FakeViewPadding(
          bottom: 340 * tester.view.devicePixelRatio,
        );
        addTearDown(tester.view.reset);
        Future<void> show({required double below}) => shown.show(
          page: (child) => MediaQuery.removeViewInsets(
            context: tester.element(find.byType(Overlay).first),
            removeBottom: true,
            child: Padding(
              padding: .only(bottom: below),
              child: Overlay.wrap(
                child: Align(alignment: .topLeft, child: child),
              ),
            ),
          ),
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: .ltr,
            child: MediaQuery.fromView(
              view: tester.view,
              child: Overlay.wrap(child: const SizedBox()),
            ),
          ),
        );
        // The keyboard begins at 260, and the line ends at 240.
        await show(below: 0);
        expect(widget.side, ContentWidgetSide.above);
        sizes['a'] = const Size(50, 190);
        await show(below: 300);
        expect(widget.side, ContentWidgetSide.above);
        tester.view.viewInsets = FakeViewPadding.zero;
        await show(below: 100);
        await tester.pump();
        expect(widget.side, ContentWidgetSide.below);
      },
    );

    testWidgets('is gone when it is taken away, folded or without the editor', (
      tester,
    ) async {
      final shown = editorIn(tester);
      await shown.show();
      final widget = shown.add(overflowing(3));
      await tester.pump();
      shown.editor.view.contentWidgets.remove(widget);
      await tester.pump();
      expect(at('a'), findsNothing);
      expect(widget.side, isNull);
      shown.add(widget);
      await tester.pump();
      expect(at('a'), findsOneWidget);
      shown.editor.viewModel.setHiddenAreas([const Range(3, 1, 3, 1)]);
      await tester.pump();
      expect(at('a'), findsNothing);
      shown.editor.viewModel.setHiddenAreas([]);
      await tester.pump();
      expect(at('a'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(at('a'), findsNothing);
      expect(widget.side, isNull);
      expect(count('a gone'), 3);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('keeps the focus out of view, and comes back for who types', (
      tester,
    ) async {
      final field = FocusNode();
      addTearDown(field.dispose);
      final shown = editorIn(
        tester,
        builder: (context, widget) =>
            Focus(focusNode: field, child: probe(context, widget)),
      );
      await shown.show();
      final widget = shown.add(overflowing(10));
      await tester.pump();
      field.requestFocus();
      await tester.pump();
      expect(field.hasPrimaryFocus, isTrue);
      // It is in view, so the text does not scroll.
      tester.renderObject(at('a')).showOnScreen();
      await tester.pump();
      expect(shown.layout.currentScrollTop, 0);
      shown.scrollTo(top: 5000, left: 100);
      await tester.pump();
      expect(field.hasPrimaryFocus, isTrue);
      expect(widget.side, isNull);
      tester.renderObject(at('a')).showOnScreen();
      await tester.pump();
      expect(shown.layout.currentScrollTop, 216);
      // Only up and down, as its line is wider than the view
      expect(shown.layout.currentScrollLeft, 100);
      expect(tester.getRect(at('a')).top, 24);
      shown.editor.view.contentWidgets.remove(widget);
      await tester.pump();
      expect(shown.textFocus.hasPrimaryFocus, isTrue);
    });

    testWidgets('scrolls what is around the window to where it comes to', (
      tester,
    ) async {
      final page = ScrollController(initialScrollOffset: 200);
      addTearDown(page.dispose);
      final shown = ShownEditor(tester, contentWidgetBuilder: probe);
      await shown.show(
        page: (child) => SingleChildScrollView(
          controller: page,
          child: SizedBox(
            height: 2000,
            child: Overlay.wrap(
              child: Align(
                alignment: .topLeft,
                child: Padding(padding: const .only(top: 300), child: child),
              ),
            ),
          ),
        ),
      );
      final widget = shown.add(
        _widgetAt(5, 1, overflowsEditor: true, keepsWidget: true),
      );
      await tester.pump();
      expect(tester.getRect(at('a')).top, 300 - 200 + 5 * 24);
      widget.position = const ContentWidgetPosition(
        Position(60, 1),
        preference: .below,
      );
      await tester.pump();
      expect(widget.side, isNull);
      tester.renderObject(at('a')).showOnScreen();
      await tester.pumpAndSettle();
      expect(shown.layout.currentScrollTop, 60 * 24 - 240);
      // The page has it in view there.
      expect(page.offset, 200);
      expect(tester.getRect(at('a')).top, 300 - 200 + 240);
    });

    testWidgets('can come while something is built, and go with the editor', (
      tester,
    ) async {
      final shown = editorIn(tester);
      final widget = overflowing(3);
      final comes = ValueNotifier(false);
      addTearDown(comes.dispose);
      await shown.show(
        page: (child) => Stack(
          children: [
            child,
            ValueListenableBuilder(
              valueListenable: comes,
              builder: (_, value, _) {
                if (value) {
                  shown.add(widget);
                }
                return const SizedBox();
              },
            ),
          ],
        ),
      );
      comes.value = true;
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(at('a'), findsOneWidget);
      shown.editor.view.contentWidgets.remove(widget);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'comes and goes with the editor that is shown in the same place',
      (tester) async {
        final without = editorIn(tester);
        final shown = editorIn(tester);
        final widget = shown.add(overflowing(10));
        for (var i = 0; i < 2; i++) {
          await without.show();
          await tester.pump();
          expect(at('a'), findsNothing);
          await shown.show();
          await tester.pump();
          expect(at('a'), findsOneWidget);
        }
        // Nothing of an editor that is not shown any more
        without.add(overflowing(10, content: 'b'));
        await tester.pump();
        expect(at('b'), findsNothing);
        shown.editor.view.contentWidgets.remove(widget);
        await tester.pump();
        await tester.pump();
        expect(find.byType(OverlayPortal), findsNothing);
      },
    );

    testWidgets('has nothing in the window while there is none', (
      tester,
    ) async {
      final shown = editorIn(tester);
      await shown.show();
      Future<void> use() async {
        shown.scrollTo(top: 30);
        await tester.pump();
        shown.editor.model.applyEdits([
          const SingleEditOperation(range: Range(3, 1, 3, 1), text: 'a'),
        ]);
        await tester.pump();
      }

      shown.add(_widgetAt(3, 1, content: 'inside'));
      await use();
      expect(find.byType(OverlayPortal), findsNothing);
      expect(tester.binding.transientCallbackCount, 0);
      // While there is one it looks in each frame whether the editor has moved.
      final widget = shown.add(overflowing(4));
      await use();
      expect(find.byType(OverlayPortal), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 1);
      shown.editor.view.contentWidgets.remove(widget);
      await tester.pumpAndSettle();
      await use();
      expect(find.byType(OverlayPortal), findsNothing);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      shown.add(overflowing(4, content: 'another'));
      await tester.pump();
      expect(at('another'), findsOneWidget);
    });

    testWidgets('stays in the editor where there is no window for it', (
      tester,
    ) async {
      final shown = ShownEditor(tester, contentWidgetBuilder: probe);
      await shown.show();
      final widget = shown.add(overflowing(10, preference: .belowElseAbove));
      await tester.pump();
      expect(tester.getRect(at('a')).bottom, 216);
      expect(widget.side, ContentWidgetSide.above);
    });
  });
}

class _SidePainter(final void Function() _onPaint) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => _onPaint();

  @override
  bool shouldRepaint(_SidePainter oldDelegate) => false;
}

class const _KeptAlive({required final Widget child}) extends StatefulWidget {
  @override
  State<_KeptAlive> createState() => _KeptAliveState();
}

class _KeptAliveState()
    extends State<_KeptAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
