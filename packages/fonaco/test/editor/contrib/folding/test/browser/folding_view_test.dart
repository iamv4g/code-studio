@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/config/system_font_measurements.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/editor/browser/view.dart';
import 'package:fonaco/src/editor/browser/widget/code_editor/code_editor_view.dart';
import 'package:fonaco/src/platform/frames.dart';

import '../../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import '../../../../../support/test_editor.dart' show TestPicture;
import '../../../../../support/test_font.dart';
import '../../../../../support/test_input.dart';

void main() {
  setUpAll(loadTestFont);

  late CodeEditor editor;

  /// Lines of 24 pixels, and two regions: from line 1 to 2, and from line 3 to 4.
  const text = 'ab\n  c\nd\n  e\nf';

  /// Until the regions are found and nothing fades. A cursor can go on blinking.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> show(
    WidgetTester tester, {
    String text = text,
    EditorOptions? options,
  }) async {
    // Nothing fades: the view has a clock of its own.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final fonts = SystemFontMeasurements();
    final themes = TestThemeService(DefaultColorTheme(colorRegistry, .dark));
    final services = EditorServices(
      fontMeasurements: fonts,
      themes: themes,
      scheduleAtNextAnimationFrame: scheduleAtNextFrame,
      clipboard: TestClipboard(),
    );
    final model = services.createText(text);
    final own = editor = CodeEditor(
      services,
      text: model,
      options: EditorOptions(
        fontFamily: kTestFontFamily,
        fontSize: 20,
        lineHeight: 24,
        renderLineHighlight: .none,
      ).updatedWith(options ?? EditorOptions()),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      own.dispose();
      model.dispose();
      services.dispose();
      themes.dispose();
      fonts.dispose();
    });
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Align(
          alignment: .topLeft,
          child: SizedBox(
            width: 400,
            height: 240,
            child: CodeEditorView(editor: own),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  EditorView viewOf(WidgetTester tester) =>
      tester.widget<EditorViewport>(find.byType(EditorViewport)).view;

  EditorLayoutInfo layout() => editor.getOption(.layoutInfo);

  Offset arrowOf(int line) => Offset(
    layout().decorationsLeft + 2 + layout().decorationsWidth / 2,
    line * 24 - 12,
  );

  List<int> hidden() => [
    for (var line = 1; line <= editor.text.lineCount; line++)
      if (!editor.viewModel.coordinatesConverter.modelPositionIsVisible(
        Position(line, 1),
      ))
        line,
  ];

  /// How strong the strongest pixel of the arrow beside a line of the view is, from 0 to 1,
  /// and where it is painted.
  Future<({double opacity, Rect? box})> arrow(
    WidgetTester tester,
    int line,
  ) async {
    final view = viewOf(tester);
    const size = Size(400, 240);
    final recorder = PictureRecorder();
    view.marginLayer.paint(Canvas(recorder), size);
    final picture = await tester.runAsync(() => TestPicture.of(recorder, size));
    final background = picture!.colorAt(layout().decorationsLeft, 239);
    final color = const Color(0xFFC5C5C5);
    var opacity = 0.0;
    Rect? box;
    for (var y = (line - 1) * 24; y < line * 24; y++) {
      for (var x = layout().decorationsLeft; x < layout().contentLeft; x++) {
        final found =
            (picture.colorAt(x, y).r - background.r) / (color.r - background.r);
        if (found > 0.02) {
          final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
          box = box?.expandToInclude(pixel) ?? pixel;
        }
        opacity = found > opacity ? found : opacity;
      }
    }
    return (opacity: opacity, box: box);
  }

  Future<TestGesture> mouseAt(WidgetTester tester, Offset place) async {
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: const Offset(700, 500));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(place);
    await tester.pump();
    return mouse;
  }

  MouseCursor? cursor() =>
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

  testWidgets('an arrow is there with the mouse over the margin', (
    tester,
  ) async {
    await show(tester);
    expect((await arrow(tester, 1)).opacity, 0);
    final mouse = await mouseAt(tester, const Offset(2, 200));
    final (:opacity, :box) = await arrow(tester, 1);
    expect(opacity, greaterThan(0.9));
    expect((await arrow(tester, 2)).opacity, 0);
    // As Chrome paints it with the font and the styles of VS Code, in a lane of 26 pixels
    expect(layout().decorationsWidth, 26);
    final lane = layout().decorationsLeft.toDouble();
    expect(box!.left - lane, closeTo(6, 1));
    expect(box.right - lane, closeTo(24, 1));
    expect(box.top, closeTo(7, 1));
    expect(box.bottom, closeTo(17, 1));

    await mouse.moveTo(Offset(layout().contentLeft + 5, 30));
    await tester.pump();
    expect((await arrow(tester, 1)).opacity, 0);
    await mouse.moveTo(const Offset(2, 200));
    await mouse.moveTo(const Offset(500, 200));
    await tester.pump();
    expect((await arrow(tester, 1)).opacity, 0);
  });

  testWidgets('nothing is painted for the mouse without an arrow', (
    tester,
  ) async {
    await show(tester, text: 'a\nb');
    final paints = <void>[];
    viewOf(tester).marginLayer.addListener(() => paints.add(null));
    await mouseAt(tester, const Offset(2, 200));
    expect(paints, isEmpty);
    // One that comes while the mouse is there is seen at once.
    editor.executeEdits('test', [.insert(const Position(2, 1), ' ')]);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect((await arrow(tester, 1)).opacity, greaterThan(0.9));
  });

  testWidgets('the arrows are always there, or never, with the option', (
    tester,
  ) async {
    await show(tester, options: EditorOptions(showFoldingControls: .always));
    expect((await arrow(tester, 1)).opacity, greaterThan(0.9));
    editor.updateOptions(EditorOptions(showFoldingControls: .never));
    await settle(tester);
    await mouseAt(tester, const Offset(2, 200));
    await settle(tester);
    expect((await arrow(tester, 1)).opacity, 0);
  });

  testWidgets('a click on the arrow folds and unfolds', (tester) async {
    await show(tester);
    await tester.tapAt(arrowOf(1), kind: .mouse);
    await settle(tester);
    expect(hidden(), [2]);
    // It points to the right now, and is seen without the mouse.
    final (:opacity, :box) = await arrow(tester, 1);
    expect(opacity, greaterThan(0.9));
    final lane = layout().decorationsLeft.toDouble();
    expect(box!.left - lane, closeTo(11, 1));
    expect(box.right - lane, closeTo(21, 1));
    expect(box.top, closeTo(3, 1));
    expect(box.bottom, closeTo(21, 1));
    await tester.tapAt(arrowOf(1), kind: .mouse);
    await settle(tester);
    expect(hidden(), isEmpty);
    // Beside it the click is for the text.
    await tester.tapAt(
      Offset(layout().contentLeft - 1, arrowOf(3).dy),
      kind: .mouse,
    );
    await settle(tester);
    expect(hidden(), isEmpty);
    expect(editor.selection.position, const Position(3, 1));
  });

  testWidgets('a finger folds with the arrow too', (tester) async {
    await show(tester);
    await tester.tapAt(arrowOf(3));
    await settle(tester);
    expect(hidden(), [4]);
  });

  testWidgets('a click on the dots behind a folded line unfolds', (
    tester,
  ) async {
    await show(tester);
    final view = viewOf(tester);
    double widthOf(int line) => view.getLineWidth(line)!;
    final plain = widthOf(1);
    await tester.tapAt(arrowOf(1));
    await settle(tester);
    // The sign with 0.2 of the size of the font at each side
    final wide = widthOf(1);
    expect(wide, greaterThan(plain + 8));
    final dots = Offset(layout().contentLeft + (plain + wide) / 2, 12);

    final mouse = await mouseAt(tester, dots);
    expect(cursor(), SystemMouseCursors.click);
    for (final place in [
      Offset(layout().contentLeft + 4, 12),
      Offset(layout().contentLeft + wide + 4, 12),
      dots + const Offset(0, 24),
    ]) {
      await mouse.moveTo(place);
      await tester.pump();
      expect(cursor(), SystemMouseCursors.text);
    }
    await mouse.moveTo(Offset(layout().contentLeft + 4, 12));
    await mouse.down(Offset(layout().contentLeft + 4, 12));
    await mouse.up();
    await settle(tester);
    expect(hidden(), [2]);
    await mouse.moveTo(dots);
    await mouse.down(dots);
    await mouse.up();
    await settle(tester);
    expect(hidden(), isEmpty);
    expect(widthOf(1), plain);
  });

  testWidgets('the pointer is a hand on the arrow', (tester) async {
    await show(tester);
    final mouse = await mouseAt(tester, arrowOf(1));
    expect(cursor(), SystemMouseCursors.click);
    await mouse.moveTo(arrowOf(2));
    await tester.pump();
    expect(cursor(), SystemMouseCursors.text);
  });

  testWidgets('what the mouse does is told after another view has come', (
    tester,
  ) async {
    await show(tester);
    final events = <EditorMouseEvent>[];
    addTearDown(editor.mouseEvents.onDown.listen(events.add).dispose);
    final other = editor.services.createText('x\n  y');
    addTearDown(other.dispose);
    editor.setText(other);
    await settle(tester);
    await tester.tapAt(arrowOf(1), kind: .mouse);
    await settle(tester);
    expect(events, hasLength(1));
    expect(hidden(), [2]);
  });

  group('A mouse that rests', () {
    Offset dots(WidgetTester tester) =>
        Offset(layout().contentLeft + viewOf(tester).getLineWidth(1)! - 8, 12);

    testWidgets('sees the arrows of another text', (tester) async {
      await show(tester);
      final mouse = await mouseAt(tester, const Offset(2, 200));
      final other = editor.services.createText('x\n  y');
      addTearDown(other.dispose);
      var leaves = 0;
      addTearDown(editor.mouseEvents.onLeave.listen((_) => leaves++).dispose);
      editor.setText(other);
      await settle(tester);
      expect((await arrow(tester, 1)).opacity, greaterThan(0.9));
      await mouse.moveTo(const Offset(700, 500));
      await settle(tester);
      expect(leaves, 1);
      expect((await arrow(tester, 1)).opacity, 0);
    });

    testWidgets('sees them where a selection ends', (tester) async {
      await show(tester);
      final mouse = await mouseAt(tester, Offset(layout().contentLeft + 4, 60));
      await mouse.down(Offset(layout().contentLeft + 4, 60));
      await mouse.moveTo(const Offset(2, 60));
      await tester.pump();
      expect((await arrow(tester, 1)).opacity, 0);
      await mouse.up();
      await tester.pump();
      expect((await arrow(tester, 1)).opacity, greaterThan(0.9));
    });

    testWidgets('has the pointer of what has come under it', (tester) async {
      await show(tester);
      editor.services.commands.execute(FoldingCommands.foldAll.id, editor);
      await settle(tester);
      final place = dots(tester);
      final mouse = await mouseAt(tester, place);
      expect(cursor(), SystemMouseCursors.click);
      await mouse.down(place);
      await mouse.up();
      await settle(tester);
      expect(hidden(), [4]);
      expect(cursor(), SystemMouseCursors.text);

      editor.services.commands.execute(FoldingCommands.foldAll.id, editor);
      await settle(tester);
      expect(cursor(), SystemMouseCursors.click);
      editor.viewModel.viewLayout.setScrollPosition(.immediate, scrollTop: 24);
      await settle(tester);
      // The second line is there now, which is shorter.
      expect(cursor(), SystemMouseCursors.text);
    });
  });

  testWidgets('the dots are found in a view that has scrolled', (tester) async {
    // Long enough to scroll in both directions
    final text = [
      for (var i = 0; i < 12; i++) ...['ab${'c' * i}', '  ${'x' * 60}'],
    ].join('\n');
    await show(
      tester,
      text: text,
      options: EditorOptions(
        padding: const EditorPadding(top: 10),
        smoothScrolling: false,
      ),
    );
    final ids = [for (var line = 1; line < 24; line += 4) line];
    editor.selections = [for (final line in ids) Selection(line, 1, line, 1)];
    editor.services.commands.execute(FoldingCommands.fold.id, editor);
    await settle(tester);
    final view = viewOf(tester);
    final left = layout().contentLeft;
    PointerPlace at(int line, double x, double y) =>
        view.getPointerPlaceAt(Offset(x, y + 10 + (line - 1) * 24));
    void check({double left = 0, double top = 0}) {
      // Where the folded lines 5 and 9 are in view
      for (final (number, line) in [(5, 4), (9, 7)]) {
        final end =
            layout().contentLeft + view.getLineWidth(number)! - 8 - left;
        expect(at(line, end, 12 - top), PointerPlace.onControl);
        expect(at(line, end, -top), PointerPlace.onControl);
        expect(at(line, end, 23.5 - top), PointerPlace.onControl);
        expect(at(line, end - 30, 12 - top), PointerPlace.onText);
        expect(at(line, end, 24 - top), PointerPlace.onText);
        expect(at(line, end, -0.5 - top), PointerPlace.onText);
      }
    }

    expect(at(1, left + view.getLineWidth(1)! - 8, 0), PointerPlace.onControl);
    expect(at(1, left + view.getLineWidth(1)! - 8, -1), PointerPlace.onText);
    check();
    editor.viewModel.viewLayout.setScrollPosition(
      .immediate,
      scrollTop: 50,
      scrollLeft: 20,
    );
    await settle(tester);
    check(left: 20, top: 50);
  });

  testWidgets('the dots end with the last line', (tester) async {
    await show(tester, text: 'ab\n  c');
    editor.services.commands.execute(FoldingCommands.foldAll.id, editor);
    await settle(tester);
    final view = viewOf(tester);
    final left = layout().contentLeft + view.getLineWidth(1)! - 8;
    expect(view.getPointerPlaceAt(Offset(left, 23.9)), PointerPlace.onControl);
    expect(view.getPointerPlaceAt(Offset(left, 24)), PointerPlace.onText);
    expect(view.lines.hasPlaceholderAt(1, left - layout().contentLeft), true);
    expect(view.lines.hasPlaceholderAt(2, left - layout().contentLeft), false);
  });

  testWidgets('the dots are at the left of a line from right to left', (
    tester,
  ) async {
    await show(tester, text: '\u05D0\u05D1\n  c');
    editor.text.deltaDecorations(const [], [
      ModelDeltaDecoration(
        range: const Range(1, 1, 1, 1),
        options: ModelDecorationOptions(
          description: 'test',
          textDirection: .rtl,
        ),
      ),
    ]);
    editor.services.commands.execute(FoldingCommands.foldAll.id, editor);
    await settle(tester);
    final view = viewOf(tester);
    final (:left, :right) = view.lines.getExtentOfLine(1)!;
    expect(left, greaterThan(100));
    final start = layout().contentLeft + left;
    PointerPlace at(double x) => view.getPointerPlaceAt(Offset(x, 12));
    expect(at(start - 2), PointerPlace.onText);
    expect(at(start + 8), PointerPlace.onControl);
    expect(at(start + right - left - 8), PointerPlace.onText);
  });

  testWidgets('the dots are behind letters of any direction', (tester) async {
    await show(tester, text: '\u05D0\u05D1 \u05D2 ab\n  c');
    editor.services.commands.execute(FoldingCommands.foldAll.id, editor);
    await settle(tester);
    final width = viewOf(tester).getLineWidth(1)!;
    final mouse = await mouseAt(
      tester,
      Offset(layout().contentLeft + width - 8, 12),
    );
    expect(cursor(), SystemMouseCursors.click);
    await mouse.moveTo(Offset(layout().contentLeft + 8, 12));
    await tester.pump();
    expect(cursor(), SystemMouseCursors.text);
  });
}
