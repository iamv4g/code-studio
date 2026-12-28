@TestOn('vm')
library;

import 'package:donaco/donaco.dart'
    show
        ContentWidget,
        ContentWidgetPosition,
        EditorOptions,
        EditorScrollbarOptions,
        OverlayCorner,
        OverlayWidget,
        OverlayWidgetPlace,
        Position;
import 'package:donaco/view.dart' show ContentWidgetTarget, OverlayWidgetTarget;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/probe.dart';
import '../../../../support/shown_editor.dart';
import '../../../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);

  final counts = <String, int>{};
  setUp(counts.clear);
  Finder at(Object content) =>
      find.byKey(ValueKey<Object?>(content), skipOffstage: false);

  /// 80 by 30 pixels.
  Widget probe(BuildContext _, OverlayWidget widget) => Probe(
    '${widget.content}',
    counts: counts,
    child: SizedBox(key: ValueKey(widget.content), width: 80, height: 30),
  );

  testWidgets('is at its place in the first picture, and stays there', (
    tester,
  ) async {
    final shown = ShownEditor(tester, overlayWidgetBuilder: probe);
    await shown.show();
    final first = shown.addOverlay(
      OverlayWidget(
        place: const .corner(.topRight, stackOrdinal: 1),
        content: 'a',
      ),
    );
    shown
      ..addOverlay(
        OverlayWidget(
          place: const .corner(.topRight, stackOrdinal: 2),
          content: 'b',
        ),
      )
      ..addOverlay(
        OverlayWidget(place: const .at(left: 7, top: 9), content: 'c'),
      )
      ..addOverlay(OverlayWidget(content: 'nowhere'));
    await tester.pump();
    final layout = shown.editor.view.layoutInfo;
    final left =
        400.0 -
        2 * layout.verticalScrollbarWidth -
        layout.minimap.minimapWidth -
        80;
    expect(tester.getTopLeft(at('a')), Offset(left, 0));
    expect(tester.getTopLeft(at('b')), Offset(left, 30));
    expect(tester.getTopLeft(at('c')), const Offset(7, 9));
    expect(at('nowhere'), findsNothing);
    final before = Map.of(counts);
    shown.scrollTo(top: 100, left: 50);
    await tester.pump();
    expect(tester.getTopLeft(at('a')), Offset(left, 0));
    expect(counts, before);
    // The other one goes up, and nothing of it is built.
    shown.editor.view.overlayWidgets.remove(first);
    await tester.pump();
    expect(tester.getTopLeft(at('b')), Offset(left, 0));
    expect(counts, {...before, 'a gone': 1});
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('moves when the editor changes', (tester) async {
    final shown = ShownEditor(tester, overlayWidgetBuilder: probe);
    await shown.show();
    shown.addOverlay(
      OverlayWidget(place: const .corner(.topRight), content: 'a'),
    );
    await tester.pump();
    final before = tester.getTopLeft(at('a')).dx;
    shown.editor.editor.updateOptions(
      EditorOptions(
        scrollbar: const EditorScrollbarOptions(verticalScrollbarSize: 30),
      ),
    );
    await tester.pump();
    expect(tester.getTopLeft(at('a')).dx, isNot(before));
  });

  testWidgets('is gone while it has no place', (tester) async {
    final shown = ShownEditor(tester, overlayWidgetBuilder: probe);
    await shown.show();
    final widget = shown.addOverlay(
      OverlayWidget(place: const .corner(.topRight), content: 'a'),
    );
    await tester.pump();
    widget.place = null;
    await tester.pump();
    expect(at('a'), findsNothing);
    expect(counts['a gone'], 1);
  });

  testWidgets('gives the text the least width at once', (tester) async {
    final shown = ShownEditor(tester, overlayWidgetBuilder: probe);
    await shown.show();
    shown.addOverlay(OverlayWidget(minContentWidth: 5000));
    expect(shown.layout.scrollWidth, 5000);
    await tester.pumpAndSettle();
  });

  testWidgets('is not larger than the editor, and in front of the others', (
    tester,
  ) async {
    const key = ValueKey('overlay');
    final shown = ShownEditor(
      tester,
      contentWidgetBuilder: (_, _) => const SizedBox(width: 100, height: 100),
      overlayWidgetBuilder: (_, _) =>
          const SizedBox(key: key, width: 9999, height: 9999),
    );
    await shown.show();
    final widget = shown.addOverlay(
      OverlayWidget(place: const .at(left: 0, top: 0)),
    );
    shown.add(
      ContentWidget(
        position: const ContentWidgetPosition(
          Position(1, 1),
          preference: .exact,
        ),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byKey(key)), const Size(400, 240));
    final view = shown.editor.view;
    final place = Offset(shown.contentLeft + 10, 10);
    expect(view.getTargetAt(place), isA<OverlayWidgetTarget>());
    widget.place = null;
    await tester.pump();
    expect(view.getTargetAt(place), isA<ContentWidgetTarget>());
  });

  group('the mouse', () {
    /// A widget over the whole right side, also over the scrollbar.
    Future<ShownEditor> showWide(WidgetTester tester) async {
      final shown = ShownEditor(
        tester,
        overlayWidgetBuilder: (_, _) => const SizedBox(width: 400, height: 100),
      );
      await shown.show();
      shown.addOverlay(OverlayWidget(place: const .at(left: 0, top: 0)));
      await tester.pumpAndSettle();
      return shown;
    }

    testWidgets('is on it before the text and the scrollbar', (tester) async {
      final shown = await showWide(tester);
      final view = shown.editor.view;
      for (final x in [2.0, 200.0, 398.0]) {
        expect(view.getTargetAt(Offset(x, 50)), isA<OverlayWidgetTarget>());
        expect(
          view.getTargetAt(Offset(x, 150)),
          isNot(isA<OverlayWidgetTarget>()),
        );
      }
      final before = shown.editor.viewModel.selections;
      await tester.tapAt(const Offset(398, 90), kind: .mouse);
      await tester.tapAt(const Offset(200, 50), kind: .mouse);
      await tester.tapAt(const Offset(200, 50));
      await tester.pumpAndSettle();
      expect(shown.layout.currentScrollTop, 0);
      expect(shown.editor.viewModel.selections, before);
      expect(shown.textFocus.hasFocus, isFalse);
    });

    testWidgets('does not reach the scrollbar below it', (tester) async {
      final shown = await showWide(tester);
      final view = shown.editor.view;
      const onIt = Offset(395, 50);
      const below = Offset(395, 150);
      final mouse = await tester.createGesture(kind: .mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await tester.pump();
      await mouse.moveTo(const Offset(200, 150));
      expect(view.scrollbar.contains(onIt), isTrue);
      await mouse.down(onIt);
      await mouse.up();
      expect(shown.layout.currentScrollTop, 0);
      await mouse.moveTo(onIt);
      // It stays seen, as with the mouse on the text.
      await tester.pump(const Duration(seconds: 2));
      expect(view.scrollbar.contains(onIt), isTrue);
      await mouse.down(onIt);
      await mouse.up();
      expect(shown.layout.currentScrollTop, 0);
      await mouse.moveTo(below);
      await mouse.down(below);
      await mouse.up();
      expect(shown.layout.currentScrollTop, greaterThan(0));
      await tester.pumpAndSettle();
    });

    testWidgets('scrolls the text over it with the wheel and the trackpad, but '
        'not with a finger', (tester) async {
      final shown = await showWide(tester);
      Future<double> scrolled(Future<void> Function() scroll) async {
        shown.scrollTo(top: 0);
        await scroll();
        await tester.pumpAndSettle();
        return shown.layout.currentScrollTop.toDouble();
      }

      for (final (place, isOnWidget) in [
        (const Offset(200, 50), true),
        (const Offset(200, 150), false),
      ]) {
        final byWheel = await scrolled(
          () => tester.sendEventToBinding(
            PointerScrollEvent(
              position: place,
              scrollDelta: const Offset(0, 10),
            ),
          ),
        );
        expect(byWheel, greaterThan(0));
        final byTrackpad = await scrolled(() async {
          final fingers = await tester.createGesture(kind: .trackpad);
          await fingers.panZoomStart(place);
          await fingers.panZoomUpdate(place, pan: const Offset(0, -30));
          await fingers.panZoomEnd();
        });
        expect(byTrackpad, greaterThan(0));
        final byFinger = await scrolled(() async {
          final finger = await tester.startGesture(place);
          await finger.moveBy(const Offset(0, -30));
          await finger.moveBy(const Offset(0, -10));
          await finger.up();
        });
        expect(byFinger, isOnWidget ? 0 : greaterThan(0));
      }
    });
  });

  testWidgets('the focus goes to the text when it goes', (tester) async {
    final field = FocusNode();
    addTearDown(field.dispose);
    final shown = ShownEditor(
      tester,
      overlayWidgetBuilder: (_, _) =>
          Focus(focusNode: field, child: const SizedBox(width: 80, height: 30)),
    );
    await shown.show();
    final widget = shown.addOverlay(
      OverlayWidget(place: const .corner(.topRight)),
    );
    await tester.pump();
    field.requestFocus();
    await tester.pump();
    expect(field.hasPrimaryFocus, isTrue);
    // Not only because it scrolls
    shown.scrollTo(top: 5000);
    await tester.pump();
    expect(field.hasPrimaryFocus, isTrue);
    widget.place = null;
    await tester.pump();
    expect(shown.textFocus.hasPrimaryFocus, isTrue);
  });

  group('one that overflows the editor', () {
    OverlayWidget overflowing(
      OverlayWidgetPlace? place, {
      Object content = 'a',
      double minContentWidth = 0,
    }) => OverlayWidget(
      place: place,
      content: content,
      minContentWidth: minContentWidth,
      overflowsEditor: true,
    );

    ShownEditor editorIn(WidgetTester tester) =>
        ShownEditor(tester, hasWindow: true, overlayWidgetBuilder: probe);

    testWidgets('is beside the editor in the first picture, and stays there', (
      tester,
    ) async {
      final shown = editorIn(tester);
      await shown.show(at: const Offset(20, 30));
      final widget = shown.addOverlay(
        overflowing(const .at(left: 380, top: 230)),
      );
      shown.addOverlay(
        OverlayWidget(place: const .at(left: 380, top: 230), content: 'inside'),
      );
      shown.addOverlay(overflowing(null, content: 'nowhere'));
      await tester.pump();
      expect(tester.getRect(at('a')), const Rect.fromLTWH(400, 260, 80, 30));
      // It is not cut off at the edges of the editor, as the other one.
      expect(shown.editor.view.widgetAt(const Offset(455, 255)), widget);
      expect(at('nowhere'), findsNothing);
      final before = {...counts};
      expect(before, {
        for (final name in ['a', 'inside'])
          for (final what in ['made', 'built', 'laid out', 'painted'])
            '$name $what': 1,
      });
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      shown.scrollTo(top: 100, left: 50);
      await tester.pump();
      expect(tester.getRect(at('a')).topLeft, const Offset(400, 260));
      expect(counts, before);
      // The editor moves, and it goes along in the same picture.
      await shown.show(at: const Offset(60, 5));
      expect(tester.getRect(at('a')).topLeft, const Offset(440, 235));
      widget.place = null;
      await tester.pump();
      expect(at('a'), findsNothing);
      expect(shown.editor.view.widgetAt(const Offset(455, 255)), isNull);
    });

    testWidgets('can be larger than the editor, and is stacked with those that '
        'overflow too', (tester) async {
      final shown = ShownEditor(
        tester,
        hasWindow: true,
        overlayWidgetBuilder: (_, widget) => SizedBox(
          key: ValueKey(widget.content),
          width: widget.content == 'large' ? 5000 : 80,
          height: widget.content == 'large' ? 5000 : 30,
        ),
      );
      await shown.show();
      shown
        ..addOverlay(
          OverlayWidget(place: const .corner(.topRight), content: 'inside'),
        )
        ..addOverlay(
          overflowing(
            const .corner(.topRight, stackOrdinal: 2),
            content: 'second',
          ),
        )
        ..addOverlay(
          overflowing(
            const .corner(.topRight, stackOrdinal: 1),
            content: 'first',
          ),
        );
      await tester.pump();
      final left = tester.getTopLeft(at('inside')).dx;
      expect(tester.getTopLeft(at('inside')), Offset(left, 0));
      expect(tester.getTopLeft(at('first')), Offset(left, 0));
      expect(tester.getTopLeft(at('second')), Offset(left, 30));
      shown.addOverlay(
        overflowing(const .at(left: 0, top: 0), content: 'large'),
      );
      await tester.pump();
      expect(tester.getSize(at('large')), const Size(800, 600));
      // The last one is in front.
      expect(
        shown.editor.view.widgetAt(Offset(left + 5, 5)),
        isA<OverlayWidget>().having((it) => it.content, 'content', 'large'),
      );
    });

    testWidgets('gives the text the least width at once', (tester) async {
      final shown = editorIn(tester);
      await shown.show();
      final before = shown.layout.scrollWidth;
      final widget = shown.addOverlay(
        overflowing(const .at(left: 0, top: 0), minContentWidth: 5000),
      );
      expect(shown.layout.scrollWidth, greaterThan(before));
      shown.editor.view.overlayWidgets.remove(widget);
      expect(shown.layout.scrollWidth, before);
      await tester.pump();
      expect(at('a'), findsNothing);
    });

    testWidgets('is in front of a content widget, also for the mouse', (
      tester,
    ) async {
      final shown = ShownEditor(
        tester,
        hasWindow: true,
        contentWidgetBuilder: (_, _) => const SizedBox(width: 50, height: 30),
        overlayWidgetBuilder: probe,
      );
      shown.add(
        ContentWidget(
          position: const ContentWidgetPosition(
            Position(10, 1),
            preference: .below,
          ),
          overflowsEditor: true,
        ),
      );
      await shown.show();
      final place = Offset(shown.contentLeft + 5, 245);
      expect(shown.editor.view.getTargetAt(place), isA<ContentWidgetTarget>());
      final widget = shown.addOverlay(
        overflowing(.at(left: shown.contentLeft, top: 240)),
      );
      await tester.pump();
      expect(shown.editor.view.widgetAt(place), widget);
    });

    testWidgets('has the mouse, and what lies below it gets nothing', (
      tester,
    ) async {
      final shown = editorIn(tester);
      var presses = 0;
      await shown.show(
        page: (child) => Listener(
          behavior: .opaque,
          onPointerDown: (_) => presses++,
          child: SizedBox.expand(
            child: Align(alignment: .topLeft, child: child),
          ),
        ),
      );
      final widget = shown.addOverlay(
        overflowing(const .at(left: 380, top: 220)),
      );
      await tester.pumpAndSettle();
      final before = shown.editor.viewModel.selections;
      for (final place in const [Offset(390, 230), Offset(450, 245)]) {
        expect(
          shown.editor.view.getTargetAt(place),
          isA<OverlayWidgetTarget>().having(
            (it) => it.widget,
            'widget',
            widget,
          ),
        );
        await tester.tapAt(place, kind: .mouse);
        await tester.tapAt(place);
        await tester.pumpAndSettle();
        expect(shown.layout.currentScrollTop, 0);
        // The wheel goes to the text, as over one in the editor.
        await tester.sendEventToBinding(
          PointerScrollEvent(position: place, scrollDelta: const Offset(0, 90)),
        );
        await tester.pumpAndSettle();
        expect(shown.layout.currentScrollTop, greaterThan(0));
        shown.scrollTo(top: 0);
        await tester.pump();
      }
      expect(presses, 0);
      expect(shown.editor.viewModel.selections, before);
      await tester.tapAt(const Offset(500, 300));
      expect(presses, 1);
    });

    testWidgets('gives the focus to the text when it goes, and may be hidden '
        'with the editor', (tester) async {
      final field = FocusNode();
      addTearDown(field.dispose);
      final shown = ShownEditor(
        tester,
        hasWindow: true,
        overlayWidgetBuilder: (context, widget) =>
            Focus(focusNode: field, child: probe(context, widget)),
      );
      Future<void> show({required bool isVisible}) => shown.show(
        page: (child) => Visibility.maintain(visible: isVisible, child: child),
      );
      await show(isVisible: true);
      final widget = shown.addOverlay(
        overflowing(const .at(left: 390, top: 0)),
      );
      await tester.pump();
      field.requestFocus();
      await tester.pump();
      expect(field.hasPrimaryFocus, isTrue);
      widget.place = null;
      await tester.pump();
      expect(shown.textFocus.hasPrimaryFocus, isTrue);
      widget.place = const .at(left: 390, top: 0);
      await tester.pump();
      expect(at('a'), findsOneWidget);
      final inView = find.byKey(const ValueKey<Object?>('a'));
      await show(isVisible: false);
      expect(inView, findsNothing);
      await show(isVisible: true);
      expect(inView, findsOneWidget);
      expect(counts['a made'], 2);
      // One that is taken away meanwhile is not kept with the others.
      await show(isVisible: false);
      expect(counts['a gone'], 1);
      shown.editor.view.overlayWidgets.remove(widget);
      await tester.pump();
      expect(counts['a gone'], 2);
    });

    testWidgets(
      'stands in the corners of an editor that is shown larger or smaller',
      (tester) async {
        for (final scale in [0.5, 1.0, 1.5]) {
          final shown = editorIn(tester);
          for (final corner in OverlayCorner.values) {
            for (final overflows in [true, false]) {
              shown.addOverlay(
                OverlayWidget(
                  place: .corner(corner),
                  overflowsEditor: overflows,
                  content: (corner, overflows),
                ),
              );
            }
          }
          await shown.show(scale: scale, at: const Offset(100, 100));
          await tester.pump();
          for (final corner in OverlayCorner.values) {
            final Alignment alignment = switch (corner) {
              .topRight => .topRight,
              .bottomRight => .bottomRight,
              .topCenter => .topCenter,
            };
            expect(
              alignment.withinRect(tester.getRect(at((corner, true)))),
              within(
                distance: 0.51,
                from: alignment.withinRect(tester.getRect(at((corner, false)))),
              ),
              reason: '$corner $scale',
            );
          }
          await tester.pumpWidget(const SizedBox());
        }
      },
    );

    testWidgets('stays in the editor where there is no window for it', (
      tester,
    ) async {
      final shown = ShownEditor(tester, overlayWidgetBuilder: probe);
      await shown.show();
      shown.addOverlay(overflowing(const .at(left: 380, top: 10)));
      await tester.pump();
      expect(tester.getTopLeft(at('a')), const Offset(380, 10));
      expect(
        shown.editor.view.widgetAt(const Offset(385, 15)),
        isA<OverlayWidget>(),
      );
      expect(shown.editor.view.widgetAt(const Offset(455, 15)), isNull);
    });
  });
}
