// Upstream: src/vs/editor/test/browser/widget/codeEditorWidget.test.ts

@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/config/system_font_measurements.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/editor/browser/view.dart';
import 'package:fonaco/src/editor/browser/widget/code_editor/code_editor_view.dart';
import 'package:fonaco/src/platform/frames.dart';

import '../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import '../../../../support/probe.dart';
import '../../../../support/test_font.dart';
import '../../../../support/test_input.dart';

/// The widgets of an editor, shown by the widget that applications use.
void main() {
  setUpAll(loadTestFont);

  late EditorServices services;
  final counts = <String, int>{};
  var size = const Size(50, 30);

  setUp(() {
    counts.clear();
    size = const Size(50, 30);
    final fonts = SystemFontMeasurements();
    final themes = TestThemeService(DefaultColorTheme(colorRegistry, .dark));
    services = EditorServices(
      fontMeasurements: fonts,
      themes: themes,
      scheduleAtNextAnimationFrame: scheduleAtNextFrame,
      clipboard: TestClipboard(),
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

  CodeEditor create(String text) {
    final editor = CodeEditor(
      services,
      text: createText(text),
      options: EditorOptions(
        fontFamily: kTestFontFamily,
        fontSize: 20,
        lineHeight: 24,
      ),
    );
    addTearDown(editor.dispose);
    return editor;
  }

  Widget probe(Object? content) => Probe(
    '$content',
    counts: counts,
    child: Focus(
      child: SizedBox.fromSize(key: ValueKey(content), size: size),
    ),
  );
  Finder at(Object content) =>
      find.byKey(ValueKey<Object?>(content), skipOffstage: false);

  /// In the corner of the window, 240 pixels high. With [hasWindow] there is an
  /// [Overlay], as in each application.
  Future<void> show(
    WidgetTester tester,
    CodeEditor editor, {
    double width = 400,
    bool hasWindow = false,
  }) async {
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final child = Align(
      alignment: .topLeft,
      child: SizedBox(
        width: width,
        height: 240,
        child: CodeEditorView(
          editor: editor,
          autofocus: true,
          contentWidgetBuilder: (_, widget) => probe(widget.content),
          overlayWidgetBuilder: (_, widget) => probe(widget.content),
          glyphMarginWidgetBuilder: (_, widget) => probe(widget.content),
        ),
      ),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: hasWindow ? Overlay.wrap(child: child) : child,
      ),
    );
    await tester.pump();
  }

  ContentWidget contentWidget(
    int lineNumber, {
    Object content = 'content',
    bool keepsWidget = false,
    bool overflowsEditor = false,
  }) => ContentWidget(
    position: ContentWidgetPosition(
      Position(lineNumber, 1),
      preference: .below,
    ),
    keepsWidget: keepsWidget,
    overflowsEditor: overflowsEditor,
    content: content,
  );

  FocusNode focusOf(WidgetTester tester, Object content) =>
      Focus.of(tester.element(at(content)));

  testWidgets(
    'issue #146841: widgets do not keep the DOM of a detached view alive',
    (tester) async {
      final editor = create('line1\nline2');
      final text = editor.text;
      const all = ['content', 'overflowing', 'overlay', 'margin'];
      await show(tester, editor, hasWindow: true);
      // One without a place is not there at all, so these have one.
      editor
        ..contentWidgets.add(contentWidget(1, keepsWidget: true))
        ..contentWidgets.add(
          contentWidget(
            1,
            content: 'overflowing',
            keepsWidget: true,
            overflowsEditor: true,
          ),
        )
        ..overlayWidgets.add(
          OverlayWidget(place: const .corner(.topRight), content: 'overlay'),
        )
        ..glyphMarginWidgets.add(
          GlyphMarginWidget(lineNumber: 1, content: 'margin'),
        );
      await tester.pump();
      for (final content in all) {
        expect(at(content), findsOneWidget);
      }
      editor.setText(null);
      await tester.pump();
      for (final content in all) {
        expect(at(content), findsNothing);
        expect(counts['$content gone'], 1);
      }
      editor.setText(text);
      await tester.pump();
      for (final content in all) {
        expect(at(content), findsOneWidget);
        expect(counts['$content made'], 2);
      }
    },
  );

  testWidgets(
    'issue #271597: an overflowing content widget as wide as the window keeps clear of both window edges',
    (tester) async {
      final windowWidth =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      size = Size(windowWidth, 20);
      final editor = create('line1\nline2\nline3')
        ..updateOptions(
          EditorOptions.fromJson(const {
            'minimap': {'enabled': false},
          }),
        );
      await show(tester, editor, width: windowWidth, hasWindow: true);
      editor.contentWidgets.add(contentWidget(2, overflowsEditor: true));
      await tester.pump();
      final Rect(:left, :right) = tester.getRect(at('content'));
      expect((left, right), (15, windowWidth - 15));
    },
  );

  testWidgets('one in the margin gives the focus to the text when that is '
      'closed', (tester) async {
    final editor = create('one\ntwo');
    editor.glyphMarginWidgets.add(
      GlyphMarginWidget(lineNumber: 2, content: 'margin'),
    );
    await show(tester, editor);
    focusOf(tester, 'margin').requestFocus();
    await tester.pump();
    expect(editor.hasTextFocus, isFalse);
    editor.setText(null);
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(at('margin'), findsNothing);
    expect(editor.hasTextFocus, isTrue);
  });

  for (final (name, end) in <(String, void Function(CodeEditor editor))>[
    ('another text comes', (editor) => editor.setText(createText('other'))),
    ('its text is closed', (editor) => editor.setText(null)),
  ]) {
    testWidgets('one with the focus gives it to the text when $name', (
      tester,
    ) async {
      final editor = create('one\ntwo');
      final widget = contentWidget(2);
      editor.contentWidgets.add(widget);
      await show(tester, editor);
      focusOf(tester, 'content').requestFocus();
      await tester.pump();
      expect(editor.hasTextFocus, isFalse);
      end(editor);
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(editor.hasTextFocus, isTrue);
      editor.contentWidgets.remove(widget);
      await tester.pump();
      expect(at('content'), findsNothing);
    });
  }

  testWidgets('an editor with the focus in a widget can go', (tester) async {
    final editor = create('one\ntwo');
    editor
      ..contentWidgets.add(contentWidget(2))
      ..overlayWidgets.add(
        OverlayWidget(place: const .corner(.topRight), content: 'overlay'),
      );
    await show(tester, editor);
    focusOf(tester, 'content').requestFocus();
    await tester.pump();
    editor.dispose();
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
    expect([counts['content gone'], counts['overlay gone']], [1, 1]);
  });

  testWidgets(
    'a letter makes one line and no widget, and all rests between two '
    'blinks of the cursor',
    (tester) async {
      final system = TestSystem(tester);
      final editor = create(List.filled(100, 'one two').join('\n'))
        ..updateOptions(
          EditorOptions.fromJson(const {
            'scrollbar': {'vertical': 'hidden', 'horizontal': 'hidden'},
          }),
        )
        ..position = const Position(3, 1);
      editor
        ..contentWidgets.add(contentWidget(3))
        ..overlayWidgets.add(
          OverlayWidget(place: const .corner(.topRight), content: 'overlay'),
        );
      await show(tester, editor);
      await tester.pump(const Duration(seconds: 1));
      final view = tester
          .widget<EditorViewport>(find.byType(EditorViewport))
          .view;
      List<Object?> texts() => [
        for (var line = 1; line <= 100; line++) view.lines.getLineText(line),
      ];
      final before = texts();
      final countsBefore = {...counts};
      // The widget is at the start of the line and stays there.
      await system.type('a');
      await tester.pump();
      final after = texts();
      expect(
        [
          for (final (i, text) in after.indexed)
            if (text != null && !identical(text, before[i])) i + 1,
        ],
        [3],
      );
      expect(counts, countsBefore);

      // They only move.
      editor.scrollTo(top: 24);
      await tester.pump();
      expect(counts, countsBefore);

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
      expect(counts, countsBefore);
    },
  );

  testWidgets('of two views of one editor only the newer one shows them, with '
      'their sides', (tester) async {
    final editor = create('one\ntwo');
    final widget = contentWidget(2);
    editor
      ..contentWidgets.add(widget)
      ..overlayWidgets.add(
        OverlayWidget(place: const .corner(.topRight), content: 'overlay'),
      );
    Widget view(String name) => SizedBox(
      key: ValueKey(name),
      width: 400,
      height: 200,
      child: CodeEditorView(
        editor: editor,
        // Another one each time, so that all is built again.
        contentWidgetBuilder: (_, widget) => probe(widget.content),
        overlayWidgetBuilder: (_, widget) => probe(widget.content),
      ),
    );
    Future<void> show(List<Widget> views) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Column(children: views),
        ),
      );
      await tester.pump();
    }

    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await show([view('first')]);
    expect(widget.side, ContentWidgetSide.below);
    for (var i = 0; i < 2; i++) {
      await show([view('first'), view('second')]);
      expect(widget.side, ContentWidgetSide.below);
      for (final content in ['content', 'overlay']) {
        expect(at(content), findsOneWidget);
        expect(tester.getRect(at(content)).top, greaterThanOrEqualTo(200));
      }
    }
    final EditorView(:contentWidgetLayer, :overlayWidgetLayer) = tester
        .widget<EditorViewport>(find.byType(EditorViewport))
        .view;
    await show([]);
    expect(widget.side, isNull);
    // The view that is gone hears of nothing any more.
    editor.contentWidgets.remove(widget);
    editor.overlayWidgets.all.single.place = null;
    expect(contentWidgetLayer.haveSomeGone, isFalse);
    expect(overlayWidgetLayer.haveSomeGone, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('those that overflow go with their text, their editor and the '
      'view that shows them', (tester) async {
    Future<void> show(CodeEditor? editor) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Overlay.wrap(
            child: Align(
              alignment: .topLeft,
              child: SizedBox(
                width: 400,
                height: 240,
                child: editor == null
                    ? null
                    : CodeEditorView(
                        editor: editor,
                        contentWidgetBuilder: (_, widget) =>
                            probe(widget.content),
                        overlayWidgetBuilder: (_, widget) =>
                            probe(widget.content),
                      ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    addTearDown(() => tester.pumpWidget(const SizedBox()));
    CodeEditor createWith(String name) => create('one\ntwo')
      ..contentWidgets.add(
        contentWidget(2, content: '$name content', overflowsEditor: true),
      )
      ..overlayWidgets.add(
        OverlayWidget(
          place: const .at(left: 390, top: 10),
          content: '$name overlay',
          overflowsEditor: true,
        ),
      );
    final first = createWith('first');
    final second = createWith('second');
    void expectShown(String? name) {
      expect(tester.takeException(), isNull);
      for (final it in ['first', 'second']) {
        for (final what in ['content', 'overlay']) {
          expect(at('$it $what'), it == name ? findsOneWidget : findsNothing);
        }
      }
    }

    final plain = create('three');
    await show(plain);
    expectShown(null);
    await show(first);
    expectShown('first');
    expect(tester.getRect(at('first overlay')).left, 390);
    await show(plain);
    expectShown(null);
    // The view hears of the editor that it shows now.
    final late = contentWidget(1, content: 'late', overflowsEditor: true);
    plain.contentWidgets.add(late);
    await tester.pump();
    expect(at('late'), findsOneWidget);
    await show(first);
    expectShown('first');
    expect(at('late'), findsNothing);
    await show(second);
    expectShown('second');
    focusOf(tester, 'second overlay').requestFocus();
    await tester.pump();
    second.setText(createText('other'));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(second.hasTextFocus, isTrue);
    await show(first);
    expectShown('first');
    focusOf(tester, 'first content').requestFocus();
    await tester.pump();
    first.dispose();
    await tester.pump();
    await show(null);
    expectShown(null);
  });

  testWidgets('of two views of one editor the older one drops those that '
      'overflow', (tester) async {
    final editor = create('one\ntwo');
    editor.contentWidgets.add(contentWidget(2, overflowsEditor: true));
    final names = <String>['first'];
    final states = <String, GlobalKey>{};
    Future<void> show() async {
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Overlay.wrap(
            child: Column(
              children: [
                for (final name in names)
                  SizedBox(
                    key: ValueKey(name),
                    width: 400,
                    height: 200,
                    child: CodeEditorView(
                      editor: editor,
                      contentWidgetBuilder: (_, _) => SizedBox(
                        key: states.putIfAbsent(name, GlobalKey.new),
                        width: 50,
                        height: 30,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
    }

    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await show();
    expect(states['first']!.currentContext, isNotNull);
    names.add('second');
    await show();
    expect(states['first']!.currentContext, isNull);
    expect(states['second']!.currentContext, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('its text can be closed while something else is built', (
    tester,
  ) async {
    final editor = create('one\ntwo');
    editor.contentWidgets.add(contentWidget(1));
    var closes = false;
    Widget build() => Directionality(
      textDirection: .ltr,
      child: Column(
        children: [
          SizedBox(
            width: 400,
            height: 240,
            child: CodeEditorView(
              editor: editor,
              contentWidgetBuilder: (_, widget) => probe(widget.content),
            ),
          ),
          Builder(
            builder: (_) {
              if (closes) {
                editor.setText(null);
              }
              return const SizedBox();
            },
          ),
        ],
      ),
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pumpWidget(build());
    await tester.pump();
    focusOf(tester, 'content').requestFocus();
    await tester.pump();
    closes = true;
    await tester.pumpWidget(build());
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(at('content'), findsNothing);
  });

  testWidgets('one that is not shown any more is told of it', (tester) async {
    final editor = create('one\ntwo');
    final text = editor.text;
    final widget = contentWidget(1);
    editor.contentWidgets.add(widget);
    final told = <ContentWidgetSide?>[];
    addTearDown(widget.onDidChangeSide.listen(told.add).dispose);
    await show(tester, editor);
    expect(told, [ContentWidgetSide.below]);
    editor.setText(null);
    await tester.pump();
    expect(told, [ContentWidgetSide.below, null]);
    editor.setText(text);
    await tester.pump();
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    expect(told, [
      ContentWidgetSide.below,
      null,
      ContentWidgetSide.below,
      null,
    ]);
  });

  testWidgets('one that goes to another editor at once has its side there', (
    tester,
  ) async {
    final editors = [create('one\ntwo'), create('three\nfour')];
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Column(
          children: [
            for (final editor in editors)
              SizedBox(
                width: 400,
                height: 240,
                child: CodeEditorView(
                  editor: editor,
                  contentWidgetBuilder: (_, widget) => probe(widget.content),
                ),
              ),
          ],
        ),
      ),
    );
    final widget = contentWidget(1);
    for (final (from, to) in [(null, 0), (0, 1), (1, 0)]) {
      if (from != null) {
        editors[from].contentWidgets.remove(widget);
      }
      editors[to].contentWidgets.add(widget);
      await tester.pump();
      expect(at('content'), findsOneWidget);
      expect(widget.side, ContentWidgetSide.below);
    }
  });
}
