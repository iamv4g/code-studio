// Upstream: src/vs/editor/test/browser/view/wordWrapIndicator.test.ts
@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view/rendering_context.dart';
import 'package:fonaco/src/editor/browser/view_parts/word_wrap_indicator/word_wrap_indicator.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';
import '../../../../support/text_canvas.dart';

/// The width of a character and the height of a line in [TestEditor].
const _kCell = 12.0;
const _kLineHeight = 24;

const _kWrappedText = 'aaaaa bbbbb ccccc\nshort\nddddd eeeee';

/// The lines of the view of [_kWrappedText] that go on in the next one, wrapped at 6.
const _kWrapped = {1, 2, 5};

/// A viewport that knows which lines go on, and refuses all else.
class _BareViewport(final ViewportData _viewport) implements ViewportData {
  @override
  int get startLineNumber => _viewport.startLineNumber;

  @override
  int get endLineNumber => _viewport.endLineNumber;

  @override
  bool getViewLineContinuesWithWrappedLine(int lineNumber) =>
      _viewport.getViewLineContinuesWithWrappedLine(lineNumber);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      fail('asked for ${invocation.memberName}');
}

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  var paints = 0;

  void create(
    String text,
    EditorOptions options, {
    double width = 400,
    double height = 240,
  }) {
    final own = editor = TestEditor(
      text,
      width: width,
      height: height,
      options: EditorOptions(
        folding: false,
        glyphMargin: false,
        lineNumbers: .off,
        minimap: const EditorMinimapOptions(enabled: false),
      ).updatedWith(options),
    );
    addTearDown(own.dispose);
    own.view.backgroundLayer.addListener(() => paints++);
  }

  /// Wraps at [column].
  EditorOptions wrapping({int column = 6, bool? hasSigns = true}) =>
      EditorOptions(
        wordWrap: .wordWrapColumn,
        wordWrapColumn: column,
        wordWrapIndicator: hasSigns,
      );

  void setOptions(EditorOptions options) =>
      editor.configuration.updateOptions(options);

  WordWrapIndicatorOverlay overlay() => editor.view.wordWrapIndicator;

  /// Renders a frame. Gives the lines with a sign, after a look at whether each is
  /// painted at [column] in the middle of its line.
  Set<int> draw({int column = 6}) {
    editor.view.render();
    final canvas = TextCanvas();
    overlay().paint(canvas, editor.size);
    final lines = overlay().lines;
    final ViewLayout(:currentScrollLeft, :currentScrollTop) = editor.layout;
    final EditorLayoutInfo(:contentLeft) = editor.configuration.options.get(
      .layoutInfo,
    );
    final expected = TextCanvas();
    for (final line in lines) {
      overlay().texts.keys.single.paint(
        expected,
        Offset(
          contentLeft + column * _kCell - currentScrollLeft,
          (editor.layout.getVerticalOffsetForLineNumber(line) -
                  currentScrollTop)
              .toDouble(),
        ),
        lineHeight: editor.layout.getLineHeightForLineNumber(line).toDouble(),
      );
    }
    expect(canvas.paragraphs, expected.paragraphs);
    if (lines.isNotEmpty) {
      expect(overlay().texts.values, ['\u21A9']);
    }
    return lines;
  }

  /// Whether the lines were looked for again in a frame after [change].
  bool searchesAfter(void Function() change) {
    editor.view.render();
    final before = overlay().searchCount;
    change();
    editor.view.render();
    return overlay().searchCount != before;
  }

  /// Which events let the overlay ask for a frame, after it was painted.
  Map<String, bool> requests() {
    editor.view.render();
    ScrollEvent scroll({double down = 0, double right = 0}) {
      ScrollState at(double top, double left) => ScrollState(
        forceIntegerValues: true,
        width: 100,
        scrollWidth: 1000,
        scrollLeft: left,
        height: 100,
        scrollHeight: 1000,
        scrollTop: top,
      );
      return ScrollEvent(
        oldState: at(0, 0),
        state: at(down, right),
        inSmoothScrolling: false,
      );
    }

    return {
      for (final MapEntry(:key, value: event) in <String, ViewEvent>{
        'decorations': const ViewDecorationsChangedEvent.all(),
        'flushed': const ViewFlushedEvent(),
        'mapping': const ViewLineMappingChangedEvent(),
        'changed': const ViewLinesChangedEvent(fromLineNumber: 1, count: 1),
        'deleted': const ViewLinesDeletedEvent(
          fromLineNumber: 1,
          toLineNumber: 1,
        ),
        'inserted': const ViewLinesInsertedEvent(
          fromLineNumber: 1,
          toLineNumber: 1,
        ),
        'tokens': const ViewTokensChangedEvent([
          (fromLineNumber: 1, toLineNumber: 6),
        ]),
        'zones': const ViewZonesChangedEvent(),
        'down': ViewScrollChangedEvent(scroll(down: 1)),
        'right': ViewScrollChangedEvent(scroll(right: 1)),
      }.entries)
        key: overlay().handleEvent(event),
    };
  }

  group('WordWrapIndicatorOverlay', () {
    test('renders an indicator for every soft wrapped view line', () {
      create(_kWrappedText, wrapping());
      expect(draw(), _kWrapped);
    });

    test('does not construct line rendering data to find wrapped lines', () {
      create(_kWrappedText, wrapping());
      editor.view.render();
      overlay().prepareRender(
        RenderingContext(
          editor.layout,
          _BareViewport(editor.viewport),
          editor.view.lines,
        ),
      );
      expect(overlay().lines, _kWrapped);
    });

    test('renders nothing when the indicator is disabled', () {
      create(_kWrappedText, wrapping(hasSigns: false));
      expect(draw(), isEmpty);
    });

    test('renders nothing when the setting is left at its default', () {
      create(_kWrappedText, wrapping(hasSigns: null));
      expect(draw(), isEmpty);
    });

    test('renders nothing when word wrap is off', () {
      create(
        _kWrappedText,
        EditorOptions(wordWrap: .off, wordWrapIndicator: true),
      );
      expect(draw(), isEmpty);
    });

    test('renders nothing for the last view line of the model', () {
      create('aaa', wrapping());
      expect(draw(), isEmpty);
    });

    test('positions the indicator at the wrapping column', () {
      create('aaa bb cccc', wrapping(column: 5));
      expect(draw(column: 5), {1, 2});
      expect(overlay().left, 5 * _kCell);
    });

    test('renders an indicator when a word is broken mid token', () {
      create('aaaaaaaaaa', wrapping(column: 5));
      expect(draw(column: 5), {1});
    });

    test(
      'keeps the indicator at the wrapping column while horizontally scrolled',
      () {
        create(_kWrappedText, wrapping(), width: 60);
        editor.view.render();
        editor.layout
          ..maxLineWidth = 200
          ..setScrollPosition(.immediate, scrollLeft: 20);
        expect(draw(), _kWrapped);
        expect(editor.layout.currentScrollLeft, 20);
      },
    );

    test('keeps the indicator past a fixed wrapping column wider than the viewport', () {
      create('a' * 24, wrapping(column: 12), width: 100);
      expect(draw(column: 12), {1});
      editor.layout
        ..maxLineWidth = 200
        ..setScrollPosition(.immediate, scrollLeft: 50);
      expect(draw(column: 12), {1});
      expect(editor.layout.currentScrollLeft, 50);
    });

    test('renders only the view lines inside the viewport', () {
      create(
        List.filled(100, 'aaaaa bbbbb').join('\n'),
        wrapping(),
        height: 2 * _kLineHeight.toDouble(),
      );
      editor.layout.setScrollPosition(
        .immediate,
        scrollTop: 10.0 * _kLineHeight,
      );
      final ViewportData(:startLineNumber, :endLineNumber) = editor.viewport;
      expect(startLineNumber, greaterThan(1));
      expect(endLineNumber, lessThan(20));
      expect(draw(), {
        for (var i = startLineNumber; i <= endLineNumber; i++)
          if (i.isOdd) i,
      });
    });

    test('renders nothing before prepareRender has run', () {
      create(_kWrappedText, wrapping());
      final canvas = TextCanvas();
      overlay().paint(canvas, editor.size);
      expect(canvas.paragraphs, isEmpty);
    });

    test('sizes the indicator to the height of its view line', () {
      create(_kWrappedText, wrapping());
      editor.model.deltaDecorations(const [], [
        ModelDeltaDecoration(
          range: Range(1, 1, 1, editor.model.getLineMaxColumn(1)),
          options: ModelDecorationOptions(
            description: 'line-height',
            lineHeight: 2,
          ),
        ),
      ]);
      // It looks at the middle of each line.
      expect(draw(), _kWrapped);
      expect(editor.layout.getLineHeightForLineNumber(1), 2 * _kLineHeight);
    });

    const allEvents = {
      'decorations': true,
      'flushed': true,
      'mapping': true,
      'changed': true,
      'deleted': true,
      'inserted': true,
      'tokens': false,
      'zones': true,
      'down': true,
      // Upstream has an element that goes with the text. Here the signs are painted at
      // their new places, without another look at the lines.
      'right': true,
    };

    test('asks for a rerender on every event that can affect an indicator', () {
      create(_kWrappedText, wrapping());
      expect(requests(), allEvents);
    });

    test('asks for no rerender at all while it renders nothing', () {
      for (final options in [
        wrapping(hasSigns: false),
        EditorOptions(wordWrap: .off, wordWrapIndicator: true),
      ]) {
        create(_kWrappedText, options);
        expect(requests(), {for (final event in allEvents.keys) event: false});
      }
    });

    test('ignores token changes', () {
      create(_kWrappedText, wrapping());
      expect(requests()['tokens'], isFalse);
    });

    test('renders after being re-enabled on the same overlay', () {
      create(_kWrappedText, wrapping(hasSigns: false));
      expect(draw(), isEmpty);
      for (final hasSigns in [true, false, true]) {
        paints = 0;
        setOptions(EditorOptions(wordWrapIndicator: hasSigns));
        expect(draw(), hasSigns ? _kWrapped : isEmpty);
        expect(paints, 1);
      }
    });

    test('asks for a rerender only on configuration changes that matter', () {
      final options = wrapping().updatedWith(EditorOptions(lineNumbers: .on));
      final isOff = EditorOptions(wordWrap: .off, wordWrapIndicator: true);
      for (final (name, before, changes, expected) in [
        (
          'turned on',
          wrapping(hasSigns: false),
          [EditorOptions(wordWrapIndicator: true)],
          true,
        ),
        (
          'turned off and on',
          options,
          [
            EditorOptions(wordWrapIndicator: false),
            EditorOptions(wordWrapIndicator: true),
          ],
          true,
        ),
        ('wrapping turned on', isOff, [wrapping()], true),
        (
          'wrapping turned off and on',
          options,
          [EditorOptions(wordWrap: .off), wrapping()],
          true,
        ),
        ('column', options, [EditorOptions(wordWrapColumn: 7)], true),
        ('layout', options, [EditorOptions(lineNumbers: .off)], false),
        ('other', options, [EditorOptions(cursorBlinking: .solid)], false),
      ]) {
        create('aaaaa bbbbb', before);
        for (final change in changes) {
          editor.view.render();
          expect(overlay().shouldRender, isFalse);
          setOptions(change);
          expect(overlay().shouldRender, expected, reason: name);
        }
      }
    });
  });

  // The following tests are our own.

  test('the lines are not looked for again on the way to the side', () {
    create(_kWrappedText, wrapping(), width: 60);
    editor.view.render();
    editor.layout.maxLineWidth = 200;
    expect(
      searchesAfter(
        () => editor.layout.setScrollPosition(.immediate, scrollLeft: 20),
      ),
      isFalse,
    );
    expect(draw(), _kWrapped);
  });

  test('a letter that wraps nothing else paints nothing again', () {
    create(_kWrappedText, wrapping());
    editor.view.render();
    // It is the only part that could have changed.
    paints = 0;
    editor.model.pushEditOperations(null, [
      const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'x'),
    ], (_) => null);
    editor.view.render();
    expect(overlay().hasChanged, isFalse);
    expect(draw(), _kWrapped);
  });

  test('a line that is wrapped by a letter gets a sign', () {
    create(_kWrappedText, wrapping());
    expect(draw(), _kWrapped);
    editor.model.pushEditOperations(null, [
      const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'xx xx '),
    ], (_) => null);
    expect(draw(), {1, 2, 4, 5 + 1});
  });

  test('looks at no line without the option or without wrapping', () {
    for (final options in [
      wrapping(hasSigns: false),
      EditorOptions(wordWrap: .off, wordWrapIndicator: true),
    ]) {
      create(_kWrappedText, options);
      editor.view.render();
      editor.layout.setScrollPosition(.immediate, scrollTop: 24);
      expect(draw(), isEmpty);
      expect(overlay().searchCount, 0);
    }
  });

  test('looks at no line for the focus', () {
    create(_kWrappedText, wrapping());
    expect(
      searchesAfter(
        () => editor.viewModel.hasFocus = !editor.viewModel.hasFocus,
      ),
      isFalse,
    );
  });

  test('has a sign also in the last line in view', () {
    create('word ' * 100, wrapping());
    editor.view.render();
    expect(draw(), contains(editor.viewport.endLineNumber));
  });

  test('has the color of the theme, behind the text', () async {
    create(_kWrappedText, wrapping());
    editor.changeTheme(
      .dark,
      colors: {'editorWordWrapIndicator.foreground': '#ff0000'},
    );
    editor.view.render();
    final picture = await editor.drawLayer(editor.view.backgroundLayer);
    final EditorLayoutInfo(:contentLeft) = editor.configuration.options.get(
      .layoutInfo,
    );
    bool isRed(int x, int y) {
      final Color(:r, :g, :b) = picture.colorAt(x, y);
      return r > 0.5 && g < 0.4 && b < 0.4;
    }

    bool hasSign(int line) => [
      for (var y = (line - 1) * _kLineHeight; y < line * _kLineHeight; y++)
        for (var x = 0; x < 24; x++)
          isRed(contentLeft + (6 * _kCell).round() + x, y),
    ].contains(true);
    expect(
      [for (var i = 1; i <= 6; i++) hasSign(i)],
      [for (var i = 1; i <= 6; i++) _kWrapped.contains(i)],
    );
  });

  test('another font brings another sign', () {
    create(_kWrappedText, wrapping());
    draw();
    final before = overlay().texts.keys.single;
    setOptions(EditorOptions(fontSize: 30));
    editor.view.render();
    overlay().paint(TextCanvas(), editor.size);
    expect(overlay().texts.keys.single, isNot(same(before)));
    expect(overlay().left, 6 * 18);
  });
}
