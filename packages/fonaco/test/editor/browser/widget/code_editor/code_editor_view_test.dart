@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/config/system_font_measurements.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/editor/browser/view.dart';
import 'package:fonaco/src/editor/browser/widget/code_editor/code_editor_view.dart';
import 'package:fonaco/src/platform/colors.dart';
import 'package:fonaco/src/platform/frames.dart';

import '../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import '../../../../support/test_font.dart';
import '../../../../support/test_input.dart';

void main() {
  setUpAll(loadTestFont);

  late TestThemeService themes;
  late EditorServices services;

  setUp(() {
    final fonts = SystemFontMeasurements();
    services = EditorServices(
      fontMeasurements: fonts,
      themes: themes = TestThemeService(
        DefaultColorTheme(colorRegistry, .dark),
      ),
      scheduleAtNextAnimationFrame: scheduleAtNextFrame,
    );
    addTearDown(() {
      services.dispose();
      themes.dispose();
      fonts.dispose();
    });
  });

  ITextModel createText(String text) {
    final result = services.createText(text);
    addTearDown(result.dispose);
    return result;
  }

  CodeEditor create(String? text) {
    final editor = CodeEditor(
      services,
      text: text == null ? null : createText(text),
      options: EditorOptions(
        fontFamily: kTestFontFamily,
        fontSize: 20,
        lineHeight: 24,
      ),
    );
    addTearDown(editor.dispose);
    return editor;
  }

  /// In the corner of the window, 400 by 240 pixels.
  Future<void> show(WidgetTester tester, List<Widget> views) async {
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Align(
          alignment: .topLeft,
          child: Column(
            mainAxisSize: .min,
            children: [
              for (final view in views)
                SizedBox(width: 400, height: 240, child: view),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Where the character behind [position] is.
  Offset placeOf(WidgetTester tester, CodeEditor editor, Position position) {
    final layout = editor.getOption(.layoutInfo);
    return tester.getTopLeft(
          find.byWidgetPredicate(
            (widget) => widget is CodeEditorView && widget.editor == editor,
          ),
        ) +
        Offset(
          layout.contentLeft + (position.column - 1) * 12 + 1,
          editor.getTopForPosition(position) - editor.scrollTop + 12,
        );
  }

  testWidgets('shows a text, types into it and hears the mouse', (
    tester,
  ) async {
    final editor = create('one two\nthree');
    await show(tester, [CodeEditorView(editor: editor, autofocus: true)]);
    final EditorLayoutInfo(:width, :height) = editor.getOption(.layoutInfo);
    expect((width, height), (400, 240));
    expect(editor.hasTextFocus, isTrue);
    expect(services.focusedEditor, editor);
    await pressKey(tester, 'ArrowRight');
    expect(editor.position, const Position(1, 2));
    // A command of a contribution
    await pressKey(tester, 'Backspace', ['ctrlCmd']);
    expect(editor.text.getValue(), 'ne two\nthree');
    await tester.tapAt(
      placeOf(tester, editor, const Position(2, 3)),
      kind: .mouse,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(editor.position, const Position(2, 3));
  });

  testWidgets('another text comes with a new view, and the focus stays', (
    tester,
  ) async {
    final editor = create('one');
    final focus = <bool>[];
    await show(tester, [CodeEditorView(editor: editor, autofocus: true)]);
    editor
      ..onDidChangeTextFocus.listen(focus.add)
      ..setText(createText('two\nlines'));
    await tester.pump();
    final view = tester
        .widget<EditorViewport>(find.byType(EditorViewport))
        .view;
    expect(view.isShown, isTrue);
    expect(tester.takeException(), isNull);
    await pressKey(tester, 'ArrowDown');
    expect(editor.position, const Position(2, 1));
    expect(editor.hasTextFocus, isTrue);
    expect(focus, isEmpty);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('between two texts neither a key nor the mouse does harm', (
    tester,
  ) async {
    final editor = create('one two');
    final clipboard = TestClipboard();
    await show(tester, [
      CodeEditorView(editor: editor, clipboard: clipboard, autofocus: true),
    ]);
    final place = placeOf(tester, editor, const Position(1, 5));
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: place);
    await mouse.down(place);
    await mouse.moveBy(const Offset(12, 0));
    expect(editor.selection, const Selection(1, 5, 1, 6));

    editor.setText(createText('next text'));
    // Flutter has not built it yet.
    await mouse.moveBy(const Offset(12, 0));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: place, scrollDelta: const Offset(0, 40)),
    );
    await mouse.up();
    await mouse.moveBy(const Offset(-12, 0));
    await mouse.down(place);
    await mouse.up();
    expect(editor.selection, const Selection(1, 1, 1, 1));
    // The keys are for the text that is there.
    await pressKey(tester, 'ArrowRight', ['shift']);
    await pressKey(tester, 'KeyC', ['ctrlCmd']);
    expect(editor.selection, const Selection(1, 1, 1, 2));
    expect(clipboard.content.text, 'n');
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(editor.text.getValue(), 'next text');
  });

  testWidgets('an input method that begins between two texts does no harm', (
    tester,
  ) async {
    final system = TestSystem(tester);
    final editor = create('one');
    await show(tester, [CodeEditorView(editor: editor, autofocus: true)]);
    editor.setText(createText('next'));
    // Flutter has not built it yet.
    await system.compose('a');
    await system.compose('ab');
    await tester.pump();
    expect(editor.isComposing, isFalse);
    expect(editor.text.getValue(), 'next');
    await system.compose('c');
    await system.commit('c');
    expect(editor.isComposing, isFalse);
    expect(editor.text.getValue(), 'cnext');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('between two texts nothing behind the editor is clicked', (
    tester,
  ) async {
    final editor = create('one');
    var clicks = 0;
    await show(tester, [
      Stack(
        children: [
          GestureDetector(onTap: () => clicks++, behavior: .opaque),
          CodeEditorView(editor: editor),
        ],
      ),
    ]);
    for (final text in ['two', 'three']) {
      editor.setText(createText(text));
      await tester.tapAt(const Offset(200, 10), kind: .mouse);
      expect(clicks, 0);
      expect(editor.position, const Position(1, 1));
      await tester.pump();
      // And then the editor has the mouse again.
      await tester.tapAt(const Offset(200, 10), kind: .mouse);
      await tester.pump(const Duration(seconds: 1));
      expect(clicks, 0);
      expect(editor.position, isNot(const Position(1, 1)));
    }
  });

  testWidgets('between two texts what is typed goes to the next one', (
    tester,
  ) async {
    final system = TestSystem(tester);
    final editor = create('one two');
    await show(tester, [CodeEditorView(editor: editor, autofocus: true)]);
    editor.position = const Position(1, 4);
    await tester.pump();
    await system.type('x');
    expect(editor.text.getValue(), 'onex two');

    editor.setText(createText('next'));
    await system.type('y');
    await system.type('z');
    expect(editor.text.getValue(), 'yznext');
    await tester.pump();
    await system.type('!');
    expect(editor.text.getValue(), 'yz!next');

    await system.compose('a');
    expect(editor.isComposing, isTrue);
    editor.setText(createText('last'));
    expect(editor.isComposing, isFalse);
    await system.compose('ab');
    await system.commit('ab');
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(editor.isComposing, isFalse);
    await system.type('c');
    expect(editor.text.getValue(), 'clast');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('its zones are there again when the widget comes back', (
    tester,
  ) async {
    final editor = create('one\ntwo');
    editor.zones.changeZones(
      (change) => change.add(ViewZone(afterLineNumber: 1)),
    );
    for (var i = 0; i < 2; i++) {
      await show(tester, [CodeEditorView(editor: editor)]);
      final place = placeOf(tester, editor, const Position(2, 1));
      expect(place.dy, 24 * 2 + 12);
      await tester.tapAt(place, kind: .mouse);
      await tester.pump(const Duration(seconds: 1));
      expect(editor.position, const Position(2, 1));
      editor.position = const Position(1, 1);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('without an open text only the background is there', (
    tester,
  ) async {
    final editor = create(null);
    await show(tester, [CodeEditorView(editor: editor, autofocus: true)]);
    Color background() =>
        tester.widget<ColoredBox>(find.byType(ColoredBox)).color;
    Color expected(IColorTheme theme) =>
        theme.getColor(kEditorBackground)!.toUi();
    expect(find.byType(EditorViewport), findsNothing);
    expect(background(), expected(themes.colorTheme));
    final light = DefaultColorTheme(colorRegistry, .light);
    themes.setTheme(light);
    await tester.pump();
    expect(background(), expected(light));
    expect(editor.hasTextFocus, isTrue);
    await pressKey(tester, 'KeyX');
    await pressKey(tester, 'Enter');
    expect(editor.text.getValue(), '');

    editor.setText(createText('one'));
    await tester.pump();
    expect(find.byType(EditorViewport), findsOne);
    expect(find.byType(ColoredBox), findsNothing);
    editor.text.dispose();
    await tester.pump();
    expect(find.byType(EditorViewport), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two editors hand over the focus, and only one types', (
    tester,
  ) async {
    final (a, b) = (create('first'), create('second'));
    await show(tester, [
      CodeEditorView(editor: a, autofocus: true),
      CodeEditorView(editor: b),
    ]);
    final log = <String>[];
    a.onDidChangeTextFocus.listen((has) => log.add('a $has'));
    b.onDidChangeTextFocus.listen((has) => log.add('b $has'));
    await tester.tapAt(placeOf(tester, b, const Position(1, 1)), kind: .mouse);
    await tester.pump(const Duration(seconds: 1));
    expect(log, ['a false', 'b true']);
    expect((a.hasTextFocus, b.hasTextFocus), (false, true));
    expect(services.activeEditor, b);
    await pressKey(tester, 'Delete');
    expect((a.text.getValue(), b.text.getValue()), ('first', 'econd'));
    await tester.pump(const Duration(seconds: 1));
  });

  // This one is upstream's, from codeEditorWidget.test.ts. The others of that file are in
  // code_editor_test.dart of donaco.
  testWidgets(
    'mouse down just below an empty line at a sub-pixel editor offset targets that line',
    (tester) async {
      final editor = create('')
        ..updateOptions(
          EditorOptions.fromJson(const {
            'padding': {'top': 12, 'bottom': 12},
          }),
        );
      await show(tester, [
        Padding(
          padding: const .only(top: 0.1),
          child: CodeEditorView(editor: editor),
        ),
      ]);
      final viewport = find.byType(EditorViewport);
      expect(tester.getTopLeft(viewport).dy, 0.1);
      // The first whole pixel below the line, which is 12 to 36 in the editor.
      const place = Offset(200, 36);
      expect(
        tester
            .widget<EditorViewport>(viewport)
            .view
            .getTargetAt(place - tester.getTopLeft(viewport)),
        isA<EmptyTarget>(),
      );
      await tester.tapAt(place, kind: .mouse);
      await tester.pump(const Duration(seconds: 1));
      expect(editor.position, const Position(1, 1));
    },
  );

  testWidgets('without an open text nothing is copied', (tester) async {
    final clipboard = TestClipboard();
    await clipboard.write('kept', const ClipboardMetadata());
    await show(tester, [
      CodeEditorView(
        editor: create(null),
        clipboard: clipboard,
        autofocus: true,
      ),
    ]);
    for (final key in ['KeyC', 'KeyX']) {
      await pressKey(tester, key, ['ctrlCmd']);
      expect(clipboard.content.text, 'kept');
    }
  });

  group('two widgets with one editor', () {
    List<EditorView?> viewsIn(WidgetTester tester) => [
      for (final element in find.byType(CodeEditorView).evaluate())
        switch (find
            .descendant(
              of: find.byElementPredicate((it) => it == element),
              matching: find.byType(EditorViewport),
            )
            .evaluate()
            .firstOrNull
            ?.widget) {
          EditorViewport(:final view) => view,
          _ => null,
        },
    ];

    Widget sized(CodeEditor editor, double width, {Key? key}) => Align(
      key: key,
      alignment: .topLeft,
      child: SizedBox(
        width: width,
        child: CodeEditorView(editor: editor),
      ),
    );

    testWidgets('the newer one shows it, and the other one gets it back', (
      tester,
    ) async {
      final editor = create('one');
      var changes = 0;
      editor.onDidChangeOptions.listen((_) => changes++);
      final first = sized(editor, 400, key: const ValueKey(1));
      final second = sized(editor, 300, key: const ValueKey(2));
      int width() => editor.getOption(.layoutInfo).width;

      for (final before in [
        <Widget>[],
        [first],
      ]) {
        await show(tester, before);
        changes = 0;
        await show(tester, [first, second]);
        expect(viewsIn(tester), [isNull, isNotNull]);
        expect(width(), 300);
        expect(changes, lessThan(3));
        editor.type('x');
        await tester.pump();
        expect(viewsIn(tester).last!.isShown, isTrue);

        await show(tester, [first]);
        expect(viewsIn(tester), [isNotNull]);
        expect(viewsIn(tester).single!.isShown, isTrue);
        expect(width(), 400);
        // The one that goes did not show it.
        await show(tester, [first, second]);
        await show(tester, [second]);
        expect(viewsIn(tester), [isNotNull]);
        expect(width(), 300);
      }
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('another text or theme changes nothing of that', (
      tester,
    ) async {
      final editor = create('one');
      await show(tester, [sized(editor, 400), sized(editor, 300)]);
      editor.setText(createText('two'));
      themes.setTheme(DefaultColorTheme(colorRegistry, .light));
      await tester.pump();
      expect(viewsIn(tester), [isNull, isNotNull]);
      editor.setText(null);
      await tester.pump();
      expect(viewsIn(tester), [isNull, isNull]);
      editor.setText(createText('three'));
      await tester.pump();
      expect(viewsIn(tester), [isNull, isNotNull]);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets(
      'the older one can move in the frame in which the other comes',
      (tester) async {
        final editor = create('one');
        final key = GlobalKey();
        final first = sized(editor, 400, key: key);
        await show(tester, [first]);
        var changes = 0;
        editor.onDidChangeOptions.listen((_) => changes++);
        await show(tester, [
          Row(children: [Expanded(child: first)]),
          sized(editor, 300),
        ]);
        expect(viewsIn(tester), [isNull, isNotNull]);
        expect(viewsIn(tester).last!.isShown, isTrue);
        expect(editor.getOption(.layoutInfo).width, 300);
        expect(changes, lessThan(3));
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets('a view that was left hears of nothing after the frame', (
      tester,
    ) async {
      final editor = create('one');
      final first = sized(editor, 400, key: const ValueKey(1));
      await show(tester, [first]);
      final left = viewsIn(tester).single!;
      expect(left.mouseStyle.value, MouseStyle.text);
      await show(tester, [first, sized(editor, 300, key: const ValueKey(2))]);
      expect(left.isLeft, isTrue);
      expect(left.isShown, isFalse);
      editor.updateOptions(
        EditorOptions.fromJson(const {'mouseStyle': 'copy'}),
      );
      await tester.pump();
      expect(viewsIn(tester).last!.mouseStyle.value, MouseStyle.copy);
      expect(left.mouseStyle.value, MouseStyle.text);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a page above another one gives it back', (tester) async {
      final editor = create('one');
      final navigator = GlobalKey<NavigatorState>();
      PageRouteBuilder<void> page(double width) =>
          PageRouteBuilder(pageBuilder: (_, _, _) => sized(editor, width));
      await show(tester, [
        Navigator(key: navigator, onGenerateRoute: (_) => page(400)),
      ]);
      navigator.currentState!.push(page(300)).ignore();
      await tester.pumpAndSettle();
      expect(editor.getOption(.layoutInfo).width, 300);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(editor.getOption(.layoutInfo).width, 400);
      expect(viewsIn(tester).single!.isShown, isTrue);
    });
  });

  testWidgets('its text can change while Flutter builds', (tester) async {
    final editor = create('one');
    await show(tester, [CodeEditorView(editor: editor)]);
    await show(tester, [
      CodeEditorView(editor: editor),
      Builder(
        builder: (_) {
          editor.setText(createText('two'));
          return const SizedBox();
        },
      ),
    ]);
    expect(find.byType(EditorViewport), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('gives the application its keys and the focus node', (
    tester,
  ) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    final keys = <LogicalKeyboardKey>[];
    final editor = create('one');
    await show(tester, [
      CodeEditorView(
        editor: editor,
        focusNode: node,
        onKeyEvent: (_, event) {
          keys.add(event.logicalKey);
          return event.logicalKey == .arrowRight ? .handled : .ignored;
        },
      ),
    ]);
    expect(editor.hasTextFocus, isFalse);
    node.requestFocus();
    await tester.pump();
    expect(editor.hasTextFocus, isTrue);
    await pressKey(tester, 'ArrowRight');
    expect(editor.position, const Position(1, 1));
    await pressKey(tester, 'End');
    expect(editor.position, const Position(1, 4));
    expect(keys.toSet(), {
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.end,
    });
  });

  testWidgets('asks the application how decorations look', (tester) async {
    final editor = create('one');
    editor.changeDecorations(
      (accessor) => accessor.addDecoration(
        const Range(1, 1, 1, 2),
        ModelDecorationOptions(
          description: 'test',
          className: 'box',
          inlineClassName: 'text',
        ),
      ),
    );
    final (styles, boxes) = (<String>{}, <String>{});
    await show(tester, [
      CodeEditorView(
        editor: editor,
        styleOfDecoration: (className) {
          styles.add(className);
          return null;
        },
        boxStyleOfDecoration: (className) {
          boxes.add(className);
          return null;
        },
      ),
    ]);
    expect(styles, {'text'});
    expect(boxes, {'box'});
  });

  testWidgets('has the keys of its services, and those of words', (
    tester,
  ) async {
    Future<Position> pressRight(List<KeyBinding> keyBindings) async {
      final own = EditorServices(
        fontMeasurements: services.fontMeasurements,
        themes: themes,
        scheduleAtNextAnimationFrame: scheduleAtNextFrame,
        keyBindings: keyBindings,
      );
      final text = own.createText('one two');
      final editor = CodeEditor(own, text: text);
      await show(tester, [CodeEditorView(editor: editor, autofocus: true)]);
      await pressKey(tester, 'ArrowRight', [
        if (operatingSystem == .macintosh) 'alt' else 'ctrlCmd',
      ]);
      final result = editor.position;
      await tester.pumpWidget(const SizedBox());
      editor.dispose();
      text.dispose();
      own.dispose();
      return result;
    }

    expect(await pressRight(const []), const Position(1, 1));
    expect(
      await pressRight(EditorServices.defaultKeyBindings),
      const Position(1, 4),
    );
  });

  testWidgets('another editor takes the place of the first', (tester) async {
    final (a, b) = (create('first'), create('second'));
    await show(tester, [CodeEditorView(editor: a, autofocus: true)]);
    await show(tester, [CodeEditorView(editor: b, autofocus: true)]);
    expect((a.hasTextFocus, b.hasTextFocus), (false, true));
    await pressKey(tester, 'Delete');
    expect((a.text.getValue(), b.text.getValue()), ('first', 'econd'));
    // It hears nothing of the first any more.
    final view = tester
        .widget<EditorViewport>(find.byType(EditorViewport))
        .view;
    a.setText(createText('third'));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<EditorViewport>(find.byType(EditorViewport)).view,
      same(view),
    );
  });

  testWidgets('paints the same as before when the widget is built again', (
    tester,
  ) async {
    final editor = create('one\ntwo');
    var count = 0;
    Widget build() => CodeEditorView(
      editor: editor,
      styleOfDecoration: (_) {
        count++;
        return null;
      },
    );
    await show(tester, [build()]);
    final view = tester
        .widget<EditorViewport>(find.byType(EditorViewport))
        .view;
    await show(tester, [build()]);
    expect(
      tester.widget<EditorViewport>(find.byType(EditorViewport)).view,
      same(view),
    );
    expect(count, 0);
  });

  testWidgets(
    'makes one line for a letter and for a line that comes, and rests '
    'between two blinks of the cursor',
    (tester) async {
      final system = TestSystem(tester);
      // Scrollbars fade by the clock of the machine, which does not go on with the
      // test.
      final editor = create(List.filled(100, 'one two').join('\n'))
        ..updateOptions(
          EditorOptions.fromJson(const {
            'scrollbar': {'vertical': 'hidden', 'horizontal': 'hidden'},
          }),
        )
        ..position = const Position(3, 1);
      await show(tester, [CodeEditorView(editor: editor, autofocus: true)]);
      await tester.pump(const Duration(seconds: 1));
      final view = tester
          .widget<EditorViewport>(find.byType(EditorViewport))
          .view;
      List<Object?> texts() => [
        for (var line = 1; line <= 100; line++) view.lines.getLineText(line),
      ];
      var before = texts();
      expect(before.nonNulls, hasLength(greaterThan(9)));
      List<int> madeLines() {
        final after = texts();
        final result = [
          for (final (i, text) in after.indexed)
            if (text != null && !identical(text, before[i])) i + 1,
        ];
        before = after;
        return result;
      }

      await system.type('a');
      await tester.pump();
      expect(madeLines(), [3]);

      // One more line comes into view at the end, and one of 24 pixels goes.
      final last = before.lastIndexWhere((text) => text != null) + 1;
      editor.scrollTo(top: 24);
      await tester.pump();
      expect(madeLines(), [last + 1]);

      await tester.pump(const Duration(seconds: 1));
      var frames = 0;
      void count(Duration _) {
        frames++;
        tester.binding.addPostFrameCallback(count);
      }

      tester.binding.addPostFrameCallback(count);
      for (var time = 0; time < 5000; time += 10) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(frames, 10);
      expect(madeLines(), isEmpty);
    },
  );
}
