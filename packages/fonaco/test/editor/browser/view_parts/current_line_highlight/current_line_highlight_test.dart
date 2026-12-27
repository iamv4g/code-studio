@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/current_line_highlight/current_line_highlight.dart';

import '../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kActive = Color(0xFF0000FF);
const _kInactive = Color(0xFF00FF00);
const _kBorder = Color(0xFFFF0000);
const _kNothing = Color(0x00000000);

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  late CurrentLineHighlight highlight;

  void create(
    String text, {
    EditorOptions? options,
    EditorColorScheme type = .dark,
    Map<String, String> colors = const {
      'editor.lineHighlightBackground': '#0000ff',
      'editor.inactiveLineHighlightBackground': '#00ff00',
      'editor.lineHighlightBorder': '#ff0000',
    },
    double pixelRatio = 2,
  }) {
    editor = TestEditor(
      text,
      options: options,
      pixelRatio: pixelRatio,
      hasOnlyLines: true,
    );
    highlight = CurrentLineHighlight(editor.context);
    editor.context.theme.value = DefaultColorTheme(colorRegistry, type, colors);
    final (ownHighlight, ownEditor) = (highlight, editor);
    addTearDown(() {
      ownHighlight.dispose();
      ownEditor.dispose();
    });
  }

  Future<TestPicture> draw() {
    editor.prepare();
    editor.prepareParts([highlight]);
    return editor.drawPart(highlight);
  }

  /// The colors in the middle of the first [count] lines.
  Future<List<Color>> colors(int count) async {
    final picture = await draw();
    return [for (var i = 0; i < count; i++) picture.colorAt(200, i * 24 + 12)];
  }

  /// Whether it wants to be painted since the last time.
  bool hasChanged() {
    final result = highlight.shouldRender;
    editor
      ..prepare()
      ..prepareParts([highlight]);
    return result;
  }

  void select(List<Selection> selections) =>
      editor.viewModel.setSelections('test', selections);

  group('CurrentLineHighlight', () {
    test('keeps nothing of a long line that is not in view', () {
      create('a\n${'x' * 20000}\nb', options: EditorOptions(wordWrap: .on));
      expect(editor.viewModel.lineCount, greaterThan(500));
      select(const [Selection(1, 1, 1, 1), Selection(2, 1, 2, 1)]);
      for (final scrollTop in const [0.0, 200.0 * 24]) {
        editor.layout.setScrollPosition(.immediate, scrollTop: scrollTop);
        editor
          ..prepare()
          ..prepareParts([highlight]);
        final first = scrollTop ~/ 24 + 1;
        expect(
          highlight.lines.keys,
          unorderedEquals([for (var i = 0; i < 10; i++) first + i]),
        );
      }
    });

    test('is on all parts of a line that is wrapped again', () async {
      create('${'x' * 40}\na', options: EditorOptions(wordWrap: .on));
      await colors(1);
      expect(highlight.lines, {1: true, 2: false});
      editor.model.applyEdits([
        SingleEditOperation(range: const Range(1, 41, 1, 41), text: 'x' * 30),
      ]);
      await colors(1);
      expect(editor.viewModel.lineCount, 5);
      expect(highlight.lines, {1: true, 2: false, 3: false, 4: false});
    });

    test('is on the parts of the line where the cursor is now', () async {
      create('${'x' * 40}\n${'x' * 40}', options: EditorOptions(wordWrap: .on));
      await colors(1);
      expect(highlight.lines, {1: true, 2: false});
      select(const [Selection(2, 1, 2, 1)]);
      await colors(1);
      expect(highlight.lines, {3: true, 4: false});
    });

    test('is on all parts, however short they are', () async {
      create(
        'abc',
        options: EditorOptions(wordWrap: .bounded, wordWrapColumn: 1),
      );
      expect(editor.viewModel.lineCount, 3);
      select(const [Selection(1, 4, 1, 4)]);
      await colors(1);
      expect(highlight.lines, {1: false, 2: false, 3: true});
    });

    test('is prepared again when the lines are elsewhere', () {
      create('a\nb\nc');
      hasChanged();
      for (final (event, expected) in const [
        (ViewFlushedEvent(), true),
        (ViewLinesInsertedEvent(fromLineNumber: 1, toLineNumber: 1), true),
        (ViewLinesDeletedEvent(fromLineNumber: 1, toLineNumber: 1), true),
        (ViewZonesChangedEvent(), true),
        (ViewLinesChangedEvent(fromLineNumber: 1, count: 1), false),
        (
          ViewDecorationsChangedEvent(
            affectsMinimap: false,
            affectsOverviewRuler: false,
            affectsGlyphMargin: false,
            affectsLineNumber: false,
          ),
          false,
        ),
      ]) {
        highlight.handleEvents([event]);
        expect(hasChanged(), expected, reason: '$event');
      }
      editor.configuration.updateOptions(EditorOptions(folding: false));
      expect(hasChanged(), isTrue);
      editor.layout.setScrollPosition(.immediate, scrollTop: 10);
      expect(hasChanged(), isTrue);
    });

    test('is on each line with a cursor', () async {
      create('a\nb\nc\nd');
      expect(await colors(4), [_kInactive, _kNothing, _kNothing, _kNothing]);
      select(const [Selection(2, 1, 2, 1), Selection(4, 2, 4, 2)]);
      expect(await colors(4), [_kNothing, _kInactive, _kNothing, _kInactive]);
    });

    test('is gone while something is selected', () async {
      create('ab\nb');
      select(const [Selection(1, 1, 1, 2), Selection(2, 1, 2, 1)]);
      expect(await colors(2), [_kNothing, _kNothing]);
      select(const [Selection(1, 2, 1, 2), Selection(2, 1, 2, 1)]);
      expect(await colors(2), [_kInactive, _kInactive]);
    });

    test('has another color with the focus', () async {
      create('a');
      hasChanged();
      editor.viewModel.hasFocus = true;
      expect(highlight.shouldRender, isTrue);
      expect(await colors(1), [_kActive]);
      editor.viewModel.hasFocus = false;
      expect(await colors(1), [_kInactive]);
    });

    test('takes the color without the focus if there is no other', () async {
      create(
        'a',
        colors: const {'editor.inactiveLineHighlightBackground': '#00ff00'},
      );
      editor.viewModel.hasFocus = true;
      expect(await colors(1), [_kInactive]);
    });

    test('is only there with the focus if the user wants that', () async {
      create('a');
      editor.viewModel.hasFocus = true;
      expect(await colors(1), [_kActive]);
      editor.configuration.updateOptions(
        EditorOptions(renderLineHighlightOnlyWhenFocus: true),
      );
      // Upstream loses it here until the editor gets the focus again.
      expect(await colors(1), [_kActive]);
      editor.viewModel.hasFocus = false;
      expect(await colors(1), [_kNothing]);
    });

    test('is behind the text only with two of the settings', () async {
      create('a');
      for (final (setting, color) in const [
        (RenderLineHighlight.none, _kNothing),
        (RenderLineHighlight.gutter, _kNothing),
        (RenderLineHighlight.line, _kInactive),
        (RenderLineHighlight.all, _kInactive),
      ]) {
        editor.configuration.updateOptions(
          EditorOptions(renderLineHighlight: setting),
        );
        expect(await colors(1), [color], reason: '$setting');
      }
    });

    test('has a border of two pixels around the line', () async {
      create('a\nb');
      select(const [Selection(2, 1, 2, 1)]);
      final picture = await draw();
      expect(
        [for (var y = 22; y < 50; y++) picture.colorAt(200, y)],
        [
          ...[_kNothing, _kNothing, _kBorder, _kBorder],
          for (var i = 0; i < 20; i++) _kInactive,
          ...[_kBorder, _kBorder, _kNothing, _kNothing],
        ],
      );
      final EditorLayoutInfo(:contentLeft) = editor.configuration.options.get(
        .layoutInfo,
      );
      expect(
        [
          for (var x = contentLeft - 1; x < contentLeft + 3; x++)
            picture.colorAt(x, 36),
        ],
        [_kNothing, _kBorder, _kBorder, _kInactive],
      );
    });

    test('has a thin border in high contrast', () async {
      create(
        'a',
        type: .highContrastDark,
        colors: const {'editor.lineHighlightBorder': '#ff0000'},
      );
      final picture = await draw();
      expect(picture.colorAt(200, 0), _kBorder);
      expect(picture.colorAt(200, 1), _kNothing);
      expect(picture.colorAt(200, 23), _kBorder);
    });

    test('has a border only if nothing else is seen or it is set', () async {
      Future<bool> hasBorder(Map<String, String> colors) async {
        create('a', colors: colors);
        return (await draw()).colorAt(200, 0) ==
            const Color.fromARGB(255, 0x28, 0x28, 0x28);
      }

      expect(await hasBorder(const {}), isTrue);
      const name = 'editor.lineHighlightBackground';
      expect(await hasBorder(const {name: '#0000ff'}), isFalse);
      expect(await hasBorder(const {name: '#0000ff00'}), isTrue);
      expect(
        await hasBorder(const {
          name: '#0000ff',
          'editor.lineHighlightBorder': '#282828',
        }),
        isTrue,
      );
    });

    test('is painted again only when it is elsewhere', () {
      create('ab\nab');
      bool isPaintedAgain() => hasChanged() && highlight.hasChanged;
      hasChanged();
      select(const [Selection(1, 2, 1, 2)]);
      expect(isPaintedAgain(), isFalse);
      select(const [Selection(2, 2, 2, 2)]);
      expect(isPaintedAgain(), isTrue);
      // A decoration that makes no line higher
      highlight.forceShouldRender();
      expect(isPaintedAgain(), isFalse);
      // Its right end
      editor.layout.maxLineWidth = 5000;
      expect(isPaintedAgain(), isTrue);
    });

    test('reaches to the end of the widest line', () async {
      create('a\n${'x' * 100}');
      editor.prepare();
      final EditorLayoutInfo(:contentLeft) = editor.configuration.options.get(
        .layoutInfo,
      );
      final right = contentLeft + editor.layout.scrollWidth;
      editor.layout.setScrollPosition(
        .immediate,
        scrollLeft: editor.layout.scrollWidth.toDouble(),
      );
      final picture = await draw();
      final end = right - editor.layout.currentScrollLeft;
      expect(picture.colorAt(end - 3, 12), _kInactive);
      expect(picture.colorAt(end - 2, 12), _kBorder);
      expect(picture.colorAt(end - 1, 12), _kBorder);
      expect(picture.colorAt(end, 12), _kNothing);
    });

    test('is on all parts of a wrapped line, with one border', () async {
      create('a\n${'x' * 60}\nb', options: EditorOptions(wordWrap: .on));
      final last = editor.viewModel.lineCount - 1;
      expect(last, greaterThan(3));
      select(const [Selection(2, 30, 2, 30)]);
      final cursor = editor.viewSelections.single.positionLineNumber;
      final picture = await draw();
      for (var i = 1; i <= last + 1; i++) {
        final top = (i - 1) * 24;
        final isPart = 1 < i && i <= last;
        expect(
          (picture.colorAt(200, top), picture.colorAt(200, top + 12)),
          (
            i == cursor
                ? _kBorder
                : isPart
                ? _kInactive
                : _kNothing,
            isPart ? _kInactive : _kNothing,
          ),
          reason: '$i',
        );
      }
    });

    test('is on other rows when the text of a wrapped line is gone', () {
      // The rows stay, as a decoration has more text than the line.
      create(
        'a\nb',
        options: EditorOptions(wordWrap: .on, renderLineHighlight: .all),
      );
      select(const [Selection(2, 1, 2, 1)]);
      final margin = CurrentLineMarginHighlight(editor.context);
      addTearDown(margin.dispose);
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(2, 1, 2, 1),
          options: ModelDecorationOptions(
            description: 'test',
            showIfCollapsed: true,
            after: InjectedTextOptions(content: 'x' * 30),
          ),
        ),
      ]);
      Map<int, bool> rows() {
        editor
          ..prepare()
          ..prepareParts([highlight, margin]);
        expect(margin.lines, highlight.lines);
        return highlight.lines;
      }

      expect(rows(), {2: true, 3: false});
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(2, 1, 2, 2), text: ''),
      ]);
      expect(editor.viewModel.lineCount, 3);
      expect(rows(), {2: true});
      expect(highlight.hasChanged, isTrue);

      // It is not painted again for a letter that leaves it where it is.
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'a'),
      ]);
      expect(rows(), {2: true});
      expect(highlight.hasChanged, isFalse);

      // Nor does it look again for one in a line of a single row.
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'a'),
      ]);
      expect((highlight.shouldRender, margin.shouldRender), (false, false));
    });

    test('scrolls with the lines', () async {
      create(List.filled(100, 'a').join('\n'));
      select(const [Selection(50, 1, 50, 1)]);
      editor.layout.setScrollPosition(.immediate, scrollTop: 48 * 24 + 10);
      final picture = await draw();
      expect(picture.colorAt(200, 13), _kNothing);
      expect(picture.colorAt(200, 14), _kBorder);
      expect(picture.colorAt(200, 37), _kBorder);
      expect(picture.colorAt(200, 38), _kNothing);
    });

    test('knows what concerns it', () {
      create('ab\nb\nc');
      hasChanged();
      expect(hasChanged(), isFalse);
      select(const [Selection(1, 2, 1, 2)]);
      expect(hasChanged(), isFalse);
      select(const [Selection(1, 2, 1, 2), Selection(1, 1, 1, 1)]);
      expect(hasChanged(), isFalse);
      select(const [Selection(2, 1, 2, 1)]);
      expect(hasChanged(), isTrue);
      select(const [Selection(2, 2, 2, 1)]);
      expect(hasChanged(), isTrue);
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(3, 1, 3, 1), text: 'x'),
      ]);
      expect(hasChanged(), isFalse);
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n'),
      ]);
      expect(hasChanged(), isTrue);
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 2, 1), text: ''),
      ]);
      expect(hasChanged(), isTrue);
      editor.model.setValue('x');
      expect(hasChanged(), isTrue);
      editor.changeTheme(.light);
      expect(hasChanged(), isTrue);
    });
  });

  group('CurrentLineMarginHighlight', () {
    late CurrentLineMarginHighlight margin;
    void createInMargin(
      String text, {
      RenderLineHighlight shown = .all,
      EditorColorScheme type = .dark,
      Map<String, String> colors = const {
        'editor.inactiveLineHighlightBackground': '#00ff00',
        'editor.lineHighlightBorder': '#ff0000',
      },
      double pixelRatio = 2,
    }) {
      create(
        text,
        options: EditorOptions(renderLineHighlight: shown),
        type: type,
        colors: colors,
        pixelRatio: pixelRatio,
      );
      final own = margin = CurrentLineMarginHighlight(editor.context);
      addTearDown(own.dispose);
    }

    Future<TestPicture> drawMargin({double scale = 1}) {
      editor.prepare();
      editor.prepareParts([margin]);
      return editor.drawPart(margin, scale: scale);
    }

    int right() => editor.configuration.options.get(.layoutInfo).contentLeft;

    /// The colors at the start, in the middle and at the end of a row.
    Future<List<Color>> row(int y) async {
      final picture = await drawMargin();
      return [
        for (final x in [0, 1, 2, right() ~/ 2, right() - 1, right()])
          picture.colorAt(x, y),
      ];
    }

    test('has no border at the text, where the line goes on', () async {
      createInMargin('a\nb');
      expect(await row(12), [
        ...[_kBorder, _kBorder, _kInactive, _kInactive, _kInactive, _kNothing],
      ]);
      for (final y in const [0, 1, 22, 23]) {
        expect(await row(y), [for (var i = 0; i < 5; i++) _kBorder, _kNothing]);
      }
      expect(await row(24), List.filled(6, _kNothing));
    });

    test('has a border around it when it is only there', () async {
      createInMargin('a', shown: .gutter);
      expect(await row(12), [
        ...[_kBorder, _kBorder, _kInactive, _kInactive, _kBorder, _kNothing],
      ]);
      // Behind the text there is nothing while something is selected.
      createInMargin('ab');
      select(const [Selection(1, 1, 1, 2)]);
      expect((await row(12))[4], _kBorder);
      select(const [Selection(1, 1, 1, 1)]);
      expect((await row(12))[4], _kInactive);
      expect(margin.hasChanged, isTrue);
    });

    test('is there with two of the settings', () async {
      for (final (shown, color) in const [
        (RenderLineHighlight.none, _kNothing),
        (RenderLineHighlight.line, _kNothing),
        (RenderLineHighlight.gutter, _kInactive),
        (RenderLineHighlight.all, _kInactive),
      ]) {
        createInMargin('a', shown: shown);
        expect((await row(12))[3], color, reason: '$shown');
      }
      // Without a line in the margin its border is no matter.
      createInMargin('ab', shown: .line);
      await drawMargin();
      select(const [Selection(1, 1, 1, 2)]);
      await drawMargin();
      expect(margin.hasChanged, isFalse);
    });

    test('has no border with the focus if the line has a color', () async {
      const colors = {
        'editor.lineHighlightBackground': '#0000ff',
        'editor.inactiveLineHighlightBackground': '#00ff00',
        'editor.lineHighlightBorder': '#ff0000',
      };
      createInMargin('a', colors: colors);
      expect((await row(12)).take(3), [_kBorder, _kBorder, _kInactive]);
      editor.viewModel.hasFocus = true;
      expect((await row(12)).take(3), [_kActive, _kActive, _kActive]);
      createInMargin(
        'a',
        colors: const {'editor.lineHighlightBorder': '#ff0000'},
      );
      editor.viewModel.hasFocus = true;
      expect((await row(12)).take(3), [_kBorder, _kBorder, _kNothing]);
    });

    test('is only there with the focus if the user wants that', () async {
      createInMargin('a');
      editor.configuration.updateOptions(
        EditorOptions(renderLineHighlightOnlyWhenFocus: true),
      );
      expect((await row(12))[3], _kNothing);
      editor.viewModel.hasFocus = true;
      expect((await row(12)).first, _kBorder);
    });

    test('has a border that shines through as one', () async {
      createInMargin(
        'a',
        shown: .gutter,
        colors: const {'editor.lineHighlightBorder': '#ff000080'},
      );
      for (final (part, left) in [(margin, 0), (highlight, right())]) {
        editor.configuration.updateOptions(
          EditorOptions(renderLineHighlight: part == margin ? .gutter : .line),
        );
        editor
          ..prepare()
          ..prepareParts([part]);
        final picture = await editor.drawPart(part);
        final side = picture.colorAt(left, 12);
        expect(side.a, closeTo(0.5, 0.01));
        expect(picture.colorAt(left, 0), side);
        expect(picture.colorAt(left + 30, 0), side);
        expect(picture.colorAt(left + 1, 23), side);
      }
    });

    test('does not go to the side with the text', () async {
      createInMargin('x' * 100);
      final before = await row(12);
      margin.onDidRender();
      editor.layout.setScrollPosition(.immediate, scrollLeft: 50);
      expect(margin.shouldRender, isFalse);
      editor.layout.maxLineWidth = 5000;
      expect(margin.shouldRender, isFalse);
      expect(await row(12), before);
    });

    test('has sharp borders on each screen', () async {
      for (final pixelRatio in const [1.0, 1.25, 1.5, 1.75, 2.0]) {
        for (final type in const <EditorColorScheme>[
          .dark,
          .highContrastDark,
        ]) {
          createInMargin('a', shown: .all, type: type, pixelRatio: pixelRatio);
          final width = ((type == .dark ? 2 : 1) * pixelRatio).floor();
          for (final (part, x) in [(margin, 40), (highlight, 300)]) {
            editor
              ..prepare()
              ..prepareParts([part]);
            final picture = await editor.drawPart(part, scale: pixelRatio);
            final column = [
              for (var y = 0; y < picture.height; y++)
                picture.colorAt((x * pixelRatio).round(), y),
            ];
            final end = column.indexOf(_kNothing);
            expect(end, (24 * pixelRatio).round());
            expect(column.sublist(0, end), [
              for (var i = 0; i < end; i++)
                i < width || i >= end - width ? _kBorder : _kInactive,
            ], reason: '$pixelRatio $type');
          }
        }
      }
    });
  });
}
