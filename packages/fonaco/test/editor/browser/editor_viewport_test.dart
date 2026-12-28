@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/editor/browser/view_parts/content_widgets/content_widget_layer.dart';
import 'package:fonaco/src/editor/browser/view_parts/glyph_margin/glyph_margin_widget_layer.dart';
import 'package:fonaco/src/editor/browser/view_parts/overlay_widgets/overlay_widget_layer.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_zones/zone_widgets.dart';

import '../../support/shown_editor.dart';
import '../../support/test_editor.dart';
import '../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;

  /// Shows an editor of 400 by 240 pixels in the middle of the window.
  Future<void> show(
    WidgetTester tester, {
    EditorOptions? options,
    PartStyle? Function(String className)? styleOfDecoration,
    Widget Function(Widget editor)? around,
  }) async {
    editor = TestEditor(
      List.filled(1000, 'x' * 100).join('\n'),
      options: options,
      styleOfDecoration: styleOfDecoration,
    );
    addTearDown(editor.dispose);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final viewport = SizedBox(
      width: 400,
      height: 240,
      child: EditorViewport(
        view: editor.view,
        configuration: editor.configuration,
      ),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Center(child: around?.call(viewport) ?? viewport),
      ),
    );
  }

  final viewport = find.byType(EditorViewport);
  int top() => editor.layout.currentScrollTop;

  /// How often each layer was painted.
  List<int> countPaints() {
    final counts = [0, 0];
    for (final (i, layer) in [
      editor.view.textLayer,
      editor.view.scrollLayer,
    ].indexed) {
      layer.addListener(() => counts[i]++);
    }
    return counts;
  }

  group('EditorViewport', () {
    testWidgets('gives the editor its room and paints it at once', (
      tester,
    ) async {
      await show(tester);
      final EditorEnvironment(:width, :height, :pixelRatio) =
          editor.configuration.environment;
      expect((width, height), (400, 240));
      expect(pixelRatio, tester.view.devicePixelRatio);
      expect(editor.view.getLineWidth(1), 1200);
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: EditorViewport(
            view: editor.view,
            configuration: editor.configuration,
          ),
        ),
      );
      final layout = editor.configuration.options.get(.layoutInfo);
      expect((layout.width, layout.height), (800, 600));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('has something for the zones only with a builder', (
      tester,
    ) async {
      await show(tester);
      editor.view.zones.changeZones(
        (change) => change.add(ViewZone(afterLineNumber: 1)),
      );
      Widget build(BuildContext context, ViewZone zone) =>
          const Placeholder(strokeWidth: 0);
      for (final (inText, inMargin) in const [
        (false, false),
        (true, false),
        (false, true),
        (true, true),
      ]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: .ltr,
            child: EditorViewport(
              view: editor.view,
              configuration: editor.configuration,
              zoneBuilder: inText ? build : null,
              zoneMarginBuilder: inMargin ? build : null,
            ),
          ),
        );
        final hasBuilder = inText || inMargin;
        expect(
          find.byType(ZoneWidgets),
          hasBuilder ? findsOneWidget : findsNothing,
        );
        final contentLeft = editor.view.layoutInfo.contentLeft.toDouble();
        expect(
          {
            for (final it in find.byType(Placeholder).evaluate())
              (it.renderObject! as RenderBox).localToGlobal(.zero),
          },
          {
            if (inText) Offset(contentLeft, 24),
            if (inMargin) const Offset(0, 24),
          },
        );
      }
    });

    testWidgets(
      'has something in front of the window only with a builder and an '
      'overlay',
      (tester) async {
        await show(tester);
        final view = editor.view;
        view.contentWidgets
          ..add(
            ContentWidget(
              position: const ContentWidgetPosition(
                Position(1, 1),
                preference: .below,
              ),
              overflowsEditor: true,
              content: 'content',
            ),
          )
          ..add(
            ContentWidget(
              position: const ContentWidgetPosition(
                Position(1, 1),
                preference: .below,
              ),
              content: 'content inside',
            ),
          );
        view.overlayWidgets.add(
          OverlayWidget(
            place: const .at(left: 380, top: 0),
            overflowsEditor: true,
            content: 'overlay',
          ),
        );
        Widget box(Object? content) => SizedBox(
          key: ValueKey(content),
          width: 90,
          height: 500,
          child: const Placeholder(strokeWidth: 0),
        );
        for (final (hasWindow, hasContent, hasOverlay) in const [
          (false, true, true),
          (true, true, true),
          (true, true, false),
          (true, false, true),
          (true, false, false),
        ]) {
          final child = Align(
            alignment: .topLeft,
            child: SizedBox(
              width: 400,
              height: 240,
              child: EditorViewport(
                view: view,
                configuration: editor.configuration,
                contentWidgetBuilder: hasContent
                    ? (_, widget) => box(widget.content)
                    : null,
                overlayWidgetBuilder: hasOverlay
                    ? (_, widget) => box(widget.content)
                    : null,
              ),
            ),
          );
          await tester.pumpWidget(
            Directionality(
              textDirection: .ltr,
              child: hasWindow ? Overlay.wrap(child: child) : child,
            ),
          );
          double? heightOf(String content) =>
              switch (find.byKey(ValueKey<Object?>(content))) {
                final it when tester.any(it) => tester.getSize(it).height,
                _ => null,
              };
          final inEditor = view.widgetRoom.maxHeight;
          expect(
            [
              for (final it in ['content', 'content inside', 'overlay'])
                heightOf(it),
            ],
            [
              if (hasContent) ...[
                hasWindow ? 500 : inEditor,
                inEditor,
              ] else ...[
                null,
                null,
              ],
              if (hasOverlay) hasWindow ? 500 : 240 else null,
            ],
          );
        }
      },
    );

    testWidgets('scrolls and stops with what is in front of the window', (
      tester,
    ) async {
      await show(tester);
      final view = editor.view;
      view.overlayWidgets.add(
        OverlayWidget(
          place: const .at(left: 420, top: 0),
          overflowsEditor: true,
        ),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Overlay.wrap(
            child: Align(
              alignment: .topLeft,
              child: SizedBox(
                width: 400,
                height: 240,
                child: EditorViewport(
                  view: view,
                  configuration: editor.configuration,
                  overlayWidgetBuilder: (_, _) =>
                      const SizedBox(width: 90, height: 90),
                ),
              ),
            ),
          ),
        ),
      );
      const place = Offset(450, 40);
      await tester.sendEventToBinding(
        const PointerScrollEvent(position: place, scrollDelta: Offset(0, 60)),
      );
      await tester.pumpAndSettle();
      final byWheel = top();
      expect(byWheel, greaterThan(0));
      final fingers = await tester.createGesture(kind: .trackpad);
      await fingers.panZoomStart(place, timeStamp: .zero);
      for (var i = 1; i <= 5; i++) {
        await fingers.panZoomUpdate(
          place,
          pan: Offset(0, -30.0 * i),
          timeStamp: Duration(milliseconds: 10 * i),
        );
      }
      await fingers.panZoomEnd(timeStamp: const Duration(milliseconds: 55));
      expect(top(), greaterThan(byWheel));
      expect(view.wheel.isGoingOn, isTrue);
      // A press stops it, also on the widget.
      final press = await tester.startGesture(place, kind: .mouse);
      expect(view.wheel.isGoingOn, isFalse);
      await press.up();
      await tester.pumpAndSettle();
    });

    testWidgets('shows the scrollbars while the mouse is on a widget, in the '
        'editor or beside it', (tester) async {
      await show(tester);
      final view = editor.view;
      const box = SizedBox(key: ValueKey('widget'), width: 90, height: 60);
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Overlay.wrap(
            child: Align(
              alignment: .topLeft,
              child: SizedBox(
                width: 400,
                height: 240,
                child: EditorViewport(
                  view: view,
                  configuration: editor.configuration,
                  contentWidgetBuilder: (_, _) => box,
                  overlayWidgetBuilder: (_, _) => box,
                ),
              ),
            ),
          ),
        ),
      );
      const slider = Offset(395, 5);
      for (final (isOverlay, overflows) in const [
        (false, false),
        (false, true),
        (true, false),
        (true, true),
      ]) {
        final void Function() remove;
        if (isOverlay) {
          final widget = OverlayWidget(
            place: .at(left: 150, top: overflows ? 250 : 80),
            overflowsEditor: overflows,
          );
          view.overlayWidgets.add(widget);
          remove = () => view.overlayWidgets.remove(widget);
        } else {
          final widget = ContentWidget(
            position: ContentWidgetPosition(
              Position(overflows ? 10 : 3, 5),
              preference: .below,
            ),
            overflowsEditor: overflows,
          );
          view.contentWidgets.add(widget);
          remove = () => view.contentWidgets.remove(widget);
        }
        await tester.pumpAndSettle(const Duration(seconds: 1));
        expect(view.scrollbar.contains(slider), isFalse);
        final onWidget = tester.getCenter(find.byKey(const ValueKey('widget')));
        expect(onWidget.dy > 240, overflows);
        final mouse = await tester.createGesture(kind: .mouse);
        await mouse.addPointer(location: const Offset(100, 100));
        for (final (place, isSeen) in [
          (const Offset(101, 100), true),
          (onWidget, true),
          (const Offset(600, 500), false),
          (onWidget, true),
          (const Offset(600, 500), false),
        ]) {
          await mouse.moveTo(place);
          await tester.pumpAndSettle(const Duration(seconds: 1));
          expect(view.scrollbar.contains(slider), isSeen, reason: '$place');
        }
        await mouse.removePointer();
        remove();
      }
    });

    testWidgets('does not light up a slider below an overlay widget', (
      tester,
    ) async {
      final shown = ShownEditor(
        tester,
        overlayWidgetBuilder: (_, _) => const SizedBox(width: 400, height: 100),
      );
      await shown.show();
      shown.addOverlay(OverlayWidget(place: const .at(left: 0, top: 0)));
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: .mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      Future<Color> colorOfSlider(Offset place, {required Offset at}) async {
        await mouse.moveTo(at);
        // Until the scrollbar is seen
        shown.editor
          ..nextFrame(200)
          ..nextFrame();
        final picture = await tester.runAsync(shown.editor.draw);
        return picture!.colorAt(place.dx.toInt(), place.dy.toInt());
      }

      const below = Offset(395, 121);
      const behind = Offset(395, 5);
      const onText = Offset(200, 150);
      final color = await colorOfSlider(behind, at: onText);
      expect(await colorOfSlider(below, at: onText), isNot(color));
      expect(await colorOfSlider(behind, at: behind), color);
      shown.scrollTo(top: 12000);
      expect(await colorOfSlider(below, at: onText), color);
      expect(await colorOfSlider(below, at: below), isNot(color));
    });

    testWidgets('shows a zone that is wider than the text in one frame', (
      tester,
    ) async {
      await show(tester);
      await tester.pumpAndSettle();
      final counts = countPaints();
      final width = editor.layout.scrollWidth;
      editor.view.zones.changeZones(
        (change) => change.add(ViewZone(afterLineNumber: 1, minWidth: 5000)),
      );
      expect((width < 5000, editor.layout.scrollWidth), (true, 5000));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(counts, [1, 1]);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets(
      'paints a content widget over the text, and under the ruler and '
      'the scrollbars',
      (tester) async {
        await show(
          tester,
          options: EditorOptions(
            // With it their room ends before the ruler.
            minimap: const EditorMinimapOptions(enabled: false),
            scrollbar: const EditorScrollbarOptions(
              horizontal: .visible,
              // Its slider would lie on the ruler.
              vertical: .hidden,
            ),
          ),
        );
        // The scrollbar has come.
        editor.now = 1000;
        const own = Color(0xffff00ff);
        editor.view.contentWidgets.add(
          ContentWidget(
            position: const ContentWidgetPosition(
              Position(1, 1),
              preference: .exact,
            ),
          ),
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: .ltr,
            child: EditorViewport(
              view: editor.view,
              configuration: editor.configuration,
              contentWidgetBuilder: (_, _) => const ColoredBox(
                color: own,
                child: SizedBox(width: 9999, height: 9999),
              ),
            ),
          ),
        );
        final Size(:width, :height) = tester.getSize(viewport);
        final scale = tester.view.devicePixelRatio;
        final image =
            (tester.binding.renderViews.first.debugLayer! as OffsetLayer)
                .toImageSync(Offset.zero & Size(width, height) * scale);
        final pixels = (await tester.runAsync(image.toByteData))!;
        image.dispose();
        Set<int> colorsIn(Rect area) => {
          for (var y = area.top * scale; y < area.bottom * scale; y++)
            for (var x = area.left * scale; x < area.right * scale; x++)
              pixels.getUint32((y * width * scale + x).toInt() * 4),
        };

        const ownBytes = 0xff00ffff;
        final contentLeft = editor.view.contentArea.left;
        expect(colorsIn(Rect.fromLTWH(contentLeft, 0, 200, 48)), {ownBytes});
        final onScrollbar = Rect.fromLTWH(contentLeft, height - 6, 100, 1);
        expect(editor.view.scrollbar.contains(onScrollbar.center), isTrue);
        expect(colorsIn(onScrollbar), isNot(contains(ownBytes)));
        // The mark of the cursor in the first line.
        final onRuler = Rect.fromLTWH(width - 5, 0, 1, 1);
        expect(colorsIn(onRuler), isNot(contains(ownBytes)));
      },
    );

    testWidgets('paints only what has changed', (tester) async {
      await show(tester);
      final counts = countPaints();
      await tester.pump();
      expect(counts, [0, 0]);

      editor.layout.setScrollPosition(.immediate, scrollTop: 100);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(counts, [1, 1]);
      expect(editor.view.getLineWidth(14), 1200);

      editor.model.applyEdits([
        const SingleEditOperation(range: Range(5, 1, 5, 2), text: 'y'),
      ]);
      await tester.pump();
      expect(counts, [2, 1]);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('scrolls with the wheel', (tester) async {
      await show(tester);
      final pointer = TestPointer(1, .mouse)..hover(tester.getCenter(viewport));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
      // Flutter tells of 100 pixels for a notch on Android, which the tests are.
      expect(top(), 50);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(top(), 300);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect((top(), editor.layout.currentScrollLeft), (300, 50));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('scrolls as far for a notch on each system', (tester) async {
      await show(tester);
      final pointer = TestPointer(1, .mouse)..hover(tester.getCenter(viewport));
      for (final (i, system) in TargetPlatform.values.indexed) {
        debugDefaultTargetPlatformOverride = system;
        // What the engine of Flutter tells of one.
        final notch = switch (system) {
          .macOS || .iOS => 40.0,
          .linux => 53.0,
          // Of the screen, which has another scale here.
          .windows => 100.0 / tester.view.devicePixelRatio,
          .android || .fuchsia => 100.0,
        };
        await tester.sendEventToBinding(pointer.scroll(Offset(0, 4 * notch)));
        debugDefaultTargetPlatformOverride = null;
        expect(top(), 200 * (i + 1), reason: '$system');
      }
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets(
      'leaves what is around it alone, if the user does not want it',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await show(
          tester,
          around: (editor) => SingleChildScrollView(
            controller: controller,
            child: SizedBox(height: 2000, child: Center(child: editor)),
          ),
        );
        controller.jumpTo(700);
        await tester.pump();
        final pointer = TestPointer(1, .mouse)
          ..hover(tester.getCenter(viewport));
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
        expect(controller.offset, 700);
        editor.configuration.updateOptions(
          EditorOptions(
            scrollbar: const EditorScrollbarOptions(
              alwaysConsumeMouseWheel: false,
            ),
          ),
        );
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
        expect(controller.offset, 600);
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
        expect((top(), controller.offset), (50, 600));
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets('follows two fingers on a trackpad, and goes on after them', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await show(
        tester,
        around: (editor) => SingleChildScrollView(
          controller: controller,
          child: SizedBox(height: 2000, child: Center(child: editor)),
        ),
      );
      controller.jumpTo(700);
      await tester.pump();
      final center = tester.getCenter(viewport);
      final gesture = await tester.createGesture(kind: .trackpad);
      await gesture.panZoomStart(center);
      for (var i = 1; i <= 10; i++) {
        await gesture.panZoomUpdate(
          center,
          pan: Offset(0, -8.0 * i),
          timeStamp: Duration(milliseconds: 16 * i),
        );
      }
      expect(top(), 100);
      await gesture.panZoomEnd(timeStamp: const Duration(milliseconds: 170));
      expect(editor.view.wheel.isGoingOn, isTrue);
      editor.nextFrame();
      expect(top(), greaterThan(105));
      expect(controller.offset, 700);

      // A finger on the trackpad holds the text.
      await gesture.panZoomStart(
        center,
        timeStamp: const Duration(milliseconds: 200),
      );
      expect(editor.view.wheel.isGoingOn, isFalse);
      await gesture.panZoomEnd(timeStamp: const Duration(milliseconds: 210));
      expect(editor.view.wheel.isGoingOn, isFalse);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('turns the movement of two fingers to the side with shift, except on macOS, '
        'and takes the speed as the system does', (tester) async {
      await show(tester, options: EditorOptions(inertialScroll: true));
      final center = tester.getCenter(viewport);
      final isMac = defaultTargetPlatform == .macOS;
      final expected = isMac
          ? MacOSScrollViewFlingVelocityTracker(.trackpad)
          : VelocityTracker.withKind(.trackpad);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      final gesture = await tester.createGesture(kind: .trackpad);
      await gesture.panZoomStart(center);
      // Faster and faster, which the two ways to compute the speed see
      // differently.
      var pan = Offset.zero;
      for (var i = 1; i <= 8; i++) {
        pan += Offset(0, -4.0 * i);
        final time = Duration(milliseconds: 16 * i);
        expected.addPosition(time, pan);
        await gesture.panZoomUpdate(center, pan: pan, timeStamp: time);
      }
      int moved() => isMac ? top() : editor.layout.currentScrollLeft;
      // 144 pixels, of which a notch has 40 or 53. Each movement is rounded up, on
      // Linux after it is cut to a whole 120th of a notch.
      expect((
        top(),
        editor.layout.currentScrollLeft,
      ), isMac ? (180, 0) : (0, 138));

      await gesture.panZoomEnd(timeStamp: const Duration(milliseconds: 129));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      editor.nextFrame(100);
      final speed = expected.getVelocity().pixelsPerSecond.distance;
      final distance = FrictionSimulation(
        0.135,
        0,
        speed,
        constantDeceleration: 1400,
      ).x(0.1);
      expect(
        moved(),
        isMac
            ? closeTo(180 + 50 / 40 * distance, 1)
            : closeTo(138 + 50 / 53 * distance, 1),
      );
      await tester.pump(const Duration(seconds: 2));
    }, variant: const TargetPlatformVariant({.macOS, .linux}));

    testWidgets(
      'goes on after the fingers where the system does, or the user wants it',
      (tester) async {
        await show(tester);
        final center = tester.getCenter(viewport);
        Future<bool> goesOn(TargetPlatform system) async {
          debugDefaultTargetPlatformOverride = system;
          final gesture = await tester.createGesture(kind: .trackpad);
          await gesture.panZoomStart(center);
          for (var i = 1; i <= 10; i++) {
            await gesture.panZoomUpdate(
              center,
              pan: Offset(0, -8.0 * i),
              timeStamp: Duration(milliseconds: 16 * i),
            );
          }
          await gesture.panZoomEnd(
            timeStamp: const Duration(milliseconds: 170),
          );
          debugDefaultTargetPlatformOverride = null;
          return editor.view.wheel.isGoingOn;
        }

        expect(await goesOn(.macOS), isTrue);
        expect(await goesOn(.windows), isTrue);
        expect(await goesOn(.linux), isFalse);
        editor.configuration.updateOptions(EditorOptions(inertialScroll: true));
        expect(await goesOn(.linux), isTrue);

        // A click holds the text, and so does a finger on the trackpad, of which
        // the engine tells in its own way.
        final mouse = TestPointer(1, .mouse);
        await tester.sendEventToBinding(mouse.down(center));
        expect(editor.view.wheel.isGoingOn, isFalse);
        await tester.sendEventToBinding(mouse.up());
        expect(await goesOn(.macOS), isTrue);
        await tester.sendEventToBinding(
          (TestPointer(3, .mouse)..hover(center)).scrollInertiaCancel(),
        );
        expect(editor.view.wheel.isGoingOn, isFalse);
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets('leaves a movement to others that it does not take', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await show(
        tester,
        options: EditorOptions(
          scrollbar: const EditorScrollbarOptions(handleMouseWheel: false),
        ),
        around: (editor) => SingleChildScrollView(
          controller: controller,
          child: SizedBox(height: 2000, child: Center(child: editor)),
        ),
      );
      controller.jumpTo(700);
      await tester.pump();
      final center = tester.getCenter(viewport);
      for (var i = 1; i <= 2; i++) {
        final before = controller.offset;
        final gesture = await tester.createGesture(kind: .trackpad);
        await gesture.panZoomStart(center);
        await gesture.panZoomUpdate(center, pan: const Offset(0, -60));
        await gesture.panZoomUpdate(center, pan: const Offset(0, -90));
        await gesture.panZoomEnd();
        expect(controller.offset, greaterThan(before));
        expect(top(), 0);
        await tester.pumpAndSettle();
      }
    });

    group('zooms', () {
      late ScrollController around;

      /// Shows the editor in a page that would scroll too.
      Future<void> showInPage(WidgetTester tester, {bool zooms = true}) async {
        addTearDown(() => editorZoom.level = 0);
        around = ScrollController();
        addTearDown(around.dispose);
        await show(
          tester,
          options: EditorOptions(
            mouseWheelZoom: zooms,
            scrollbar: const EditorScrollbarOptions(
              alwaysConsumeMouseWheel: false,
            ),
          ),
          around: (editor) => SingleChildScrollView(
            controller: around,
            child: SizedBox(height: 2000, child: Center(child: editor)),
          ),
        );
        around.jumpTo(700);
        await tester.pump();
      }

      double fontSize() => editor.configuration.options.get(.fontInfo).fontSize;

      testWidgets('with the wheel and Ctrl, and scrolls nothing then', (
        tester,
      ) async {
        await showInPage(tester);
        final pointer = TestPointer(1, .mouse)
          ..hover(tester.getCenter(viewport));
        final turnUp = pointer.scroll(const Offset(0, -100));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendEventToBinding(turnUp);
        editor.nextFrame();
        expect(fontSize(), closeTo(22, 1e-9));
        for (var i = 0; i < 2; i++) {
          await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
        }
        editor.nextFrame();
        expect(fontSize(), closeTo(18, 1e-9));
        expect((top(), around.offset), (0, 700));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        // At its start the editor leaves the turn to the page.
        await tester.sendEventToBinding(turnUp);
        editor.nextFrame();
        expect(fontSize(), closeTo(18, 1e-9));
        expect(around.offset, 600);
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('with two fingers and Ctrl, until they leave', (
        tester,
      ) async {
        await showInPage(tester);
        final center = tester.getCenter(viewport);
        final gesture = await tester.createGesture(kind: .trackpad);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await gesture.panZoomStart(center);
        await gesture.panZoomUpdate(center, pan: const Offset(0, 40));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        for (var i = 2; i <= 10; i++) {
          await gesture.panZoomUpdate(
            center,
            pan: Offset(0, 40.0 * i),
            timeStamp: Duration(milliseconds: 16 * i),
          );
        }
        await gesture.panZoomEnd(timeStamp: const Duration(milliseconds: 170));
        editor.nextFrame();
        // Ten notches are two levels.
        expect(fontSize(), closeTo(24, 1e-9));
        expect(editor.view.wheel.isGoingOn, isFalse);
        expect((top(), around.offset), (0, 700));
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('not when the key comes after the fingers', (tester) async {
        await showInPage(tester);
        final center = tester.getCenter(viewport);
        final gesture = await tester.createGesture(kind: .trackpad);
        await gesture.panZoomStart(center);
        await gesture.panZoomUpdate(center, pan: const Offset(0, -8));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        for (var i = 2; i <= 10; i++) {
          await gesture.panZoomUpdate(
            center,
            pan: Offset(0, -8.0 * i),
            // Fingers never keep their distance quite.
            scale: 1.3,
            timeStamp: Duration(milliseconds: 16 * i),
          );
        }
        expect(top(), 100);
        await gesture.panZoomEnd(timeStamp: const Duration(milliseconds: 170));
        // Nor while the text goes on by itself.
        expect(editor.view.wheel.isGoingOn, isTrue);
        editor.nextFrame();
        expect(top(), greaterThan(100));
        expect(fontSize(), 20);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        editor.view.wheel.stop();
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('with a pinch, as far as the fingers go apart', (
        tester,
      ) async {
        await showInPage(tester);
        final center = tester.getCenter(viewport);
        final gesture = await tester.createGesture(kind: .trackpad);
        for (final (scale, size) in [(1.5, 30.0), (0.5, 15.0)]) {
          await gesture.panZoomStart(center);
          await gesture.panZoomUpdate(
            center,
            // The hand moves a little too.
            pan: const Offset(0, -2),
            scale: 1 + (scale - 1) / 5,
          );
          await gesture.panZoomUpdate(
            center,
            pan: const Offset(0, -9),
            scale: scale,
          );
          await gesture.panZoomEnd();
          editor.nextFrame();
          expect(fontSize(), closeTo(size, 1e-9));
          expect((top(), around.offset), (0, 700));
        }
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('with what the fingers do more, at their first movement', (
        tester,
      ) async {
        await showInPage(tester);
        final center = tester.getCenter(viewport);
        final gesture = await tester.createGesture(kind: .trackpad);
        const scale = 1.2;
        final asFar = 100 * math.log(scale);
        for (final (pan, zooms) in [
          (0.0, true),
          (asFar - 0.1, true),
          (asFar, false),
          (asFar + 0.1, false),
        ]) {
          await gesture.panZoomStart(center);
          await gesture.panZoomUpdate(
            center,
            pan: Offset(0, pan),
            scale: scale,
          );
          editor.nextFrame();
          expect(fontSize(), closeTo(zooms ? 24 : 20, 1e-9), reason: '$pan');
          // The fingers come back to where they were.
          await gesture.panZoomUpdate(center, pan: Offset(0, pan));
          await gesture.panZoomEnd();
          editor.nextFrame();
          expect(fontSize(), closeTo(20, 1e-9), reason: '$pan');
          editor.view.wheel.stop();
        }
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('with a pinch after the fingers have only turned', (
        tester,
      ) async {
        await showInPage(tester);
        final center = tester.getCenter(viewport);
        final gesture = await tester.createGesture(kind: .trackpad);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await gesture.panZoomStart(center);
        await gesture.panZoomUpdate(center, rotation: 0.1);
        await gesture.panZoomUpdate(center, rotation: 0.1, scale: 1.5);
        await gesture.panZoomEnd();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        editor.nextFrame();
        expect(fontSize(), closeTo(30, 1e-9));
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('not with Shift or Alt beside Ctrl', (tester) async {
        await showInPage(tester);
        final pointer = TestPointer(1, .mouse)
          ..hover(tester.getCenter(viewport));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        for (final key in const [
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.altLeft,
        ]) {
          await tester.sendKeyDownEvent(key);
          await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
          await tester.sendKeyUpEvent(key);
          expect(fontSize(), 20, reason: '$key');
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('by one level for a notch, with the key of each system', (
        tester,
      ) async {
        await showInPage(tester);
        addTearDown(() => operatingSystem = .linux);
        final center = tester.getCenter(viewport);
        final pointer = TestPointer(1, .mouse)..hover(center);
        final gesture = await tester.createGesture(kind: .trackpad);
        for (final (system, pixels, fingers, key) in [
          (TargetPlatform.macOS, 40.0, 40.0, LogicalKeyboardKey.metaLeft),
          (TargetPlatform.linux, 53.0, 53.0, LogicalKeyboardKey.controlLeft),
          (
            TargetPlatform.windows,
            100.0 / tester.view.devicePixelRatio,
            120.0,
            LogicalKeyboardKey.controlLeft,
          ),
        ]) {
          debugDefaultTargetPlatformOverride = system;
          operatingSystem = system == TargetPlatform.macOS
              ? .macintosh
              : .linux;
          editorZoom.level = 0;
          await tester.sendKeyDownEvent(key);
          await tester.sendEventToBinding(pointer.scroll(Offset(0, -pixels)));
          final wheel = editorZoom.level;
          await gesture.panZoomStart(center);
          await gesture.panZoomUpdate(center, pan: Offset(0, 5 * fingers));
          await gesture.panZoomEnd();
          await tester.sendKeyUpEvent(key);
          debugDefaultTargetPlatformOverride = null;
          editor.nextFrame();
          expect((wheel, editorZoom.level), (1, 2), reason: '$system');
        }
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('with a pinch on Windows, where the engine adds to the pan', (
        tester,
      ) async {
        await showInPage(tester);
        final center = tester.getCenter(viewport);
        final gesture = await tester.createGesture(kind: .trackpad);
        debugDefaultTargetPlatformOverride = .windows;
        await gesture.panZoomStart(center);
        for (final scale in [1.01, 1.5]) {
          // The corner of the window goes away from the fingers.
          await gesture.panZoomUpdate(
            center,
            pan: center * (1 - scale),
            scale: scale,
          );
        }
        await gesture.panZoomEnd();
        debugDefaultTargetPlatformOverride = null;
        editor.nextFrame();
        expect(fontSize(), closeTo(30, 1e-9));
        expect((top(), editor.layout.currentScrollLeft), (0, 0));
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('with a pinch on Linux and Windows after hardly a movement', (
        tester,
      ) async {
        addTearDown(() => editorZoom.level = 0);
        await show(tester, options: EditorOptions(mouseWheelZoom: true));
        final center = tester.getCenter(viewport);
        final gesture = await tester.createGesture(kind: .trackpad);
        await gesture.panZoomStart(center);
        await gesture.panZoomUpdate(center, pan: const Offset(0, -0.4));
        await gesture.panZoomUpdate(
          center,
          pan: const Offset(0, -0.4),
          scale: 1.5,
        );
        await gesture.panZoomEnd();
        editor.nextFrame();
        expect(fontSize(), closeTo(30, 1e-9));
        await tester.pump(const Duration(seconds: 2));
      }, variant: const TargetPlatformVariant({.linux, .windows}));

      testWidgets('with the wheel, and ends the way of the text', (
        tester,
      ) async {
        await showInPage(tester);
        editor.view.wheel.release(const Offset(0, 1000));
        final pointer = TestPointer(1, .mouse)
          ..hover(tester.getCenter(viewport));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        expect(editor.view.wheel.isGoingOn, isFalse);
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('not when a widget in front of it takes the wheel', (
        tester,
      ) async {
        addTearDown(() => editorZoom.level = 0);
        await show(
          tester,
          options: EditorOptions(mouseWheelZoom: true),
          around: (editor) => Stack(
            children: [
              editor,
              Positioned.fill(
                child: Listener(
                  behavior: .translucent,
                  onPointerSignal: (event) => GestureBinding
                      .instance
                      .pointerSignalResolver
                      .register(event, (_) {}),
                ),
              ),
            ],
          ),
        );
        final pointer = TestPointer(1, .mouse)
          ..hover(tester.getCenter(viewport));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        editor.nextFrame();
        expect(editorZoom.level, 0);
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('as far as the fingers move, however large the editor is', (
        tester,
      ) async {
        addTearDown(() => editorZoom.level = 0);
        await show(
          tester,
          options: EditorOptions(mouseWheelZoom: true),
          around: (editor) => Transform.scale(scale: 2, child: editor),
        );
        final center = tester.getCenter(viewport);
        final gesture = await tester.createGesture(kind: .trackpad);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await gesture.panZoomStart(center);
        await gesture.panZoomUpdate(center, pan: const Offset(0, 200));
        await gesture.panZoomEnd();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        editor.nextFrame();
        expect(editorZoom.level, 1);
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('not after the editor is hidden, gone or another one', (
        tester,
      ) async {
        await showInPage(tester);
        final first = editor;
        final center = tester.getCenter(viewport);
        final gesture = await tester.createGesture(kind: .trackpad);
        Future<void> pinch(double scale) =>
            gesture.panZoomUpdate(center, scale: scale);
        await gesture.panZoomStart(center);
        await pinch(1.1);
        first.view.isShown = false;
        await pinch(1.5);
        first.nextFrame();
        expect(editorZoom.level, 0);
        first.view.isShown = true;
        await gesture.panZoomEnd();

        await gesture.panZoomStart(center);
        await pinch(1.1);
        final second = editor = TestEditor(
          'abc',
          options: EditorOptions(mouseWheelZoom: true),
        );
        addTearDown(second.dispose);
        // It has zoomed before.
        second.view.zoom
          ..begin((alt: false, ctrl: true, meta: false, shift: false))
          ..pinchTo(1.2);
        second.nextFrame();
        expect(editorZoom.level, closeTo(2, 1e-9));
        await tester.pumpWidget(
          Directionality(
            textDirection: .ltr,
            child: Center(
              child: SingleChildScrollView(
                controller: around,
                child: SizedBox(
                  height: 2000,
                  child: Center(
                    child: SizedBox(
                      width: 400,
                      height: 240,
                      child: EditorViewport(
                        view: second.view,
                        configuration: second.configuration,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        // The first one is not shown any more, so that it does not zoom either.
        first.nextFrame();
        await pinch(1.5);
        await gesture.panZoomUpdate(center, pan: const Offset(0, -80));
        await gesture.panZoomEnd(timeStamp: const Duration(milliseconds: 9));
        second.nextFrame();
        expect(editorZoom.level, closeTo(2, 1e-9));
        expect(second.view.wheel.isGoingOn, isFalse);
        // The next gesture is one for it.
        await gesture.panZoomStart(center);
        await pinch(1.5);
        await gesture.panZoomEnd();
        second.nextFrame();
        expect(editorZoom.level, closeTo(8, 1e-9));
        await tester.pump(const Duration(seconds: 2));
      });

      test('nothing after the view has ended', () {
        addTearDown(() => editorZoom.level = 0);
        final ended = TestEditor(
          'abc',
          options: EditorOptions(mouseWheelZoom: true),
        );
        ended.view
          ..zoom.begin((alt: false, ctrl: true, meta: false, shift: false))
          ..zoom.pinchTo(1.5)
          ..dispose();
        ended.nextFrame();
        expect(editorZoom.level, 0);
        ended.dispose(hasView: false);
      });

      testWidgets('not for a user who has not switched it on', (tester) async {
        await showInPage(tester, zooms: false);
        final center = tester.getCenter(viewport);
        final gesture = await tester.createGesture(kind: .trackpad);
        await gesture.panZoomStart(center);
        await gesture.panZoomUpdate(center, scale: 1.4);
        editor.nextFrame();
        expect(fontSize(), 20);
        // The same fingers can still scroll.
        await gesture.panZoomUpdate(
          center,
          pan: const Offset(0, -40),
          scale: 1.4,
        );
        expect(top(), 50);
        await gesture.panZoomEnd();
        editor.view.wheel.stop();
        final pointer = TestPointer(1, .mouse)..hover(center);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        editor.nextFrame();
        expect((fontSize(), top()), (20, 100));
        await tester.pump(const Duration(seconds: 2));
      });
    });

    testWidgets('shows another editor in the same place', (tester) async {
      await show(tester);
      final first = editor;
      final second = editor = TestEditor('abc');
      addTearDown(second.dispose);
      Future<void> showSecond() => tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Center(
            child: SizedBox(
              width: 300,
              height: 200,
              child: EditorViewport(
                view: second.view,
                configuration: second.configuration,
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Center(
            child: SizedBox(
              width: 300,
              height: 200,
              child: EditorViewport(
                view: first.view,
                configuration: first.configuration,
              ),
            ),
          ),
        ),
      );
      expect(first.configuration.environment.width, 300);
      await showSecond();
      expect(first.view.onNeedsRender, isNull);
      expect(second.view.onNeedsRender, isNotNull);
      final EditorEnvironment(:width, :height) =
          second.configuration.environment;
      expect((width, height), (300, 200));
      expect(second.view.getLineWidth(1), 36);
      await expectLater(
        viewport,
        paints..rect(rect: const .fromLTWH(0, 0, 300, 200)),
      );

      // It is painted again as soon as it changes, and only then.
      final counts = countPaints();
      await showSecond();
      expect(counts, [0, 0]);
      second.model.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'y'),
      ]);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(counts.first, 1);

      tester.view.devicePixelRatio = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pump();
      expect(second.configuration.environment.pixelRatio, 1.5);
      await tester.pump(const Duration(seconds: 2));
    });

    group('beside a page that scrolls too', () {
      late ScrollController around;

      Future<TestGesture> begin(
        WidgetTester tester, {
        required bool takesAll,
      }) async {
        around = ScrollController();
        addTearDown(around.dispose);
        await show(
          tester,
          options: EditorOptions(
            scrollbar: EditorScrollbarOptions(
              alwaysConsumeMouseWheel: takesAll,
            ),
          ),
          around: (editor) => SingleChildScrollView(
            controller: around,
            child: SizedBox(height: 2000, child: Center(child: editor)),
          ),
        );
        around.jumpTo(700);
        await tester.pump();
        final gesture = await tester.createGesture(kind: .trackpad);
        await gesture.panZoomStart(tester.getCenter(viewport));
        return gesture;
      }

      /// Moves the fingers by each of [steps], from where they are.
      Future<void> move(
        WidgetTester tester,
        TestGesture gesture,
        List<double> steps,
      ) async {
        final center = tester.getCenter(viewport);
        var pan = 0.0;
        for (final step in steps) {
          pan += step;
          await gesture.panZoomUpdate(center, pan: Offset(0, pan));
        }
        await gesture.panZoomEnd(timeStamp: const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 2));
      }

      for (final takesAll in [true, false]) {
        testWidgets('scrolls after first movements that are too small'
            '${takesAll ? '' : ', if it does not take all'}', (tester) async {
          final gesture = await begin(tester, takesAll: takesAll);
          await move(tester, gesture, const [-0.4, -0.4, -130, -130]);
          expect(top(), greaterThan(100));
          expect(around.offset, 700);
        }, variant: TargetPlatformVariant.desktop());
      }

      testWidgets('keeps the page still while the fingers are slow', (
        tester,
      ) async {
        final gesture = await begin(tester, takesAll: true);
        await move(tester, gesture, [
          ...List.filled(100, -0.4),
          ...List.filled(20, -10.6),
        ]);
        expect(top(), greaterThan(80));
        expect(around.offset, 700);
      }, variant: TargetPlatformVariant.desktop());

      testWidgets(
        'leaves what is too slow for it to the page on Linux, and what '
        'comes after that',
        (tester) async {
          final gesture = await begin(tester, takesAll: false);
          await move(tester, gesture, [
            ...List.filled(100, -0.4),
            ...List.filled(20, -10.6),
          ]);
          expect(top(), 0);
          expect(around.offset, greaterThan(900));
        },
        variant: TargetPlatformVariant.only(.linux),
      );

      for (final takesAll in [true, false]) {
        testWidgets(
          'scrolls on Linux after hardly a movement in the other direction'
          '${takesAll ? '' : ', if it does not take all'}',
          (tester) async {
            final gesture = await begin(tester, takesAll: takesAll);
            await move(tester, gesture, [0.4, -0.6, ...List.filled(20, -10.6)]);
            expect(top(), greaterThan(100));
            expect(around.offset, 700);
          },
          variant: TargetPlatformVariant.only(.linux),
        );
      }

      for (final takesAll in [true, false]) {
        testWidgets(
          takesAll
              ? 'keeps the page still whatever the fingers do'
              : 'never scrolls together with the page',
          (tester) async {
            var gesture = await begin(tester, takesAll: takesAll);
            await gesture.panZoomEnd();
            final random = math.Random(1);
            var moved = 0;
            for (var i = 0; i < 80; i++) {
              final start = const [0, 30, 1000, 1 << 30][random.nextInt(4)];
              editor.layout.scrollable.setScrollPositionNow(
                scrollTop: start.toDouble(),
              );
              around.jumpTo(700);
              await tester.pump();
              final from = top();
              // Often slow at first, as only that takes long to decide.
              final direction = random.nextBool() ? 1 : -1;
              final steps = [
                for (var j = random.nextInt(3) * random.nextInt(60); j > 0; j--)
                  direction * (random.nextDouble() - 0.05) * 0.44,
                for (var j = random.nextInt(12); j >= 0; j--)
                  (random.nextDouble() - 0.3) *
                      const [1, 12][random.nextInt(2)],
              ];
              gesture = await tester.createGesture(kind: .trackpad);
              await gesture.panZoomStart(tester.getCenter(viewport));
              await move(tester, gesture, steps);
              final hasMoved = top() != from;
              if (takesAll || hasMoved) {
                expect(around.offset, 700, reason: '$i: $start $steps');
              }
              moved += hasMoved ? 1 : 0;
            }
            expect(moved, inInclusiveRange(15, 79));
          },
          variant: TargetPlatformVariant.desktop(),
        );
      }

      testWidgets('leaves the gesture to the page that begins where the text '
          'ends', (tester) async {
        final gesture = await begin(tester, takesAll: false);
        await move(tester, gesture, [10, ...List.filled(20, -10.6)]);
        expect(top(), 0);
        expect(around.offset, greaterThan(800));
      }, variant: TargetPlatformVariant.desktop());
    });

    testWidgets('counts two fingers on Windows as Chromium does', (
      tester,
    ) async {
      await show(
        tester,
        around: (editor) => Align(
          alignment: .topLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 1 / 3),
            child: editor,
          ),
        ),
      );
      final center = tester.getCenter(viewport);
      final gesture = await tester.createGesture(kind: .trackpad);
      debugDefaultTargetPlatformOverride = .windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      Future<(int, int)> move(
        Offset pixels,
        int count, {
        List<Offset> then = const [],
      }) async {
        final (left, before) = (editor.layout.currentScrollLeft, top());
        await gesture.panZoomStart(center);
        for (var i = 1; i <= count; i++) {
          await gesture.panZoomUpdate(center, pan: pixels * i.toDouble());
        }
        for (final pan in then) {
          await gesture.panZoomUpdate(center, pan: pan);
        }
        // They rest, so that the text does not go on.
        await gesture.panZoomEnd(timeStamp: const Duration(seconds: 1));
        editor.view.wheel.stop();
        return (editor.layout.currentScrollLeft - left, top() - before);
      }

      // 120 pixels are a notch.
      expect(await move(const Offset(0, -120), 3), (0, 150));
      expect(await move(const Offset(0, 120), 1), (0, -50));
      expect(await move(const Offset(-120, 0), 3), (150, 0));
      // 20 whole pixels, each of which is rounded up to one of the text.
      expect(await move(const Offset(0, -2 / 3), 30), (0, 20));
      expect(await move(const Offset(0, 2 / 3), 30), (0, -20));
      expect(await move(const Offset(-2 / 3, 0), 30), (20, 0));
      expect(await move(const Offset(0, -0.4), 2), (0, 0));
      expect(await move(const Offset(0, -0.96), 1), (0, 0));
      // What was left of the last gesture is gone.
      expect(await move(const Offset(0, -0.4), 2), (0, 0));
      expect(await move(const Offset(0, -0.4), 3), (0, 1));
      // 3 pixels, which are 2 of the text, and 1 more. Where the editor stands they
      // arrive as a little less than 4.
      expect(await move(const Offset(0, -3), 1, then: const [Offset(0, -4)]), (
        0,
        3,
      ));
      // Back below the first whole pixel, and the text is where it was.
      expect(
        await move(const Offset(0, -1.5), 1, then: const [Offset(0, -0.9)]),
        (0, 0),
      );
      debugDefaultTargetPlatformOverride = null;
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('scrolls with each part of a pixel except on Windows', (
      tester,
    ) async {
      await show(tester);
      final center = tester.getCenter(viewport);
      final gesture = await tester.createGesture(kind: .trackpad);
      await gesture.panZoomStart(center);
      for (var i = 1; i <= 5; i++) {
        await gesture.panZoomUpdate(center, pan: Offset(0, -0.6 * i));
      }
      expect(top(), 5);
      // A whole notch.
      await gesture.panZoomUpdate(
        center,
        pan: Offset(0, defaultTargetPlatform == .linux ? -56 : -43),
      );
      expect(top(), 55);
      await gesture.panZoomEnd(timeStamp: const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 2));
    }, variant: TargetPlatformVariant.all(excluding: const {.windows}));

    testWidgets('keeps the text under two fingers when it is shown larger', (
      tester,
    ) async {
      await show(
        tester,
        around: (editor) => Transform.scale(scale: 2, child: editor),
      );
      final center = tester.getCenter(viewport);
      final gesture = await tester.createGesture(kind: .trackpad);
      for (final (system, pixels) in const [
        (TargetPlatform.macOS, 80.0),
        (TargetPlatform.windows, 240.0),
      ]) {
        final before = top();
        debugDefaultTargetPlatformOverride = system;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        await gesture.panZoomStart(center);
        await gesture.panZoomUpdate(center, pan: Offset(0, -pixels));
        await gesture.panZoomEnd(timeStamp: const Duration(seconds: 1));
        debugDefaultTargetPlatformOverride = null;
        expect(top() - before, 50, reason: '$system');
      }
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('scrolls no other editor with a gesture that has begun', (
      tester,
    ) async {
      final next = TestEditor(List.filled(1000, 'x').join('\n'));
      addTearDown(next.dispose);
      await show(tester);
      final center = tester.getCenter(viewport);
      final gesture = await tester.createGesture(kind: .trackpad);
      Future<void> moveTo(int step) => gesture.panZoomUpdate(
        center,
        pan: Offset(0, -8.0 * step),
        timeStamp: Duration(milliseconds: 16 * step),
      );
      await gesture.panZoomStart(center);
      for (var i = 1; i <= 5; i++) {
        await moveTo(i);
      }
      expect(top(), 50);
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Center(
            child: SizedBox(
              width: 400,
              height: 240,
              child: EditorViewport(
                view: next.view,
                configuration: next.configuration,
              ),
            ),
          ),
        ),
      );
      for (var i = 6; i <= 10; i++) {
        await moveTo(i);
      }
      await gesture.panZoomEnd(timeStamp: const Duration(milliseconds: 170));
      expect(next.layout.currentScrollTop, 0);
      expect(next.view.wheel.isGoingOn, isFalse);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('paints an editor that comes back, although it is the same', (
      tester,
    ) async {
      await show(tester);
      final first = editor;
      final second = TestEditor('abc');
      addTearDown(second.dispose);
      Future<List<int>> showAndRead(TestEditor editor) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: .ltr,
            child: Center(
              child: SizedBox(
                width: 400,
                height: 240,
                child: RepaintBoundary(
                  child: EditorViewport(
                    view: editor.view,
                    configuration: editor.configuration,
                  ),
                ),
              ),
            ),
          ),
        );
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.ancestor(of: viewport, matching: find.byType(RepaintBoundary)),
        );
        final image = boundary.toImageSync();
        final bytes = await tester.runAsync(image.toByteData);
        image.dispose();
        return bytes!.buffer.asUint8List();
      }

      final firstPicture = await showAndRead(first);
      final secondPicture = await showAndRead(second);
      expect(listEquals(firstPicture, secondPicture), isFalse);
      // Nothing has changed in it since then.
      expect(listEquals(await showAndRead(first), firstPicture), isTrue);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('hands the mouse to the scrollbars', (tester) async {
      await show(tester);
      final Rect(:topRight, :center) = tester.getRect(viewport);
      final mouse = await tester.createGesture(kind: .mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      final scrollbar = editor.view.scrollbar;
      const place = Offset(390, 120);
      // They are seen for a moment when a text is opened.
      expect(scrollbar.contains(place), isTrue);
      await tester.pump(const Duration(milliseconds: 500));
      expect(scrollbar.contains(place), isFalse);
      await mouse.moveTo(center);
      expect(scrollbar.contains(place), isTrue);

      await mouse.moveTo(topRight + const Offset(-10, 120));
      await mouse.down(topRight + const Offset(-10, 120));
      final clicked = top();
      expect(clicked, greaterThan(10000));
      await mouse.moveBy(const Offset(200, 20));
      expect(top(), greaterThan(clicked));
      expect(scrollbar.contains(place), isTrue);
      await mouse.up();
      await mouse.moveTo(Offset.zero);
      expect(scrollbar.contains(place), isFalse);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('gives the slider only to the first button', (tester) async {
      await show(tester);
      final Rect(:topRight, :center) = tester.getRect(viewport);
      final place = topRight + const Offset(-10, 120);
      final mouse = TestPointer(1, .mouse);
      await tester.sendEventToBinding(mouse.hover(center));
      await tester.sendEventToBinding(
        mouse.down(place, buttons: kSecondaryButton),
      );
      expect(top(), 0);
      await tester.sendEventToBinding(mouse.up());

      for (final end in <PointerEvent Function(TestPointer pointer)>[
        // Another button too, as in upstream
        (pointer) =>
            pointer.move(place, buttons: kPrimaryButton | kSecondaryButton),
        (pointer) => pointer.cancel(),
        (pointer) => pointer.up(),
      ]) {
        final pointer = TestPointer(2, .mouse);
        final event = pointer.down(place);
        await tester.sendEventToBinding(event);
        final clicked = top();
        expect(clicked, greaterThan(10000));
        await tester.sendEventToBinding(end(pointer));
        // It holds the slider no more, wherever the mouse goes.
        editor.view.scrollbar.onPointerMove(
          const Offset(390, 160),
          pointer: event.pointer,
        );
        expect(top(), clicked);
        if (pointer.isDown) {
          await tester.sendEventToBinding(pointer.up());
        }
      }
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('has the slider under the mouse, not under a finger', (
      tester,
    ) async {
      await show(tester);
      final Rect(:topLeft, :center) = tester.getRect(viewport);
      const place = Offset(390, 120);
      Future<Color> colorAfterDrag(PointerDeviceKind kind) async {
        final pointer = TestPointer(kind == .mouse ? 1 : 2, kind);
        await tester.sendEventToBinding(pointer.down(topLeft + place));
        // To the side, so that the text stays where it is
        await tester.sendEventToBinding(
          pointer.move(topLeft + place - const Offset(1, 0)),
        );
        await tester.sendEventToBinding(pointer.up());
        final picture = await tester.runAsync(() => editor.draw());
        return picture!.colorAt(390, 120);
      }

      await tester.sendEventToBinding(TestPointer(1, .mouse).hover(center));
      editor
        ..nextFrame(200)
        ..nextFrame();
      final touched = await colorAfterDrag(.touch);
      expect(await colorAfterDrag(.mouse), isNot(touched));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('lets go of the mouse when it is gone', (tester) async {
      await show(tester);
      final place = tester.getRect(viewport).topRight + const Offset(-10, 120);
      final mouse = await tester.createGesture(kind: .mouse);
      await mouse.addPointer(location: place);
      await mouse.down(place);
      final clicked = top();
      await tester.pumpWidget(const SizedBox());
      expect(editor.view.isShown, isFalse);
      await mouse.moveBy(const Offset(0, 40));
      await mouse.up();
      expect(top(), clicked);
      await mouse.removePointer();
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('keeps a view that comes from another place', (tester) async {
      await show(tester);
      final a = editor;
      final b = TestEditor('b', isShown: false);
      addTearDown(b.dispose);
      Future<void> place(TestEditor? left, TestEditor? right) =>
          tester.pumpWidget(
            Row(
              textDirection: .ltr,
              children: [
                for (final (i, it) in [left, right].indexed)
                  Expanded(
                    key: ValueKey(i),
                    child: it == null
                        ? const SizedBox()
                        : EditorViewport(
                            view: it.view,
                            configuration: it.configuration,
                          ),
                  ),
              ],
            ),
          );
      (bool, bool) areShown() => (a.view.isShown, b.view.isShown);

      await place(null, a);
      expect(areShown(), (true, false));
      a.view.scrollbar.onMouseOver(const Offset(100, 100));
      a.view.wheel.release(const Offset(0, 1000));
      await place(a, null);
      expect(areShown(), (true, false));
      expect(a.view.wheel.isGoingOn, isFalse);
      await place(a, b);
      expect(areShown(), (true, true));
      await place(b, a);
      expect(areShown(), (true, true));
      await place(null, a);
      expect(areShown(), (true, false));
      // It still hears of what changes.
      a.layout.setScrollPosition(.immediate, scrollTop: 100);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('knows where a text was painted', (tester) async {
      await show(tester, options: EditorOptions(wordWrap: .off));
      editor.layout.setScrollPosition(
        .immediate,
        scrollTop: 100,
        scrollLeft: 30,
      );
      await tester.pump();
      final left = editor.configuration.options.get(.layoutInfo).contentLeft;
      const range = Range(7, 5, 7, 8);
      final (:size, :transform, :rect) = editor.view.placeOf(range)!;
      expect(size, const Size(400, 240));
      expect(
        MatrixUtils.transformPoint(transform, .zero),
        tester.getTopLeft(viewport),
      );
      expect(rect, Rect.fromLTWH(left + 4 * 12 - 30, 6 * 24 - 100, 36, 24));
      expect(editor.view.placeOf(const Range(900, 1, 900, 2)), isNull);

      // Its place is not known yet, or no more.
      final box = editor.view.box;
      editor.view.box = RenderLimitedBox();
      expect(editor.view.placeOf(range), isNull);
      editor.view.box = box;
      await tester.pumpWidget(const SizedBox());
      expect(editor.view.placeOf(range), isNull);
    });

    testWidgets('can go after its view', (tester) async {
      await show(tester);
      final other = TestEditor('other');
      Widget viewportOf(TestEditor it) =>
          EditorViewport(view: it.view, configuration: it.configuration);
      await tester.pumpWidget(viewportOf(other));
      final next = TestEditor('next');
      addTearDown(next.dispose);
      other.dispose();
      await tester.pumpWidget(viewportOf(next));
      expect(next.view.isShown, isTrue);
      final last = TestEditor('last');
      await tester.pumpWidget(viewportOf(last));
      last.dispose();
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets('is not shown in a hidden tab or below another page', (
      tester,
    ) async {
      await show(tester);
      final viewport = EditorViewport(
        view: editor.view,
        configuration: editor.configuration,
      );
      Future<void> check(Widget Function({required bool isSeen}) build) async {
        await tester.pumpWidget(build(isSeen: true));
        expect(editor.view.isShown, isTrue);
        editor.view.wheel.release(const Offset(0, 1000));
        await tester.pumpWidget(build(isSeen: false));
        expect(editor.view.isShown, isFalse);
        expect(editor.view.wheel.isGoingOn, isFalse);
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
        await tester.pumpWidget(build(isSeen: true));
        expect(editor.view.isShown, isTrue);
        await tester.pump(const Duration(seconds: 2));
      }

      await check(
        ({required isSeen}) => Directionality(
          textDirection: .ltr,
          child: IndexedStack(
            index: isSeen ? 0 : 1,
            children: [viewport, const SizedBox()],
          ),
        ),
      );
      // As a page does it for those below it
      await check(
        ({required isSeen}) => TickerMode(enabled: isSeen, child: viewport),
      );
    });

    testWidgets('leaves what is not done to the next picture', (tester) async {
      await show(tester);
      var paints = 0;
      editor.view.scrollLayer.addListener(() {
        if (++paints < 5) {
          editor.layout.setScrollPosition(.immediate, scrollTop: paints * 24);
        }
      });
      editor.layout.setScrollPosition(.immediate, scrollTop: 10);
      await tester.pump();
      expect((paints, editor.view.needsRender), (3, true));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect((paints, editor.view.needsRender), (5, false));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('is laid out after another one that changes it', (
      tester,
    ) async {
      final editors = [for (var i = 0; i < 2; i++) TestEditor('one\n' * 100)];
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        for (final editor in editors) {
          editor.dispose();
        }
      });
      Future<void> showBoth(double width) => tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Column(
            children: [
              for (final editor in editors)
                SizedBox(
                  width: width,
                  height: 240,
                  child: EditorViewport(
                    view: editor.view,
                    configuration: editor.configuration,
                  ),
                ),
            ],
          ),
        ),
      );
      await showBoth(400);
      expect(tester.binding.hasScheduledFrame, isFalse);
      for (final (i, width) in [300.0, 350.0].indexed) {
        // The new size of one scrolls the other, while Flutter lays out.
        final (changing, changed) = (editors[i], editors[1 - i]);
        final listener = changing.configuration.onDidChange.listen(
          (_) => changed.layout.setScrollPosition(.immediate, scrollTop: 480),
        );
        await showBoth(width);
        listener.dispose();
        // The second one had its turn after that, and the first one before.
        expect(tester.binding.hasScheduledFrame, i == 1);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(changed.view.needsRender, isFalse);
        expect(changed.view.lines.getLineText(22), isNotNull);
        expect(tester.binding.hasScheduledFrame, isFalse);
      }
    });

    testWidgets('goes on after an error, with the next change', (tester) async {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      var fails = true;
      await show(
        tester,
        styleOfDecoration: (_) => fails
            ? throw StateError('A class without a style')
            : const PartStyle(isBold: true),
      );
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(2, 1, 2, 3),
          options: ModelDecorationOptions(
            description: 'test',
            inlineClassName: 'broken',
          ),
        ),
        ModelDeltaDecoration(
          range: const Range(3, 1, 3, 3),
          options: ModelDecorationOptions(
            description: 'test',
            inlineClassName: 'broken too',
          ),
        ),
      ]);
      final counts = countPaints();
      await tester.pump();
      expect(errors, [isStateError]);
      expect(tester.takeException(), isNull);
      // What is ready is painted, and it does not fail again and again.
      expect(counts.first, 1);
      expect(tester.binding.hasScheduledFrame, isFalse);

      void change(String text) => editor.model.applyEdits([
        SingleEditOperation(range: const Range(5, 1, 5, 1), text: text),
      ]);
      change('y');
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(errors, hasLength(2));
      expect(tester.binding.hasScheduledFrame, isFalse);
      // The lines below are as new as ever, and the scrollbars follow.
      expect(editor.view.getLineWidth(2), 0);
      expect(editor.view.getLineWidth(5), closeTo(1212, 0.1));
      final scrolls = counts.last;
      errors.clear();
      editor.layout.setScrollPosition(.immediate, scrollTop: 10);
      await tester.pump();
      expect(counts.last, scrolls + 1);
      expect(errors, hasLength(1));

      fails = false;
      change('y');
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(errors, hasLength(1));
      // Also the line that failed, which has not changed since.
      expect(editor.view.getLineWidth(2), closeTo(1200, 0.1));
      expect(editor.view.getLineWidth(5), closeTo(1224, 0.1));
      await tester.pumpWidget(const SizedBox());
      expect(editor.view.isShown, isFalse);
      expect(editor.view.onNeedsRender, isNull);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('hears of nothing after it is gone', (tester) async {
      await show(tester);
      await tester.pumpWidget(const SizedBox());
      expect(editor.view.onNeedsRender, isNull);
      editor.layout.setScrollPosition(.immediate, scrollTop: 100);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('for a screen reader', () {
    Widget label(_, _) => const Text('widget', style: TextStyle());

    /// What there is of the editor: each node with its depth, its name and its key.
    /// All widgets are there, and those that have a builder are shown.
    Future<List<(int, String, double?)>> nodesOf(
      WidgetTester tester, {
      ZoneWidgetBuilder? zoneBuilder,
      ZoneWidgetBuilder? zoneMarginBuilder,
      ContentWidgetBuilder? contentWidgetBuilder,
      OverlayWidgetBuilder? overlayWidgetBuilder,
      GlyphMarginWidgetBuilder? glyphMarginWidgetBuilder,
    }) async {
      final shown = ShownEditor(
        tester,
        text: 'one\ntwo\nthree',
        options: EditorOptions(glyphMargin: true),
        zoneBuilder: zoneBuilder,
        zoneMarginBuilder: zoneMarginBuilder,
        contentWidgetBuilder: contentWidgetBuilder,
        overlayWidgetBuilder: overlayWidgetBuilder,
        glyphMarginWidgetBuilder: glyphMarginWidgetBuilder,
      );
      shown.editor.view.zones.changeZones(
        (change) =>
            change.add(ViewZone(afterLineNumber: 0, height: const .lines(1))),
      );
      shown
        ..add(
          ContentWidget(
            position: const ContentWidgetPosition(
              Position(1, 1),
              preference: .exact,
            ),
          ),
        )
        ..addOverlay(OverlayWidget(place: const .at(left: 0, top: 0)))
        ..addToMargin(GlyphMarginWidget(lineNumber: 1));
      await shown.show(
        around: (editor) =>
            Semantics(container: true, label: 'around', child: editor),
      );
      await tester.pump();
      final nodes = <(int, String, double?)>[];
      void visit(SemanticsNode node, int depth) {
        nodes.add((
          depth,
          node.label,
          switch (node.sortKey) {
            OrdinalSortKey(:final order) => order,
            _ => null,
          },
        ));
        for (final child in node.debugListChildrenInOrder(.traversalOrder)) {
          visit(child, depth + 1);
        }
      }

      visit(tester.getSemantics(find.bySemanticsLabel('around')), 0);
      return nodes;
    }

    testWidgets('there is only the field without a builder', (tester) async {
      expect(await nodesOf(tester), [
        (0, 'around', null),
        (1, 'Editor content', 0.0),
      ]);
    });

    for (final (name, show)
        in <(String, Future<List<Object>> Function(WidgetTester))>[
          ('a zone', (tester) => nodesOf(tester, zoneBuilder: label)),
          (
            'the margin of a zone',
            (tester) => nodesOf(tester, zoneMarginBuilder: label),
          ),
          (
            'a content widget',
            (tester) => nodesOf(tester, contentWidgetBuilder: label),
          ),
          (
            'an overlay widget',
            (tester) => nodesOf(tester, overlayWidgetBuilder: label),
          ),
          (
            'a widget in the glyph margin',
            (tester) => nodesOf(tester, glyphMarginWidgetBuilder: label),
          ),
        ]) {
      testWidgets('$name comes behind the field, in a group', (tester) async {
        expect(await show(tester), [
          (0, 'around', null),
          (1, '', null),
          (2, 'Editor content', 0.0),
          (2, '', 1.0),
          (3, 'widget', null),
        ]);
      });
    }
  });
}
