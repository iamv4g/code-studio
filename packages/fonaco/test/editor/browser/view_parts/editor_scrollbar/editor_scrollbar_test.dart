@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/editor_scrollbar/editor_scrollbar.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

/// 100 lines of 24 pixels and 9 more to scroll beyond them: 2616 pixels for a
/// view of 240, whose slider is 22 high and has 218 to move.
String _lines([int length = 1]) => List.filled(100, 'x' * length).join('\n');

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  tearDown(() => editor.dispose());

  TestEditor create({
    String? text,
    EditorScrollbarOptions scrollbar = const EditorScrollbarOptions(),
  }) {
    editor = TestEditor(
      text ?? _lines(),
      options: EditorOptions(scrollbar: scrollbar, folding: false),
    );
    editor.view.render();
    return editor;
  }

  EditorScrollbar scrollbar() => editor.view.scrollbar;

  Future<Color> colorAt(double x, double y) async =>
      (await editor.draw()).colorAt(x.toInt(), y.toInt());

  /// A color over the background of the editor.
  Color over(ColorContribution color, [double opacity = 1]) {
    Color toUi(ColorContribution color) {
      final Rgba(:r, :g, :b, :a) = editor.context.theme.getColor(color)!.rgba;
      return Color.fromRGBO(r, g, b, a);
    }

    final front = toUi(color);
    return Color.alphaBlend(
      front.withValues(alpha: front.a * opacity),
      toUi(kEditorBackground),
    );
  }

  Matcher isColor(Color expected) => isA<Color>()
      .having((it) => it.r, 'r', closeTo(expected.r, 0.006))
      .having((it) => it.g, 'g', closeTo(expected.g, 0.006))
      .having((it) => it.b, 'b', closeTo(expected.b, 0.006));

  final background = kEditorBackground;

  group('EditorScrollbar', () {
    test('comes with the mouse and goes when that has left', () async {
      create();
      expect(await colorAt(390, 10), isColor(over(background)));
      expect(editor.isWaitingForFrame, isFalse);

      scrollbar().onMouseOver(const Offset(100, 100));
      expect(editor.isWaitingForFrame, isTrue);
      editor.nextFrame(50);
      expect(editor.isWaitingForFrame, isTrue);
      expect(
        await colorAt(390, 10),
        isColor(over(kScrollbarSliderBackground, 0.5)),
      );
      editor
        ..nextFrame(50)
        ..nextFrame();
      expect(await colorAt(390, 10), isColor(over(kScrollbarSliderBackground)));
      // Below the slider, and beside the scrollbar.
      expect(await colorAt(390, 24), isColor(over(background)));
      expect(await colorAt(385, 10), isColor(over(background)));
      // At rest nothing is drawn any more.
      expect(editor.isWaitingForFrame, isFalse);

      scrollbar().onMouseLeave();
      editor.nextFrame(400);
      expect(
        await colorAt(390, 10),
        isColor(over(kScrollbarSliderBackground, 0.5)),
      );
      editor
        ..nextFrame(400)
        ..nextFrame();
      expect(await colorAt(390, 10), isColor(over(background)));
      expect(editor.isWaitingForFrame, isFalse);
    });

    testWidgets('comes with a scroll and goes soon after it', (tester) async {
      create();
      editor.layout.setScrollPosition(.immediate, scrollTop: 100);
      expect(scrollbar().contains(const Offset(390, 200)), isTrue);
      await tester.pump(const Duration(milliseconds: 499));
      expect(scrollbar().contains(const Offset(390, 200)), isTrue);
      editor.layout.setScrollPosition(.immediate, scrollTop: 200);
      await tester.pump(const Duration(milliseconds: 499));
      expect(scrollbar().contains(const Offset(390, 200)), isTrue);
      await tester.pump(const Duration(milliseconds: 1));
      expect(scrollbar().contains(const Offset(390, 200)), isFalse);
    });

    testWidgets('stays as long as the mouse is there', (tester) async {
      create();
      scrollbar().onMouseOver(const Offset(100, 100));
      editor.layout.setScrollPosition(.immediate, scrollTop: 100);
      await tester.pump(const Duration(seconds: 1));
      expect(scrollbar().contains(const Offset(390, 200)), isTrue);
    });

    test('takes only clicks on what is seen', () {
      create();
      expect(scrollbar().onPointerDown(const Offset(390, 100)), isFalse);
      scrollbar().onMouseOver(const Offset(390, 100));
      expect(scrollbar().onPointerDown(const Offset(385, 100)), isFalse);
      expect(editor.layout.currentScrollTop, 0);
    });

    test('scrolls to the place of a click, and follows the mouse', () async {
      create();
      scrollbar().onMouseOver(const Offset(390, 131));
      expect(scrollbar().onPointerDown(const Offset(390, 131)), isTrue);
      // The middle of the slider is at 131: (131 - 11) * 2376 / 218
      expect(editor.layout.currentScrollTop, 1308);
      editor
        ..nextFrame(100)
        ..nextFrame();
      expect(
        await colorAt(390, 131),
        isColor(over(kScrollbarSliderActiveBackground)),
      );

      scrollbar().onPointerMove(const Offset(100, 142));
      expect(editor.layout.currentScrollTop, 1428);
      // It counts from where the mouse came down, also after the end.
      scrollbar().onPointerMove(const Offset(100, 999));
      expect(editor.layout.currentScrollTop, 2376);
      scrollbar().onPointerMove(const Offset(100, 131));
      expect(editor.layout.currentScrollTop, 1308);

      // It is where it was let go, also before it moves again.
      scrollbar().onPointerUp();
      scrollbar().onPointerMove(const Offset(100, 142));
      expect(editor.layout.currentScrollTop, 1308);
      expect(
        await colorAt(390, 131),
        isColor(over(kScrollbarSliderBackground)),
      );
      scrollbar().onMouseOver(const Offset(390, 131));
      expect(
        await colorAt(390, 131),
        isColor(over(kScrollbarSliderHoverBackground)),
      );
      scrollbar().onMouseOver(const Offset(390, 10));
      expect(
        await colorAt(390, 131),
        isColor(over(kScrollbarSliderBackground)),
      );
    });

    test('is not under the mouse after a finger has moved it', () async {
      create();
      editor.layout.setScrollPosition(.immediate, scrollTop: 1308);
      editor
        ..nextFrame(100)
        ..nextFrame();
      expect(scrollbar().onPointerDown(const Offset(390, 131)), isTrue);
      scrollbar().onPointerMove(const Offset(390, 132), isMouse: false);
      scrollbar().onPointerUp();
      expect(
        await colorAt(390, 131),
        isColor(over(kScrollbarSliderBackground)),
      );
      // Nor when the mouse rests beside it
      scrollbar().onMouseOver(const Offset(100, 100));
      scrollbar().onPointerDown(const Offset(390, 131));
      scrollbar().onPointerMove(const Offset(390, 132), isMouse: false);
      scrollbar().onPointerUp();
      expect(
        await colorAt(390, 131),
        isColor(over(kScrollbarSliderBackground)),
      );
    });

    test('follows the first of two fingers', () {
      create();
      scrollbar().onMouseOver(const Offset(390, 131));
      scrollbar().onPointerDown(const Offset(390, 131), pointer: 1);
      expect(
        scrollbar().onPointerDown(const Offset(390, 50), pointer: 2),
        isTrue,
      );
      scrollbar().onPointerMove(const Offset(200, 50), pointer: 2);
      expect(editor.layout.currentScrollTop, 1308);
      scrollbar().onPointerUp(pointer: 2);
      scrollbar().onPointerMove(const Offset(390, 142), pointer: 1);
      expect(editor.layout.currentScrollTop, 1428);
      scrollbar().onPointerUp(pointer: 1);
      scrollbar().onPointerMove(const Offset(390, 131), pointer: 1);
      expect(editor.layout.currentScrollTop, 1428);
    });

    test('asks for no frame before the editor is shown', () {
      editor = TestEditor(List.filled(200, 'x').join('\n'), isShown: false);
      editor.layout.setScrollPosition(.immediate, scrollTop: 100);
      expect(editor.isWaitingForFrame, isFalse);
      editor.view.isShown = true;
      expect(editor.isWaitingForFrame, isTrue);
    });

    test('lets go of the mouse when the editor is not shown any more', () {
      create();
      scrollbar().onMouseOver(const Offset(390, 131));
      scrollbar().onPointerDown(const Offset(390, 131));
      editor.view.isShown = false;
      editor.view.isShown = true;
      scrollbar().onPointerMove(const Offset(390, 142));
      expect(editor.layout.currentScrollTop, 1308);
      expect(scrollbar().contains(const Offset(390, 131)), isFalse);
    });

    test('has a background if the theme says so', () async {
      create();
      editor.changeTheme(.dark, colors: {'scrollbar.background': '#ff0000'});
      scrollbar().onMouseOver(const Offset(390, 200));
      editor
        ..nextFrame(100)
        ..nextFrame();
      expect(await colorAt(390, 200), isColor(const Color(0xFFFF0000)));
      expect(await colorAt(380, 200), isColor(over(background)));
    });

    test('holds the slider where the mouse took it', () {
      create();
      scrollbar().onMouseOver(const Offset(390, 5));
      expect(scrollbar().onPointerDown(const Offset(390, 5)), isTrue);
      expect(editor.layout.currentScrollTop, 0);
      scrollbar().onPointerMove(const Offset(390, 6));
      expect(editor.layout.currentScrollTop, 11);
    });

    test('is painted again when it looks different', () {
      create();
      ConfigurationChangedEvent? last;
      editor.configuration.onDidChange.listen((event) => last = event);
      bool concernsChange(EditorOptions options) {
        editor.configuration.updateOptions(options);
        editor.view.render();
        expect(scrollbar().shouldRender, isFalse);
        scrollbar().handleEvents([ViewConfigurationChangedEvent(last!)]);
        return scrollbar().shouldRender;
      }

      expect(
        concernsChange(EditorOptions(renderControlCharacters: false)),
        isFalse,
      );
      expect(concernsChange(EditorOptions(glyphMargin: false)), isTrue);
      expect(
        concernsChange(
          EditorOptions(
            scrollbar: const EditorScrollbarOptions(scrollByPage: true),
          ),
        ),
        isTrue,
      );
      editor.view.render();
      editor.layout.setScrollPosition(.immediate, scrollTop: 10);
      expect(scrollbar().shouldRender, isTrue);
      editor.view.render();
      scrollbar().handleEvents([
        const ViewDecorationsChangedEvent.all(),
        const ViewFlushedEvent(),
      ]);
      expect(scrollbar().shouldRender, isFalse);
      editor.changeTheme(.light);
      expect(scrollbar().shouldRender, isTrue);
    });

    test('is painted again when the mouse comes onto the slider', () {
      create();
      var paints = 0;
      editor.view.scrollLayer.addListener(() => paints++);
      int paintsAt(double x, double y) {
        paints = 0;
        scrollbar().onMouseOver(Offset(x, y));
        return paints;
      }

      // It comes with the next frame, and is not painted for the mouse alone.
      expect(paintsAt(100, 100), 0);
      editor.nextFrame();
      expect(paints, 1);
      expect(paintsAt(110, 100), 0);
      expect(paintsAt(390, 100), 0);
      expect(paintsAt(390, 5), 1);
      expect(paintsAt(390, 6), 0);
      expect(paintsAt(390, 100), 1);
      paints = 0;
      scrollbar().onMouseLeave();
      expect(paints, 0);
      editor.nextFrame();
      expect(paints, 1);
    });

    test('is not painted for the mouse if there is nothing to scroll', () {
      create(text: 'x', scrollbar: const EditorScrollbarOptions());
      editor.configuration.updateOptions(
        EditorOptions(scrollBeyondLastLine: false),
      );
      editor.view.render();
      var paints = 0;
      editor.view.scrollLayer.addListener(() => paints++);
      scrollbar()
        ..onMouseOver(const Offset(390, 5))
        ..onMouseOver(const Offset(100, 100))
        ..onMouseLeave();
      expect(paints, 0);
      expect(editor.isWaitingForFrame, isFalse);
    });

    test('is gone when the editor is shown again', () async {
      create();
      scrollbar().onMouseOver(const Offset(100, 100));
      editor.nextFrame(100);
      var paints = 0;
      editor.view.scrollLayer.addListener(() => paints++);
      editor.view.isShown = false;
      expect(paints, 1);
      editor.now += 1000;
      expect(await colorAt(390, 10), isColor(over(background)));
    });

    testWidgets('stays when the mouse leaves while it holds the slider', (
      tester,
    ) async {
      create();
      scrollbar().onMouseOver(const Offset(390, 5));
      scrollbar().onPointerDown(const Offset(390, 5));
      scrollbar().onMouseLeave();
      await tester.pump(const Duration(seconds: 1));
      expect(scrollbar().contains(const Offset(390, 200)), isTrue);
      scrollbar().onPointerUp();
      expect(scrollbar().contains(const Offset(390, 200)), isFalse);
    });

    test('gives the other slider no color while one is held', () async {
      create(text: _lines(100));
      scrollbar().onMouseOver(const Offset(390, 5));
      editor
        ..nextFrame(100)
        ..nextFrame();
      scrollbar().onPointerDown(const Offset(390, 5));
      final left = editor.configuration.options
          .get(.layoutInfo)
          .contentLeft
          .toDouble();
      scrollbar().onPointerMove(Offset(left + 2, 235));
      expect(
        await colorAt(left + 2, 235),
        isColor(over(kScrollbarSliderBackground)),
      );
      scrollbar().onPointerUp();
      expect(
        await colorAt(left + 2, 235),
        isColor(over(kScrollbarSliderHoverBackground)),
      );
    });

    test('can have a slider that is thicker than it', () async {
      create(scrollbar: const EditorScrollbarOptions(verticalSliderSize: 30));
      scrollbar().onMouseOver(const Offset(100, 100));
      editor
        ..nextFrame(100)
        ..nextFrame();
      expect(await colorAt(377, 5), isColor(over(background)));
      expect(await colorAt(378, 5), isColor(over(kScrollbarSliderBackground)));
      expect(scrollbar().contains(const Offset(378, 5)), isTrue);
      expect(scrollbar().contains(const Offset(377, 5)), isFalse);
      expect(scrollbar().contains(const Offset(378, 100)), isFalse);
      expect(scrollbar().contains(const Offset(400, 5)), isFalse);
    });

    test('goes back on Windows if the mouse is far away', () {
      final system = operatingSystem;
      addTearDown(() => operatingSystem = system);
      create();
      scrollbar().onMouseOver(const Offset(390, 5));
      scrollbar().onPointerDown(const Offset(390, 5));
      for (final (system, x, top) in [
        (OperatingSystem.windows, 250.0, 1090),
        (OperatingSystem.windows, 249.0, 0),
        (OperatingSystem.macintosh, 249.0, 1090),
      ]) {
        operatingSystem = system;
        scrollbar().onPointerMove(Offset(x, 105));
        expect(editor.layout.currentScrollTop, top, reason: '$system $x');
      }
    });

    test('scrolls by a page if the user wants that', () {
      create(scrollbar: const EditorScrollbarOptions(scrollByPage: true));
      scrollbar().onMouseOver(const Offset(390, 200));
      scrollbar().onPointerDown(const Offset(390, 200));
      expect(editor.layout.currentScrollTop, 240);
      scrollbar().onPointerUp();
      scrollbar().onPointerDown(const Offset(390, 1));
      expect(editor.layout.currentScrollTop, 0);
    });

    test('scrolls sideways', () async {
      create(text: _lines(100));
      scrollbar().onMouseOver(const Offset(100, 100));
      editor
        ..nextFrame(100)
        ..nextFrame();
      final EditorLayoutInfo(:contentLeft, :contentWidth) = editor
          .configuration
          .options
          .get(.layoutInfo);
      final left = contentLeft.toDouble();
      final right = left + contentWidth - 14;
      expect(
        await colorAt(left, 239),
        isColor(over(kScrollbarSliderBackground)),
      );
      expect(scrollbar().contains(Offset(left, 228)), isTrue);
      expect(scrollbar().contains(Offset(left, 227)), isFalse);
      expect(scrollbar().contains(Offset(left - 1, 228)), isFalse);
      // It ends as if the other one were beside it.
      expect(scrollbar().onPointerDown(Offset(right, 235)), isFalse);
      expect(scrollbar().onPointerDown(Offset(right - 1, 235)), isTrue);
      expect(
        editor.layout.currentScrollLeft,
        editor.layout.scrollWidth - editor.layout.currentViewport.width,
      );
      expect(editor.layout.currentScrollTop, 0);
      scrollbar().onPointerUp();

      // The place of a click is the middle of the slider.
      expect(scrollbar().onPointerDown(Offset(left + 100, 235)), isTrue);
      final row = await editor.draw();
      final columns = [
        for (var x = left.toInt(); x < right; x++)
          if (!isColor(over(background)).matches(row.colorAt(x, 238), {})) x,
      ];
      expect((columns.first + columns.last + 1) / 2 - left, closeTo(100, 1));
    });

    test('is beside the minimap, at the edge of the text', () {
      create();
      for (final side in MinimapSide.values) {
        editor.configuration.updateOptions(
          EditorOptions(minimap: EditorMinimapOptions(side: side)),
        );
        scrollbar().onMouseOver(const Offset(100, 100));
        final EditorLayoutInfo(:contentLeft, :contentWidth, :minimap) = editor
            .configuration
            .options
            .get(.layoutInfo);
        expect(minimap.minimapWidth, greaterThan(0));
        final right =
            contentLeft +
            contentWidth +
            (side == .right ? minimap.minimapWidth : 0);
        expect(scrollbar().contains(Offset(right - 0.5, 100)), isTrue);
        expect(scrollbar().contains(Offset(right + 0.5, 100)), isFalse);
      }
    });

    test('is cut off where the text begins', () async {
      create(
        text: '${_lines()}\n${'x' * 1000}',
        scrollbar: const EditorScrollbarOptions(
          vertical: .visible,
          horizontal: .visible,
          verticalScrollbarSize: 390,
          horizontalScrollbarSize: 1000,
          verticalSliderSize: 390,
          horizontalSliderSize: 1000,
        ),
      );
      editor
        ..configuration.updateOptions(
          EditorOptions(minimap: const EditorMinimapOptions(enabled: false)),
        )
        ..nextFrame(100)
        ..nextFrame();
      Future<Rect?> paint() async =>
          (await editor.drawPart(scrollbar()))
              .inkIn(const Rect.fromLTWH(0, 0, 400, 240));

      final EditorLayoutInfo(:contentLeft, :contentWidth) =
          editor.view.layoutInfo;
      expect(contentWidth, lessThan(390));
      expect((await paint())!.left, contentLeft);
      expect((await paint())!.top, 0);
      expect(scrollbar().contains(Offset(contentLeft - 0.5, 1)), isFalse);
      expect(scrollbar().contains(Offset(contentLeft + 0.5, 1)), isTrue);

      editor.configuration.updateOptions(
        EditorOptions(lineNumbersMinChars: 60),
      );
      expect(editor.view.layoutInfo.contentWidth, isNegative);
      expect(await paint(), isNull);
      for (final x in [1.0, 390.0, 399.5]) {
        expect(scrollbar().contains(Offset(x, 1)), isFalse);
      }
    });

    test('has a thin slider in its middle, also where it is cut off', () async {
      create(
        scrollbar: const EditorScrollbarOptions(
          vertical: .visible,
          verticalScrollbarSize: 60,
          verticalSliderSize: 10,
        ),
      );
      var cuts = 0;
      for (var chars = 5; ; chars++) {
        editor
          ..configuration.updateOptions(
            EditorOptions(
              lineNumbersMinChars: chars,
              overviewRulerLanes: 0,
              minimap: const EditorMinimapOptions(enabled: false),
            ),
          )
          ..nextFrame(100)
          ..nextFrame();
        final EditorLayoutInfo(:contentLeft, :contentWidth) =
            editor.view.layoutInfo;
        final picture = await editor.drawPart(scrollbar());
        // The bar goes from 340 on.
        expect(
          [
            for (var x = 300; x < 400; x++)
              if (picture.colorAt(x, 5).a > 0) x,
          ],
          [for (var x = math.max(365, contentLeft); x < 375; x++) x],
        );
        if (contentLeft > 365 && contentLeft < 375) cuts++;
        if (contentWidth <= 0) break;
      }
      expect(cuts, greaterThan(0));
    });

    test('has the sizes of the options', () async {
      create(
        scrollbar: const EditorScrollbarOptions(
          vertical: .visible,
          verticalScrollbarSize: 20,
          verticalSliderSize: 5,
        ),
      );
      editor
        ..nextFrame(100)
        ..nextFrame();
      final slider = over(kScrollbarSliderBackground);
      final row = await editor.draw();
      expect(
        [for (var x = 380; x < 400; x++) row.colorAt(x, 5)]
            .map((color) => isColor(slider).matches(color, {})),
        [for (var i = 0; i < 20; i++) i >= 7 && i < 12],
      );
    });

    test('is not there if the user does not want it', () async {
      create(scrollbar: const EditorScrollbarOptions(vertical: .hidden));
      scrollbar().onMouseOver(const Offset(390, 5));
      expect(editor.isWaitingForFrame, isFalse);
      expect(scrollbar().contains(const Offset(390, 5)), isFalse);

      // Without it the other one goes to the end of the text.
      editor.layout.maxLineWidth = 1200;
      scrollbar().onMouseOver(const Offset(100, 100));
      final EditorLayoutInfo(:contentLeft, :contentWidth) = editor
          .configuration
          .options
          .get(.layoutInfo);
      final end = contentLeft + contentWidth;
      expect(scrollbar().contains(Offset(end - 0.5, 235)), isTrue);
      expect(scrollbar().contains(Offset(end + 0.5, 235)), isFalse);
      editor.configuration.updateOptions(
        EditorOptions(scrollbar: const EditorScrollbarOptions()),
      );
      expect(scrollbar().contains(const Offset(390, 5)), isTrue);
    });
  });

  group('ScrollDecoration', () {
    test('is behind the scrollbar', () async {
      create(scrollbar: const EditorScrollbarOptions(vertical: .visible));
      editor
        ..changeTheme(
          .dark,
          colors: {
            'scrollbar.shadow': '#ff0000',
            'scrollbarSlider.background': '#0000ff',
          },
        )
        ..configuration.updateOptions(
          EditorOptions(minimap: const EditorMinimapOptions(enabled: false)),
        );
      editor.layout.setScrollPosition(.immediate, scrollTop: 1);
      editor
        ..nextFrame(100)
        ..nextFrame();
      expect((await colorAt(100, 0)).r, greaterThan(0.3));
      expect(await colorAt(395, 0), isColor(const Color(0xFF0000FF)));
    });

    test('is not there if the user does not want it', () async {
      create(
        text: List.filled(100, '').join('\n'),
        scrollbar: const EditorScrollbarOptions(useShadows: false),
      );
      editor.layout.setScrollPosition(.immediate, scrollTop: 1);
      editor.configuration.updateOptions(
        EditorOptions(renderLineHighlight: .none),
      );
      expect(await colorAt(100, 0), isColor(over(background)));
      editor.configuration.updateOptions(
        EditorOptions(scrollbar: const EditorScrollbarOptions()),
      );
      expect(await colorAt(100, 0), isNot(isColor(over(background))));
    });
  });
}
