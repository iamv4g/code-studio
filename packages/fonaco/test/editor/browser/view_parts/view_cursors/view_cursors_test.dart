@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/cursor_events.dart';
import 'package:donaco/src/editor/common/input_mode.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/tokens/sparse_multiline_tokens.dart';
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_cursors/view_cursors.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kCursor = Color(0xFFFF0000);
const _kInside = Color(0xFF0000FF);
const _kColors = {
  'editorCursor.foreground': '#ff0000',
  'editorCursor.background': '#0000ff',
};

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;

  /// What is on the screen, until the layer asks for another picture.
  TestPicture? shown;

  void create(
    String text, {
    EditorOptions? options,
    EditorColorScheme type = .dark,
    Map<String, String> colors = _kColors,
    double pixelRatio = 2,
    bool? hasFocus = true,
    bool isShown = true,
    PartStyle? Function(String className)? styleOfDecoration,
  }) {
    final own = editor = TestEditor(
      text,
      options: EditorOptions(cursorBlinking: .solid)
          .updatedWith(options ?? EditorOptions()),
      pixelRatio: pixelRatio,
      isShown: isShown,
      styleOfDecoration: styleOfDecoration,
    );
    editor.changeTheme(type, colors: colors);
    if (hasFocus != null) {
      editor.viewModel.hasFocus = hasFocus;
    }
    addTearDown(own.dispose);
    shown = null;
    editor.view.cursorLayer.addListener(() => shown = null);
  }

  int left() => editor.configuration.options.get(.layoutInfo).contentLeft;

  Future<TestPicture> draw() async {
    editor.view.render();
    return shown ??= await editor.drawLayer(editor.view.cursorLayer);
  }

  /// The box of all cursors, from the start of the text.
  Future<Rect?> ink([Rect? area]) async => (await draw())
      .inkIn(
        area?.translate(left().toDouble(), 0) ??
            const Rect.fromLTWH(0, 0, 1000, 1000),
      )
      ?.translate(-left().toDouble(), 0);

  void select(List<Selection> selections, {CursorChangeReason? reason}) =>
      editor.viewModel.setSelections('test', selections, reason ?? .notSet);

  void moveTo(int lineNumber, int column) =>
      select([Selection(lineNumber, column, lineNumber, column)]);

  Rect box(double left, double top, double width, double height) =>
      Rect.fromLTWH(left, top, width, height);

  group('ViewCursors', () {
    test('is a line between two characters', () async {
      create('abc\nabc');
      expect(await ink(), box(0, 0, 2, 24));
      moveTo(2, 3);
      expect(await ink(), box(23, 24, 2, 24));
      expect((await draw()).colorAt(left() + 23, 30), _kCursor);
    });

    test('is there for each selection, at its end', () async {
      create('abc\nabc\nabc');
      select(const [
        Selection(1, 1, 1, 3),
        Selection(2, 3, 2, 2),
        Selection(3, 1, 3, 1),
      ]);
      expect(await ink(box(0, 0, 300, 24)), box(23, 0, 2, 24));
      expect(await ink(box(0, 24, 300, 24)), box(11, 24, 2, 24));
      expect(await ink(box(0, 48, 300, 24)), box(0, 48, 2, 24));
    });

    test('is not there before the editor has the focus', () async {
      create('abc', hasFocus: null);
      expect(await ink(), isNull);
    });

    test('is there only with the focus', () async {
      create('abc', hasFocus: false);
      expect(await ink(), isNull);
      select(const [Selection(1, 2, 1, 2), Selection(1, 3, 1, 3)]);
      expect(await ink(), isNull);
      editor.viewModel.hasFocus = true;
      expect(await ink(), box(11, 0, 14, 24));
      editor.viewModel.hasFocus = false;
      expect(await ink(), isNull);
    });

    test('has the width and the height that the user wants', () async {
      create('abc', options: EditorOptions(cursorWidth: 1, cursorHeight: 10));
      moveTo(1, 2);
      expect(await ink(), box(12, 7, 1, 10));
      editor.configuration.updateOptions(
        EditorOptions(cursorWidth: 100, cursorHeight: 100),
      );
      expect(await ink(), box(11, 0, 12, 24));
    });

    for (final (style, expected) in [
      (CursorStyle.lineThin, box(12, 0, 1, 24)),
      (CursorStyle.block, box(12, 0, 12, 24)),
      (CursorStyle.blockOutline, box(12, 0, 12, 24)),
      (CursorStyle.underline, box(12, 22, 12, 2)),
      (CursorStyle.underlineThin, box(12, 23, 12, 1)),
    ]) {
      test('can be ${style.id}', () async {
        create('a\t\nb', options: EditorOptions(cursorStyle: style));
        // As wide as a character, although it is on a tab.
        moveTo(1, 2);
        expect(await ink(), expected);
        // Nothing is at the end of a line.
        moveTo(2, 2);
        expect(await ink(), expected.translate(0, 24));
        final picture = await draw();
        expect(
          picture.colorAt(left() + 16, 24 + 12).a,
          style == .block ? 1 : 0,
        );
      });
    }

    test('is as wide as the character under it', () async {
      // A flag has no picture in the font of the tests, but the two characters
      // of which it is made.
      create(
        'a\u{1F1FB}\u{1F1F3}b',
        options: EditorOptions(cursorStyle: .blockOutline),
      );
      moveTo(1, 2);
      editor.view.render();
      expect(editor.view.getOffsetForColumn(const Position(1, 6)), 36);
      expect(await ink(), box(12, 0, 24, 24));
      // It never stands inside.
      moveTo(1, 4);
      expect(await ink(), box(12, 0, 24, 24));
    });

    test('has another shape while typed text replaces what is there', () async {
      addTearDown(() => globalInputMode.mode = .insert);
      create('abc');
      globalInputMode.mode = .overtype;
      expect(await ink(), box(0, 0, 12, 24));
    });

    test('shows the character that is under it', () async {
      create(
        'xMx',
        options: EditorOptions(cursorStyle: .block),
        // Linux draws letters of another color thinner or thicker.
        colors: const {..._kColors, 'editor.foreground': '#0000ff'},
      );
      moveTo(1, 2);
      final picture = await draw();
      final text = await editor.drawLayer(editor.view.textLayer);
      var count = 0;
      for (var y = 0; y < 24; y++) {
        for (var x = left() + 12; x < left() + 24; x++) {
          // As much of it as in the text
          final covered = text.colorAt(x, y).a;
          expect(picture.colorAt(x, y).b, closeTo(covered, 0.02));
          if (picture.colorAt(x, y) == _kInside) {
            count++;
          }
        }
      }
      expect(count, greaterThan(10));
    });

    test('shows a character only if it is wide enough', () async {
      // It fills its cell.
      const character = '\u2588';
      Future<bool> isSeen(
        EditorOptions options, {
        double pixelRatio = 2,
      }) async {
        create('x$character', options: options, pixelRatio: pixelRatio);
        moveTo(1, 2);
        final picture = await draw();
        return [
          for (var x = left() + 12; x < left() + 24; x++)
            picture.colorAt(x, 12),
        ].any((color) => color.b > 0.5);
      }

      expect(await isSeen(EditorOptions(cursorWidth: 2)), isFalse);
      expect(await isSeen(EditorOptions(cursorWidth: 3)), isTrue);
      expect(await isSeen(EditorOptions(cursorStyle: .block)), isTrue);
      // Thin, although it takes 2.5 pixels.
      expect(
        await isSeen(EditorOptions(cursorStyle: .lineThin), pixelRatio: 0.4),
        isFalse,
      );
    });

    test('shows the character in its style', () async {
      create('a c', options: EditorOptions(cursorStyle: .block));
      moveTo(1, 3);
      // Below the character
      Future<double> under() async => (await draw()).colorAt(left() + 24, 21).b;
      expect(await under(), 0);
      const underlined = 4 | 4 << 11;
      editor.model.tokenization.setSemanticTokens([
        SparseMultilineTokens(1, .fromList([0, 2, 3, underlined])),
      ], isComplete: true);
      expect(await under(), greaterThan(0.5));
    });

    test('has at least one pixel of the screen', () async {
      create(
        'abc',
        options: EditorOptions(cursorStyle: .lineThin),
        pixelRatio: 0.5,
      );
      editor.view.render();
      final picture = await editor.drawLayer(
        editor.view.cursorLayer,
        scale: 0.5,
      );
      expect(
        [for (var x = 0; x < picture.width; x++) picture.colorAt(x, 6)]
            .where((color) => color.a > 0),
        [_kCursor],
      );
    });

    group('beside one pixel', () {
      void createNarrow(String text, int column, {EditorOptions? options}) {
        create(
          text,
          options: options,
          styleOfDecoration: (className) =>
              className == 'narrow' ? const PartStyle(emptyWidth: 1) : null,
        );
        editor.model.deltaDecorations([], [
          ModelDeltaDecoration(
            range: Range(1, column, 1, column),
            options: ModelDecorationOptions(
              description: 'test',
              beforeContentClassName: 'narrow',
              showIfCollapsed: true,
            ),
          ),
        ]);
        editor.view.render();
      }

      test('stands between it and the character', () async {
        createNarrow('abc', 1);
        expect(editor.view.getOffsetForColumn(const Position(1, 1)), 1);
        expect(await ink(), box(0, 0, 2, 24));
      });

      test('is as wide as that', () async {
        // The space has no width.
        createNarrow(
          'a\u200bc',
          3,
          options: EditorOptions(cursorStyle: .block),
        );
        moveTo(1, 2);
        expect(editor.view.getOffsetForColumn(const Position(1, 3)), 13);
        expect(await ink(), box(12, 0, 1, 24));
      });
    });

    for (final style in [CursorStyle.line, CursorStyle.block]) {
      test('is not where a long line is cut, as ${style.id}', () async {
        create(
          'x' * 30,
          options: EditorOptions(
            cursorStyle: style,
            stopRenderingLineAfter: 10,
          ),
        );
        moveTo(1, 5);
        expect(await ink(), isNotNull);
        moveTo(1, 20);
        expect(await ink(), isNull);
      });
    }

    test('stands in front of a character with its accent', () async {
      create('ae\u0301b', options: EditorOptions(cursorStyle: .blockOutline));
      moveTo(1, 3);
      expect(await ink(), box(12, 0, 12, 24));
    });

    test('has other colors when there are several', () async {
      create(
        'abc',
        colors: const {
          ..._kColors,
          'editorMultiCursor.primary.foreground': '#00ff00',
          'editorMultiCursor.secondary.foreground': '#ffffff',
        },
      );
      select(const [Selection(1, 3, 1, 3), Selection(1, 1, 1, 1)]);
      final picture = await draw();
      expect(picture.colorAt(left() + 24, 12), const Color(0xFF00FF00));
      expect(picture.colorAt(left(), 12), const Color(0xFFFFFFFF));
      moveTo(1, 1);
      expect((await draw()).colorAt(left(), 12), _kCursor);
    });

    test('has the colors of several in a view that comes later', () async {
      create(
        'abc',
        colors: const {'editorMultiCursor.primary.foreground': '#00ff00'},
      );
      select(const [Selection(1, 3, 1, 3), Selection(1, 1, 1, 1)]);
      final view = EditorView(
        editor.configuration,
        editor.theme,
        editor.viewModel,
        scheduleAtNextAnimationFrame: (_) => toDisposable(() {}),
        now: () => 0,
      );
      addTearDown(view.dispose);
      editor.viewModel.hasFocus = true;
      view.render();
      final picture = await editor.drawLayer(view.cursorLayer);
      expect(picture.colorAt(left() + 24, 12), const Color(0xFF00FF00));
    });

    test('has a border on a selection in high contrast', () async {
      create('abc', type: .highContrastDark);
      select(const [Selection(1, 1, 1, 3)]);
      var picture = await draw();
      expect(
        [for (var x = 22; x < 27; x++) picture.colorAt(left() + x, 12)],
        [
          const Color(0x00000000),
          _kInside,
          _kCursor,
          _kInside,
          const Color(0x00000000),
        ],
      );
      // Also where a line begins something is left of the cursor itself.
      select(const [Selection(1, 3, 1, 1)]);
      picture = await draw();
      expect(
        [for (var x = 0; x < 3; x++) picture.colorAt(left() + x, 12)],
        [_kInside, _kCursor, _kInside],
      );
    });

    test('ends at whole pixels of the screen', () async {
      create('abc', pixelRatio: 1.25);
      moveTo(1, 2);
      editor.view.render();
      // 2 pixels of the screen
      final picture = await editor.drawLayer(
        editor.view.cursorLayer,
        scale: 1.25,
      );
      final row = [
        for (var x = 0; x < picture.width; x++) picture.colorAt(x, 12),
      ].where((color) => color.a > 0);
      expect(row, [_kCursor, _kCursor]);
    });

    test('goes with the text', () async {
      create(List.filled(100, 'x' * 100).join('\n'));
      moveTo(20, 11);
      editor.layout.setScrollPosition(
        .immediate,
        scrollTop: 18 * 24,
        scrollLeft: 60,
      );
      expect(await ink(), box(59, 24, 2, 24));
      // Never above the margin
      editor.layout.setScrollPosition(.immediate, scrollLeft: 180);
      expect(await ink(), isNull);
      editor.layout.setScrollPosition(.immediate, scrollTop: 0, scrollLeft: 0);
      expect(await ink(), isNull);
    });

    test('is not painted again when nothing of it changes', () {
      create('abc\nabc\nabc');
      moveTo(2, 2);
      editor.view.render();
      var paints = 0;
      editor.view.cursorLayer.addListener(() => paints++);
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(3, 1, 3, 1), text: 'x'),
      ]);
      editor.view.render();
      expect(paints, 0);
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'x'),
      ]);
      editor.view.render();
      expect(paints, 1);

      // What only changes how they look
      final changes = <String, void Function()>{
        'the colors': () => editor.changeTheme(
          .dark,
          colors: const {'editorCursor.foreground': '#00ff00'},
        ),
        'a scroll': () =>
            editor.layout.setScrollPosition(.immediate, scrollTop: 1),
        'the font': () => editor.configuration.updateOptions(
          EditorOptions(fontWeight: 'bold'),
        ),
        'the editor is not on the screen': () => editor.view.isShown = false,
        'and is again': () => editor.view.isShown = true,
      };
      changes.forEach((what, change) {
        paints = 0;
        change();
        editor.view.render();
        expect(paints, 1, reason: what);
      });
      editor.viewModel.hasFocus = false;
      editor.view.render();
      paints = 0;
      editor.view.isShown = false;
      expect(paints, 0);
    });

    test('is a layer of its own only while it fades', () {
      create('abc');
      editor.view.render();
      final canvas = TestRecordingCanvas();
      editor.view.cursorLayer.paint(canvas, const Size(400, 240));
      Iterable<Symbol> names() =>
          canvas.invocations.map((it) => it.invocation.memberName);
      expect(names(), contains(#drawRect));
      expect(names(), isNot(contains(#saveLayer)));
    });

    test('is prepared again when something can move it', () {
      final editor = TestEditor('a\nb\nc', hasOnlyLines: true);
      addTearDown(editor.dispose);
      final cursors = ViewCursors(
        editor.context,
        scheduleAtNextAnimationFrame: (_) => fail('Nothing moves.'),
        now: () => 0,
        onNeedsPaint: () {},
      );
      addTearDown(cursors.dispose);
      editor.viewModel
        ..hasFocus = true
        ..setSelections('test', const [Selection(2, 1, 2, 1)]);
      bool hasChanged() {
        final result = cursors.shouldRender;
        editor
          ..prepare()
          ..prepareParts([cursors]);
        return result;
      }

      hasChanged();
      expect(hasChanged(), isFalse);
      ViewTokensChangedEvent tokens(int from, int to) =>
          ViewTokensChangedEvent([(fromLineNumber: from, toLineNumber: to)]);
      for (final (event, expected) in [
        (tokens(1, 1), false),
        (tokens(1, 2), true),
        (tokens(2, 3), true),
        (tokens(3, 3), false),
        (const ViewDecorationsChangedEvent.all(), true),
        (const ViewFlushedEvent(), true),
        (const ViewZonesChangedEvent(), true),
        (const ViewLinesChangedEvent(fromLineNumber: 1, count: 1), true),
        (
          const ViewLinesInsertedEvent(fromLineNumber: 1, toLineNumber: 1),
          true,
        ),
        (const ViewLinesDeletedEvent(fromLineNumber: 1, toLineNumber: 1), true),
        (const ViewLineMappingChangedEvent(), false),
        (const ViewLanguageConfigurationEvent(), false),
      ]) {
        cursors.handleEvents([event]);
        expect(hasChanged(), expected, reason: '$event');
      }
    });
  });

  group('ViewCursors in time', () {
    late int paints;
    late int frames;

    /// Lets the time pass in steps of 5 milliseconds, with a frame in each.
    Future<void> pass(WidgetTester tester, int milliseconds) async {
      for (var i = 0; i < milliseconds; i += 5) {
        editor.now += 5;
        await tester.pump(const Duration(milliseconds: 5));
        if (editor.isWaitingForFrame) {
          frames++;
          editor.nextFrame(0);
        }
      }
    }

    void start(CursorBlinking blinking, {EditorOptions? options}) {
      create(
        List.filled(100, 'abc').join('\n'),
        options: EditorOptions(cursorBlinking: blinking)
            .updatedWith(options ?? EditorOptions()),
      );
      editor.view.render();
      paints = frames = 0;
      editor.view.cursorLayer.addListener(() => paints++);
    }

    Future<double> alpha(WidgetTester tester) async =>
        (await tester.runAsync(draw))!.colorAt(left(), 12).a;

    testWidgets('comes and goes without a frame of its own', (tester) async {
      start(.blink);
      expect(await alpha(tester), 1);
      await pass(tester, 490);
      expect((await alpha(tester), paints), (1, 0));
      await pass(tester, 20);
      expect((await alpha(tester), paints), (0, 1));
      await pass(tester, 500);
      expect((await alpha(tester), paints), (1, 2));
      await pass(tester, 5000);
      expect((paints, frames), (12, 0));
      editor.view.isShown = false;
    });

    testWidgets('begins again when it moves', (tester) async {
      start(.blink);
      await pass(tester, 600);
      expect(await alpha(tester), 0);
      moveTo(1, 2);
      moveTo(1, 1);
      expect(await alpha(tester), 1);
      await pass(tester, 490);
      expect(await alpha(tester), 1);
      await pass(tester, 20);
      expect(await alpha(tester), 0);
      editor.view.isShown = false;
    });

    testWidgets('is there when the editor is shown again', (tester) async {
      start(.blink);
      await pass(tester, 600);
      expect(await alpha(tester), 0);
      editor.view.isShown = false;
      paints = 0;
      await pass(tester, 3000);
      expect((paints, frames), (0, 0));
      editor.view.isShown = true;
      expect(await alpha(tester), 1);
      await pass(tester, 510);
      expect(await alpha(tester), 0);
      editor.view.isShown = false;
    });

    for (final (what, act) in [
      ('gives up a selection', () => moveTo(1, 1)),
      (
        'gets another option',
        () => editor.configuration.updateOptions(EditorOptions(folding: false)),
      ),
    ]) {
      testWidgets('is there at once when the user $what', (tester) async {
        start(.blink);
        select(const [Selection(1, 2, 1, 1)]);
        await pass(tester, 510);
        expect(await alpha(tester), 0);
        // The cursor itself stays where it is.
        act();
        expect(await alpha(tester), 1);
        await pass(tester, 490);
        expect(await alpha(tester), 1);
        await pass(tester, 20);
        expect(await alpha(tester), 0);
        editor.view.isShown = false;
      });
    }

    for (final (what, act) in [
      ('without the focus', () => editor.viewModel.hasFocus = false),
      (
        'out of view',
        () {
          editor.layout.setScrollPosition(.immediate, scrollTop: 1000);
          editor.view.render();
        },
      ),
      (
        'when nothing can be typed',
        () => editor.configuration.updateOptions(EditorOptions(readOnly: true)),
      ),
      (
        'when the user does not want it',
        () => editor.configuration.updateOptions(
          EditorOptions(cursorBlinking: .solid),
        ),
      ),
    ]) {
      testWidgets('does nothing $what', (tester) async {
        start(.blink);
        await pass(tester, 600);
        act();
        editor.view.render();
        // Until the scrollbar is gone, which a scroll has brought
        await pass(tester, 1500);
        paints = frames = 0;
        await pass(tester, 3000);
        // A pending timer would fail the test too.
        expect((paints, frames), (0, 0));
      });
    }

    testWidgets('blinks again when it comes back into view', (tester) async {
      start(.blink);
      editor.layout.setScrollPosition(.immediate, scrollTop: 1000);
      editor.view.render();
      await pass(tester, 700);
      editor.layout.setScrollPosition(.immediate, scrollTop: 0);
      // Here, so that its timer is one of the test.
      editor.view.render();
      expect(await alpha(tester), 1);
      await pass(tester, 510);
      expect(await alpha(tester), 0);
      editor.view.isShown = false;
    });

    for (final (style, from, to) in const [
      (CursorBlinking.smooth, 100, 300),
      (CursorBlinking.phase, 100, 450),
      (CursorBlinking.expand, 100, 400),
    ]) {
      testWidgets('goes slowly with ${style.name}', (tester) async {
        start(style);
        Future<double> visibility() async => style == .expand
            ? ((await tester.runAsync(ink))?.height ?? 0) / 24
            : await alpha(tester);

        await pass(tester, 500 + from);
        expect((await visibility(), paints), (1, 0));
        await pass(tester, (to - from) ~/ 2);
        expect(await visibility(), closeTo(0.5, 0.1));
        await pass(tester, (to - from) ~/ 2 + 10);
        expect(await visibility(), 0);
        // Nothing is asked for while it is gone.
        frames = 0;
        await pass(tester, 2 * (500 - to) - 20);
        expect((await visibility(), frames), (0, 0));
        await pass(tester, to - from + 20);
        expect(await visibility(), 1);
        // It stops for good, and is there then.
        await pass(tester, 10000);
        paints = frames = 0;
        await pass(tester, 2000);
        expect((await visibility(), paints, frames), (1, 0, 0));
      });
    }

    testWidgets('grows from its middle with expand', (tester) async {
      start(.expand);
      moveTo(1, 2);
      editor.view.render();
      await pass(tester, 500 + 250);
      final box = await tester.runAsync(ink);
      final Rect(:left, :width, :center, :height) = box!;
      expect((left, width, center.dy), (11, 2, 12));
      expect(height, inInclusiveRange(10, 14));
      // A line below the character stays there.
      editor.configuration.updateOptions(
        EditorOptions(cursorStyle: .underlineThin),
      );
      editor.view.render();
      await pass(tester, 500 + 250);
      expect((await tester.runAsync(ink))!.top, greaterThanOrEqualTo(22));
      editor.view.isShown = false;
    });

    testWidgets('does not blink before it is on the screen', (tester) async {
      create(
        'abc',
        options: EditorOptions(cursorBlinking: .blink),
        isShown: false,
      );
      editor.view.render();
      paints = 0;
      editor.view.cursorLayer.addListener(() => paints++);
      await pass(tester, 600);
      expect((paints, await alpha(tester)), (0, 1));
    });

    testWidgets('glides for 80 milliseconds', (tester) async {
      create(
        'abc\nabc',
        options: EditorOptions(cursorSmoothCaretAnimation: .on),
      );
      editor.now = 1000;
      editor.view.render();
      Future<double> top() async => (await tester.runAsync(ink))!.top;

      // Not before the user has moved it
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 1),
          options: ModelDecorationOptions(description: 'test', lineHeight: 2),
        ),
      ]);
      final end = editor.layout.getVerticalOffsetForLineNumber(2).toDouble();
      expect(end, greaterThan(24));
      expect((await tester.runAsync(ink))!.bottom, end);
      // The scrollbar comes and goes.
      while (editor.isWaitingForFrame) {
        editor.nextFrame(1000);
      }

      moveTo(2, 1);
      editor.view.render();
      expect(editor.isWaitingForFrame, isTrue);
      editor.nextFrame(79);
      expect(editor.isWaitingForFrame, isTrue);
      expect(await top(), inExclusiveRange(end - 3, end + 1));
      // The end is painted too, and that is all.
      var paints = 0;
      editor.view.cursorLayer.addListener(() => paints++);
      editor.nextFrame(1);
      expect((paints, editor.isWaitingForFrame), (1, false));
      expect(await top(), end);

      // The same place again
      moveTo(2, 1);
      editor.view.render();
      expect(editor.isWaitingForFrame, isFalse);

      // A frame can be late.
      moveTo(1, 1);
      editor.view.render();
      editor.now += 500;
      expect(await top(), 0);
      editor.nextFrame(0);
      expect(editor.isWaitingForFrame, isFalse);
    });

    testWidgets('does not glide out of view', (tester) async {
      create(
        List.filled(100, 'abc').join('\n'),
        options: EditorOptions(cursorSmoothCaretAnimation: .on),
      );
      editor.view.render();
      moveTo(90, 1);
      editor.view.render();
      expect(editor.isWaitingForFrame, isFalse);
    });

    testWidgets('glides to where it goes', (tester) async {
      start(.solid, options: EditorOptions(cursorSmoothCaretAnimation: .on));
      moveTo(1, 4);
      expect((await tester.runAsync(ink))!.left, 0);
      await pass(tester, 40);
      expect((await tester.runAsync(ink))!.left, inExclusiveRange(15, 34));
      // From where it is
      moveTo(1, 1);
      expect((await tester.runAsync(ink))!.left, inExclusiveRange(15, 34));
      await pass(tester, 100);
      expect((await tester.runAsync(ink))!.left, 0);
      paints = frames = 0;
      await pass(tester, 1000);
      expect((paints, frames), (0, 0));
      // Not with a scroll
      editor.layout.setScrollPosition(.immediate, scrollTop: 10);
      expect((await tester.runAsync(ink))!.bottom, 14);
      // Not when another one comes
      select(const [Selection(1, 4, 1, 4), Selection(2, 1, 2, 1)]);
      expect((await tester.runAsync(ink))!.right, 37);
      paints = 0;
      await pass(tester, 100);
      expect(paints, 0);
    });

    testWidgets('glides only when the user moves it', (tester) async {
      start(
        .solid,
        options: EditorOptions(cursorSmoothCaretAnimation: .explicit),
      );
      moveTo(1, 4);
      expect((await tester.runAsync(ink))!.left, 35);
      select(const [Selection(1, 1, 1, 1)], reason: .explicit);
      expect((await tester.runAsync(ink))!.left, 35);
      await pass(tester, 100);
      expect((await tester.runAsync(ink))!.left, 0);
    });
  });
}
