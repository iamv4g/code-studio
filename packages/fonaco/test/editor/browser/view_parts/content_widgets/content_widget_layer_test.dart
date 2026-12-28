@TestOn('vm')
library;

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
}) => ContentWidget(
  position: ContentWidgetPosition(
    Position(lineNumber, column),
    preference: preference,
  ),
  focusesText: focusesText,
  keepsWidget: keepsWidget,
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
    expect(view.contentWidgetsInView.single.widget, widget);
    view.leave();
    expect(view.contentWidgetsInView, isEmpty);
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
}

class _SidePainter(final void Function() _onPaint) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => _onPaint();

  @override
  bool shouldRepaint(_SidePainter oldDelegate) => false;
}
