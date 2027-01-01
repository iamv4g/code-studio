// Upstream: src/vs/editor/test/browser/widget/codeEditorWidget.test.ts

@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/config/system_font_measurements.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/editor/browser/view.dart';
import 'package:fonaco/src/editor/browser/view_parts/decorations/decoration_style.dart';
import 'package:fonaco/src/editor/browser/widget/code_editor/code_editor_view.dart';
import 'package:fonaco/src/platform/colors.dart';
import 'package:fonaco/src/platform/frames.dart';
import 'package:fonaco/src/platform/system_screen_reader.dart';

import '../../../../../../donaco/test/base/test/common/utils.dart';
import '../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import '../../../../support/test_editor.dart' show TestPicture;
import '../../../../support/test_font.dart';
import '../../../../support/test_input.dart';

/// A field with the focus of its own.
class const _Field(final String name) extends StatefulWidget {
  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState() extends State<_Field> {
  final node = FocusNode();

  @override
  void dispose() {
    node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: node, child: Text(widget.name));
}

class _CountingScreenReader() extends SystemScreenReader {
  int count = 0;

  @override
  void refresh() => count++;
}

void main() {
  setUpAll(loadTestFont);

  late TestThemeService themes;
  late TestClipboard clipboard;
  late EditorServices services;

  setUp(() {
    final fonts = SystemFontMeasurements();
    services = EditorServices(
      fontMeasurements: fonts,
      themes: themes = TestThemeService(
        DefaultColorTheme(colorRegistry, .dark),
      ),
      scheduleAtNextAnimationFrame: scheduleAtNextFrame,
      clipboard: clipboard = TestClipboard(),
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

  EditorView viewOf(WidgetTester tester) =>
      tester.widget<EditorViewport>(find.byType(EditorViewport)).view;

  /// Whether nobody can listen to [view] any more.
  Matcher isDisposed() => predicate((EditorView view) {
    void listener() {}
    try {
      view.mouseStyle
        ..addListener(listener)
        ..removeListener(listener);
      return false;
    } on FlutterError {
      return true;
    }
  }, 'is disposed of');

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

  testWidgets('it takes the focus only if it is told to', (tester) async {
    final editor = create('one');
    await show(tester, [CodeEditorView(editor: editor)]);
    expect(editor.hasWidgetFocus, isFalse);
    await tester.pumpWidget(const SizedBox());
    await show(tester, [CodeEditorView(editor: editor, autofocus: true)]);
    expect(editor.hasTextFocus, isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('between two texts neither a key nor the mouse does harm', (
    tester,
  ) async {
    final editor = create('one two');
    await show(tester, [CodeEditorView(editor: editor, autofocus: true)]);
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

  // The only one of upstream here. The others that are ported are in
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
        isA<EmptyTarget>().having(
          (target) => target.isOutsideLines,
          'isOutsideLines',
          isFalse,
        ),
      );
      await tester.tapAt(place, kind: .mouse);
      await tester.pump(const Duration(seconds: 1));
      expect(editor.position, const Position(1, 1));
    },
  );

  testWidgets('without an open text nothing is copied', (tester) async {
    clipboard.content = const ClipboardContent(text: 'kept');
    await show(tester, [CodeEditorView(editor: create(null), autofocus: true)]);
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

    group('and zones', () {
      late List<String> built;
      late CodeEditor editor;

      Widget view(String name, {Key? key, FocusNode? focusNode}) => SizedBox(
        key: key ?? ValueKey(name),
        height: 240,
        child: CodeEditorView(
          editor: editor,
          focusNode: focusNode,
          zoneBuilder: (context, zone) {
            DefaultTextStyle.of(context);
            built.add('$name ${zone.content}');
            return _Field('${zone.content}');
          },
          zoneMarginBuilder: (_, zone) => Text('${zone.content}!'),
        ),
      );

      /// The texts in the zones and beside them, with the widget that shows them.
      List<String> shown(WidgetTester tester) => [
        for (final element in find.byType(CodeEditorView).evaluate())
          for (final zone in ['a', 'b'])
            if (find
                .descendant(
                  of: find.byElementPredicate((it) => it == element),
                  matching: find.byWidgetPredicate(
                    (it) => it is _Field && it.name == zone,
                  ),
                )
                .evaluate()
                .isNotEmpty)
              '${(element.findAncestorWidgetOfExactType<SizedBox>()!.key! as ValueKey).value} $zone',
      ];

      setUp(() {
        built = [];
        editor = create('one\ntwo\nthree');
        editor.zones.changeZones((change) {
          for (final name in ['a', 'b']) {
            change.add(
              ViewZone(
                afterLineNumber: 1,
                content: name,
                keepsWidget: name == 'b',
              ),
            );
          }
        });
      });

      testWidgets('are in the one that shows it, and are made once', (
        tester,
      ) async {
        await show(tester, [view('1')]);
        expect(shown(tester), ['1 a', '1 b']);
        expect(built, ['1 a', '1 b']);
        built.clear();
        await show(tester, [view('1'), view('2')]);
        expect(shown(tester), ['2 a', '2 b']);
        expect(built, ['2 a', '2 b']);
        expect(find.text('a!'), findsOneWidget);
        built.clear();
        editor
          ..type('x')
          ..zones.changeZones(
            (change) => change.add(ViewZone(afterLineNumber: 2, content: 'c')),
          );
        await tester.pump();
        expect(built, ['2 c']);
        built.clear();
        await show(tester, [view('1')]);
        expect(shown(tester), ['1 a', '1 b']);
        expect(built, ['1 a', '1 b', '1 c']);
        await tester.pump(const Duration(seconds: 1));
      });

      testWidgets(
        'are not made by the older one also in the frame in which the '
        'other comes',
        (tester) async {
          final key = GlobalKey();
          Widget page(List<Widget> views) => Directionality(
            textDirection: .ltr,
            child: DefaultTextStyle(
              // The builder of the older one is asked again for it.
              style: TextStyle(fontSize: 10.0 + views.length),
              child: Column(children: views),
            ),
          );
          addTearDown(() => tester.pumpWidget(const SizedBox()));
          await tester.pumpWidget(page([view('1', key: key)]));
          built.clear();
          await tester.pumpWidget(
            page([
              Row(
                children: [Expanded(child: view('1', key: key))],
              ),
              view('2'),
            ]),
          );
          await tester.pumpAndSettle();
          expect(built, ['2 a', '2 b']);
          expect(find.byType(_Field), findsNWidgets(2));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('are reported when their builder opens another text', (
        tester,
      ) async {
        final errors = expectReportedErrors();
        final other = createText('other\ntext');
        late EditorView left;
        await show(tester, [
          CodeEditorView(
            editor: editor,
            zoneBuilder: (context, _) {
              left = context
                  .findAncestorWidgetOfExactType<EditorViewport>()!
                  .view;
              editor.setText(other);
              return const SizedBox();
            },
          ),
        ]);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(errors, isNotEmpty);
        expect(editor.text, other);
        final view = tester
            .widget<EditorViewport>(find.byType(EditorViewport))
            .view;
        expect((view.isLeft, view.isShown), (false, true));
        expect((left.isLeft, left.onNeedsRender), (true, null));
      });

      testWidgets('leave the focus to the text beside them', (tester) async {
        final text = FocusNode();
        final before = FocusNode();
        addTearDown(text.dispose);
        addTearDown(before.dispose);
        final second = ValueNotifier<Widget>(const SizedBox());
        addTearDown(second.dispose);
        Widget first() => Stack(
          key: const ValueKey('first'),
          children: [
            Focus(focusNode: before, child: const SizedBox()),
            view('1', focusNode: text),
          ],
        );
        for (final change in <Future<void> Function()>[
          () async => second.value = view('2'),
          () => show(tester, [first(), view('2')]),
          () async => editor.setText(createText('other')),
          () async => editor.setText(null),
        ]) {
          second.value = const SizedBox();
          await show(tester, [
            first(),
            // The first one is not built again for it.
            ValueListenableBuilder(
              valueListenable: second,
              builder: (_, value, _) => value,
            ),
          ]);
          before.requestFocus();
          await tester.pump();
          if (editor.zones.isEmpty) {
            editor.zones.changeZones(
              (change) =>
                  change.add(ViewZone(afterLineNumber: 1, content: 'a')),
            );
            await tester.pump();
          }
          tester
              .state<_FieldState>(find.byType(_Field).first)
              .node
              .requestFocus();
          await tester.pump();
          expect(text.hasPrimaryFocus, isFalse);
          expect(editor.hasTextFocus, isFalse);
          expect(editor.hasWidgetFocus, isTrue);
          await change();
          await tester.pumpAndSettle();
          expect(text.hasPrimaryFocus, isTrue);
        }
      });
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
      expect(
        tester
            .widget<ColoredBox>(
              find.descendant(
                of: find.byType(CodeEditorView).first,
                matching: find.byType(ColoredBox),
              ),
            )
            .color,
        themes.colorTheme.getColor(kEditorBackground)!.toUi(),
      );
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
        for (final isAfter in [true, false]) {
          final editor = create('one');
          final first = sized(editor, 400, key: GlobalKey());
          await show(tester, [first]);
          final left = viewsIn(tester).single!;
          var changes = 0;
          editor.onDidChangeOptions.listen((_) => changes++);
          final moved = Row(children: [Expanded(child: first)]);
          final second = sized(editor, 300);
          await show(tester, isAfter ? [moved, second] : [second, moved]);
          final views = viewsIn(tester);
          expect(views, isAfter ? [isNull, isNotNull] : [isNotNull, isNull]);
          expect(views.nonNulls.single.isShown, isTrue);
          expect(left.isShown, isFalse);
          expect(editor.getOption(.layoutInfo).width, 300);
          expect(changes, lessThan(3));
          await tester.pump(const Duration(seconds: 1));
        }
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
      expect(left.isShown, isFalse);
      editor.updateOptions(
        EditorOptions.fromJson(const {'mouseStyle': 'copy'}),
      );
      await tester.pump();
      expect(viewsIn(tester).last!.mouseStyle.value, MouseStyle.copy);
      expect(left.mouseStyle.value, MouseStyle.text);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('one that takes another editor gives it back', (tester) async {
      final (editor, other) = (create('one'), create('two'));
      final first = sized(editor, 400, key: const ValueKey(1));
      await show(tester, [first, sized(editor, 300, key: const ValueKey(2))]);
      await show(tester, [first, sized(other, 300, key: const ValueKey(2))]);
      expect(viewsIn(tester), [isNotNull, isNotNull]);
      expect(editor.getOption(.layoutInfo).width, 400);
      expect(other.getOption(.layoutInfo).width, 300);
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

  group('a screen reader', () {
    late ValueNotifier<bool> hasScreenReader;

    setUp(() {
      hasScreenReader = ValueNotifier(false);
      addTearDown(hasScreenReader.dispose);
    });

    Widget viewOfEditor(CodeEditor editor, {Key? key}) => CodeEditorView(
      key: key,
      editor: editor,
      hasScreenReader: hasScreenReader,
    );

    AccessibilitySupport supportOf(CodeEditor editor) =>
        editor.getOption(.accessibilitySupport);

    testWidgets('that comes and goes is told to the editor', (tester) async {
      final editor = create('one');
      await show(tester, [viewOfEditor(editor)]);
      expect(supportOf(editor), AccessibilitySupport.unknown);
      hasScreenReader.value = true;
      await tester.pump();
      expect(supportOf(editor), AccessibilitySupport.enabled);
      // The size of the editor stays.
      expect(editor.getOption(.layoutInfo).width, 400);
      hasScreenReader.value = false;
      await tester.pump();
      expect(supportOf(editor), AccessibilitySupport.unknown);
    });

    testWidgets('that is there already is told too', (tester) async {
      hasScreenReader.value = true;
      final editor = create('one');
      await show(tester, [viewOfEditor(editor)]);
      expect(supportOf(editor), AccessibilitySupport.enabled);
      // A second widget of the application that says something else
      final other = ValueNotifier(false);
      addTearDown(other.dispose);
      await show(tester, [
        CodeEditorView(editor: editor, hasScreenReader: other),
      ]);
      expect(supportOf(editor), AccessibilitySupport.unknown);
      hasScreenReader.value = false;
      other.value = true;
      await tester.pump();
      expect(supportOf(editor), AccessibilitySupport.enabled);
    });

    testWidgets('counts less than the option', (tester) async {
      hasScreenReader.value = true;
      final editor = create('one')
        ..updateOptions(EditorOptions(accessibilitySupport: .disabled));
      await show(tester, [viewOfEditor(editor)]);
      expect(supportOf(editor), AccessibilitySupport.disabled);
    });

    testWidgets('is for the widget that shows the editor', (tester) async {
      final editor = create('one');
      final newer = ValueNotifier(false);
      addTearDown(newer.dispose);
      const key = ValueKey(1);
      await show(tester, [viewOfEditor(editor, key: key)]);
      await show(tester, [
        viewOfEditor(editor, key: key),
        CodeEditorView(
          key: const ValueKey(2),
          editor: editor,
          hasScreenReader: newer,
        ),
      ]);
      hasScreenReader.value = true;
      await tester.pump();
      expect(supportOf(editor), AccessibilitySupport.unknown);
      await show(tester, [viewOfEditor(editor, key: key)]);
      expect(supportOf(editor), AccessibilitySupport.enabled);
    });

    testWidgets('can come after the editor has gone', (tester) async {
      final editor = CodeEditor(services, text: createText('one'));
      await show(tester, [viewOfEditor(editor)]);
      hasScreenReader.value = true;
      editor.dispose();
      await tester.pumpWidget(const SizedBox());
      hasScreenReader.value = false;
    });

    testWidgets('finds another text in the same field', (tester) async {
      final editor = create('one');
      await show(tester, [viewOfEditor(editor)]);
      final field = find.semantics.byPredicate(
        (node) => node.flagsCollection.isTextField,
      );
      String value() => field.evaluate().single.value;
      await tester.tapAt(placeOf(tester, editor, const Position(1, 1)));
      await tester.pump(kDoubleTapTimeout);
      expect(value(), isEmpty);
      hasScreenReader.value = true;
      await tester.pump();
      expect(value(), 'one');
      final id = field.evaluate().single.id;
      editor.setText(createText('next'));
      await tester.pump();
      expect(value(), 'next');
      expect(field.evaluate().single.id, id);
      hasScreenReader.value = false;
      await tester.pump();
      expect(value(), isEmpty);
    });

    testWidgets('is looked for when the text gets the focus', (tester) async {
      final reader = _CountingScreenReader();
      addTearDown(reader.dispose);
      final editor = create('one');
      await show(tester, [
        CodeEditorView(editor: editor, hasScreenReader: reader),
      ]);
      final before = reader.count;
      await tester.tapAt(placeOf(tester, editor, const Position(1, 1)));
      await tester.pump(kDoubleTapTimeout);
      expect(editor.hasTextFocus, isTrue);
      expect(reader.count, before + 1);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('two editors show one text with its brackets', (tester) async {
    final text = createText('fn(a, [b]) { c }\n' * 5);
    // Scrollbars fade by the clock of the machine, which does not go on with the test.
    final hidden = EditorOptions.fromJson(const {
      'scrollbar': {'vertical': 'hidden', 'horizontal': 'hidden'},
    });
    final editors = [
      for (var i = 0; i < 2; i++)
        create(null)
          ..updateOptions(hidden)
          ..setText(text),
    ];
    // The first picture of one finds the colors of the brackets for both.
    await show(tester, [
      for (final editor in editors) CodeEditorView(editor: editor),
    ]);
    expect(tester.takeException(), isNull);
    editors.first.type('(');
    await tester.pump();
    expect(tester.takeException(), isNull);
    for (final viewport in tester.widgetList<EditorViewport>(
      find.byType(EditorViewport),
    )) {
      expect(viewport.view.needsRender, isFalse);
    }
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the size of one editor can scroll another one', (tester) async {
    final text = createText(List.filled(100, 'one').join('\n'));
    final (a, b) = (create(null)..setText(text), create(null)..setText(text));
    List<Widget> views(double width) => [
      CodeEditorView(editor: a),
      Align(
        alignment: .topLeft,
        child: SizedBox(
          width: width,
          child: CodeEditorView(editor: b),
        ),
      ),
    ];
    await show(tester, views(400));
    // While Flutter lays out, and has laid out the first one.
    var line = 0;
    b.onDidChangeOptions.listen((_) => a.scrollTo(top: 24.0 * line));
    for (final (width, next) in [(300.0, 50), (350.0, 20)]) {
      line = next;
      await show(tester, views(width));
      expect(tester.takeException(), isNull);
      final view = tester
          .widget<EditorViewport>(find.byType(EditorViewport).first)
          .view;
      expect(view.needsRender, isFalse);
      expect(view.lines.getLineText(line + 2), isNotNull);
    }
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a larger editor marks more places at once', (tester) async {
    final text = createText(List.filled(5000, 'one').join('\n'));
    final (a, b) = (create(null)..setText(text), create(null)..setText(text));
    Future<void> showWith(double height) => show(tester, [
      for (final editor in [a, b])
        Align(
          alignment: .topLeft,
          child: SizedBox(
            height: height,
            child: CodeEditorView(editor: editor),
          ),
        ),
    ]);
    List<int> marks(CodeEditor editor) => [
      for (final ModelDecoration(:options, :range) in text.getAllDecorations(
        ownerId: editor.id,
      ))
        if (options.className == 'selectionHighlight') range.startLineNumber,
    ]..sort();

    await showWith(48);
    for (final editor in [a, b]) {
      editor.selection = const Selection(1, 1, 1, 4);
      expect(marks(editor).last, 999);
      editor.scrollTo(top: 24.0 * 996);
      expect(marks(editor).last, 999);
    }
    await tester.pump();
    await showWith(200);
    expect(tester.takeException(), isNull);
    for (final editor in [a, b]) {
      expect(marks(editor).last, greaterThan(1006));
    }
    for (final viewport in tester.widgetList<EditorViewport>(
      find.byType(EditorViewport),
    )) {
      expect(viewport.view.needsRender, isFalse);
    }
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('who hears of its size can close the text', (tester) async {
    final errors = expectReportedErrors();
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    for (final next in [createText('next'), null]) {
      final editor = create('one');
      Future<void> showWith(double width) => tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Align(
            alignment: .topLeft,
            child: SizedBox(
              key: ValueKey(next),
              width: width,
              height: 240,
              child: CodeEditorView(editor: editor),
            ),
          ),
        ),
      );
      await showWith(400);
      final view = viewOf(tester);
      final listener = editor.onDidChangeOptions.listen((_) {
        editor.text.dispose();
        editor.setText(next);
      });
      await showWith(300);
      listener.dispose();
      expect(view.onNeedsRender, isNull);
      await tester.pump(const Duration(seconds: 1));
      expect(view, isDisposed());
      expect(tester.takeException(), isNull);
      expect(errors, isEmpty);
      expect(
        find.byType(EditorViewport),
        next == null ? findsNothing : findsOneWidget,
      );
    }
  });

  testWidgets('its text can be gone when a picture is done', (tester) async {
    final editor = create('one');
    await show(tester, [CodeEditorView(editor: editor, autofocus: true)]);
    tester.binding.addPostFrameCallback((_) => editor.text.dispose());
    editor.type('x');
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(EditorViewport), findsNothing);
  });

  testWidgets('disposes of each view that it has made', (tester) async {
    final (a, b) = (create('first'), create('second'));
    await show(tester, [CodeEditorView(editor: a)]);
    final views = [viewOf(tester)];
    await show(tester, [CodeEditorView(editor: b)]);
    expect(views.single, isDisposed());
    views.add(viewOf(tester));
    b.setText(createText('third'));
    await tester.pump();
    expect(views.last, isDisposed());
    views.add(viewOf(tester));
    expect(views.last, isNot(isDisposed()));
    // Both go at once.
    b.setText(createText('fourth'));
    await tester.pumpWidget(const SizedBox());
    expect(views, everyElement(isDisposed()));
  });

  testWidgets('keeps a view that is left after its build until the next', (
    tester,
  ) async {
    final editor = create('first');
    ITextModel? next;
    Widget build() => Column(
      children: [
        SizedBox(height: 100, child: CodeEditorView(editor: editor)),
        Builder(
          key: UniqueKey(),
          builder: (_) {
            if (next case final text?) {
              next = null;
              editor.setText(text);
            }
            return const SizedBox();
          },
        ),
      ],
    );
    await show(tester, [build()]);
    editor.setText(createText('second'));
    next = createText('third');
    await tester.pumpWidget(
      Directionality(textDirection: .ltr, child: build()),
    );
    final view = viewOf(tester);
    expect(tester.takeException(), isNull);
    expect(view, isNot(isDisposed()));
    await tester.pump();
    expect(view, isDisposed());
    expect(viewOf(tester), isNot(isDisposed()));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('its text can change while Flutter builds outside of a frame', (
    tester,
  ) async {
    final editor = create('one');
    late StateSetter setState;
    ITextModel? next;
    await show(tester, [
      CodeEditorView(editor: editor),
      StatefulBuilder(
        builder: (_, setStateOfThis) {
          setState = setStateOfThis;
          if (next case final text?) {
            editor.setText(text);
          }
          return const SizedBox();
        },
      ),
    ]);
    setState(() => next = createText('two'));
    // As the first build of `runApp`
    tester.binding.buildOwner!.buildScope(tester.binding.rootElement!);
    expect(tester.takeException(), isNull);
    // The next frame has it.
    await tester.pump();
    expect(find.byType(EditorViewport), findsOneWidget);
    expect(viewOf(tester).isShown, isTrue);
    await tester.pump(const Duration(seconds: 1));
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

  Future<TestPicture> pictureOf(
    WidgetTester tester,
    CodeEditorView view,
  ) async {
    final key = GlobalKey();
    await show(tester, [RepaintBoundary(key: key, child: view)]);
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    return (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData();
      image.dispose();
      return TestPicture(400, 240, bytes!);
    }))!;
  }

  testWidgets('shows a frame around the brackets at the cursor', (
    tester,
  ) async {
    const red = Color(0xffff0000);
    const green = Color(0xff00ff00);
    const blue = Color(0xff0000ff);
    final before = themes.colorTheme;
    addTearDown(() => themes.setTheme(before));
    void setTheme(String border) => themes.setTheme(
      TestColorTheme({
        'editorBracketMatch.border': border,
        'editorBracketMatch.background': '#0000ff',
      }),
    );
    setTheme('#ff0000');
    final editor = create('( )\n')..position = const Position(1, 1);
    final view = CodeEditorView(editor: editor, autofocus: true);
    Future<List<Color>> columnsOf(int y) async {
      final picture = await pictureOf(tester, view);
      final left = editor.getOption(.layoutInfo).contentLeft;
      return [
        for (final x in const [0, 1, 10, 11, 12, 23, 24, 35, 36])
          picture.colorAt(left + x, y),
      ];
    }

    await show(tester, [view]);
    await tester.pump(const Duration(milliseconds: 50));
    // One pixel inside of each bracket, and nothing behind what is between them.
    final [first, second, tenth, eleventh, space, lastOfSpace, ...third] =
        await columnsOf(2);
    expect([first, second, tenth, eleventh], [red, blue, blue, red]);
    expect({space, lastOfSpace, third.last}, hasLength(1));
    expect(third.take(2), [red, red]);
    expect((await columnsOf(0)).take(4), everyElement(red));

    setTheme('#00ff00');
    await tester.pump();
    expect((await columnsOf(2)).take(4), [green, blue, blue, green]);
    // At rest no timer runs, or the test would end with an error.
  });

  testWidgets('shows the anchor of a selection, unless the application does', (
    tester,
  ) async {
    const blue = Color(0xff007acc);
    const red = Color(0xffff0000);
    final editor = create('ab\n')..position = const Position(1, 3);
    SelectionAnchorCommands.setSelectionAnchor.execute(editor, null);

    /// Where [color] is in the middle of the first two lines.
    Future<List<(int, int)>> placesOf(CodeEditorView view, Color color) async {
      final picture = await pictureOf(tester, view);
      return [
        for (final y in const [12, 36])
          for (var x = 0; x < 400; x++)
            if (picture.colorAt(x, y) == color) (x, y),
      ];
    }

    final left = editor.getOption(.layoutInfo).contentLeft + 2 * 12;
    expect(await placesOf(CodeEditorView(editor: editor), blue), [
      (left, 12),
      (left + 1, 12),
    ]);
    final other = CodeEditorView(
      editor: editor,
      boxStyleOfDecoration: (className) => className == 'selection-anchor'
          ? const DecorationStyle(background: red, width: 5)
          : null,
    );
    expect(await placesOf(other, red), [
      for (var x = left; x < left + 5; x++) (x, 12),
    ]);
    expect(await placesOf(other, blue), isEmpty);
  });

  testWidgets('has the keys of its services, and those of words', (
    tester,
  ) async {
    Future<Position> pressRight(List<KeyBinding> keyBindings) async {
      final own = EditorServices(
        fontMeasurements: services.fontMeasurements,
        themes: themes,
        scheduleAtNextAnimationFrame: scheduleAtNextFrame,
        clipboard: clipboard,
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

  testWidgets('hears another editor ask for the focus', (tester) async {
    final (a, b) = (create('first'), create('second'));
    await show(tester, [CodeEditorView(editor: a)]);
    await show(tester, [CodeEditorView(editor: b)]);
    a.focus();
    await tester.pump();
    expect(b.hasTextFocus, isFalse);
    b.focus();
    await tester.pump();
    expect(b.hasTextFocus, isTrue);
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
