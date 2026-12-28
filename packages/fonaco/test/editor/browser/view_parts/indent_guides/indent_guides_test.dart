@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view/rendering_context.dart';
import 'package:fonaco/src/editor/browser/view_parts/indent_guides/indent_guides.dart';

import '../../../../../../donaco/test/base/test/common/utils.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';
import '../../../../support/text_canvas.dart';

/// How wide a character is.
const _kSpace = 12.0;
const _kLineHeight = 24.0;

/// Each color of the guides, and the letter that stands for it in the tests.
const _kColors = {
  'editorIndentGuide.background1': ('#102030', 'i'),
  'editorIndentGuide.activeBackground1': ('#203040', 'I'),
  'editorBracketPairGuide.background1': ('#304050', 'b'),
  'editorBracketPairGuide.activeBackground1': ('#405060', 'B'),
  'editorBracketPairGuide.background2': ('#506070', 'c'),
  'editorBracketPairGuide.activeBackground2': ('#607080', 'C'),
};

/// Characters are 12 pixels wide, and lines 24 high.
void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;

  /// How often the layer with the guides asked to be painted.
  var paints = 0;

  void changeColors(Map<String, String> colors) =>
      editor.changeTheme(.dark, colors: colors);

  void select(int lineNumber, [int column = 1]) =>
      editor.viewModel.setSelections('test', [
        Selection(lineNumber, column, lineNumber, column),
      ]);

  TestEditor createEditor(
    String text, {
    EditorOptions? options,
    double width = 1000,
    double pixelRatio = 2,
    bool hasBracketColors = true,
  }) {
    final own = editor = TestEditor(
      text,
      width: width,
      pixelRatio: pixelRatio,
      options: EditorOptions(
        renderLineHighlight: .none,
        scrollBeyondLastLine: false,
      ).updatedWith(options ?? EditorOptions()),
    );
    addTearDown(own.dispose);
    own.model.updateOptions(
      bracketColorizationOptions: (
        enabled: hasBracketColors,
        independentColorPoolPerBracketType: false,
      ),
    );
    changeColors({
      for (final MapEntry(:key, value: (color, _)) in _kColors.entries)
        key: color,
    });
    editor.view.backgroundLayer.addListener(() => paints++);
    editor.view.render();
    paints = 0;
    return editor;
  }

  void setGuides(EditorGuidesOptions guides) =>
      editor.configuration.updateOptions(EditorOptions(guides: guides));

  void edit(Range range, String text) => editor.model.pushEditOperations(null, [
    SingleEditOperation(range: range, text: text),
  ], (_) => null);

  /// Renders a frame, and gives each line of a guide that is painted.
  List<(Rect, Color)> draw([Map<String, String>? colors]) {
    editor.view.render();
    final canvas = SignCanvas(
      Canvas(PictureRecorder()),
      const Color(0xFF123456),
      guideColors: [
        for (final it
            in colors?.values ??
                [for (final (color, _) in _kColors.values) color])
          Color(0xFF000000 | int.parse(it.substring(1), radix: 16)),
      ],
    );
    final EditorEnvironment(:width, :height) = editor.configuration.environment;
    editor.view.backgroundLayer.paint(canvas, Size(width, height));
    final EditorLayoutInfo(:contentLeft) = editor.view.layoutInfo;
    final origin = Offset(
      contentLeft - editor.layout.currentScrollLeft.toDouble(),
      -editor.layout.currentScrollTop.toDouble(),
    );
    return [
      for (final (box, color) in canvas.guides) (box.shift(-origin), color),
    ];
  }

  String nameOf(Color color) {
    final value = (color.toARGB32() & 0xFFFFFF).toRadixString(16);
    return _kColors.values
        .firstWhere((it) => it.$1 == '#${value.padLeft(6, '0')}')
        .$2;
  }

  /// What is painted from the top to the bottom, each by its letter, its column and the
  /// lines that it goes through.
  Set<String> verticals() => {
    for (final (box, color) in draw())
      if (box.height > 1)
        '${nameOf(color)}${box.left / _kSpace} '
                '${box.top ~/ _kLineHeight + 1}-${box.bottom ~/ _kLineHeight}'
            .replaceAll('.0 ', ' '),
  };

  /// The same for those along a line, with the columns from which and to which.
  Set<String> horizontals() => {
    for (final (box, color) in draw())
      if (box.height == 1)
        '${nameOf(color)}${box.left / _kSpace}-${box.right / _kSpace} '
                '${box.top % _kLineHeight == 0 ? 'above' : 'below'} '
                '${box.top ~/ _kLineHeight + 1}'
            .replaceAll('.0', ''),
  };

  group('the guides of the indentation', () {
    test('are at each step, and one line for all lines of the text', () {
      createEditor('a\n    b\n        c\n        d\n    e\nf\ng');
      select(7);
      final guides = draw();
      expect(guides, hasLength(2));
      expect(verticals(), {'i0 2-5', 'i4 3-4'});
      expect([for (final (box, _) in guides) box.width], [1, 1]);
    });

    test('are a line of the pixels of the screen', () {
      createEditor('    b', pixelRatio: 1.5);
      final [(box, _)] = draw();
      // Of 1.5 pixels it takes one.
      expect(box.width, closeTo(1 / 1.5, 0.001));
      createEditor('    b', pixelRatio: 3);
      expect(draw().single.$1.width, closeTo(1, 0.001));
    });

    test('go through empty lines by what is around them', () {
      createEditor('    a\n\n\n        b\n\nc');
      select(6);
      expect(verticals(), {'i0 1-4', 'i4 2-4'});
    });

    test('of the lines in view change by one that is far below', () {
      createEditor('    a${'\n' * 60}b');
      expect(verticals(), {'I0 1-1'});
      edit(const Range(61, 1, 61, 1), '        ');
      expect(verticals(), {'i0 1-10', 'I4 2-10'});
    });

    test('follow an edit from elsewhere and its undo', () async {
      createEditor('    a\nb\nc');
      select(3);
      expect(verticals(), {'i0 1-1'});
      edit(const Range(2, 1, 2, 1), '        ');
      expect(verticals(), {'i0 1-2', 'i4 2-2'});
      edit(const Range(1, 1, 1, 1), 'x\n');
      expect(verticals(), {'i0 2-3', 'i4 3-3'});
      await editor.model.undo();
      expect(verticals(), {'i0 1-1'});
    });

    test('follow the size of an indentation', () {
      createEditor('        a');
      select(1);
      expect(verticals(), {'I4 1-1', 'i0 1-1'});
      editor.model.updateOptions(tabSize: 2, indentSize: const IndentSize(2));
      expect(verticals(), {'i0 1-1', 'i2 1-1', 'i4 1-1', 'I6 1-1'});
      editor.model.updateOptions(tabSize: 8, indentSize: const IndentSize(8));
      expect(verticals(), {'I0 1-1'});
    });

    test('follow that size alone when the cursor moves', () {
      // With colors the brackets tell of the new size.
      createEditor('a\n        b\n    c', hasBracketColors: false);
      select(1);
      expect(verticals(), {'i0 2-3', 'i4 2-2'});
      editor.model.updateOptions(indentSize: const IndentSize(2));
      select(3);
      expect(verticals(), {'i0 2-3', 'I2 2-3', 'i4 2-2', 'i6 2-2'});
      // Also if it changes after the cursor has moved.
      select(1);
      editor.model.updateOptions(indentSize: const IndentSize(4));
      expect(verticals(), {'i0 2-3', 'i4 2-2'});
    });

    test('are in lines with other heights and beside zones', () {
      createEditor('    a\n    b');
      select(1);
      editor.viewModel.changeWhitespace(
        (it) => it.insertWhitespace(1, ordinal: 0, height: 48, minWidth: 0),
      );
      // None goes through the zone.
      expect(
        [for (final (box, _) in draw()) (box.top, box.bottom)],
        [(0, 24), (72, 96)],
      );
    });

    test('are of the lines in view when the text scrolls and is folded', () {
      createEditor([for (var i = 0; i < 40; i++) '    a'].join('\n'));
      select(1);
      editor.layout.setScrollPosition(.immediate, scrollTop: 480);
      expect(verticals(), {'I0 21-30'});
      editor.viewModel.setHiddenAreas([const Range(2, 1, 39, 1)]);
      expect(verticals(), {'I0 1-2'});
    });

    test('move with the text to the side', () {
      createEditor('    ${'a' * 200}');
      editor.layout.setScrollPosition(.immediate, scrollLeft: 7);
      expect(draw().single.$1.left, 0);
    });

    test('end where the lines are wrapped', () {
      createEditor(
        '${' ' * 20}a b c d e f',
        options: EditorOptions(
          wordWrap: .wordWrapColumn,
          wordWrapColumn: 12,
          wrappingIndent: .same,
        ),
      );
      select(1);
      // The place of column 12 itself still has one.
      expect(
        {for (final (box, _) in draw()) box.left / _kSpace},
        {0, 4, 8, 12},
      );
      editor.configuration.updateOptions(EditorOptions(wordWrapColumn: 1));
      expect({for (final (box, _) in draw()) box.left / _kSpace}, {0});
    });
  });

  group('the active guide', () {
    const text = '    a\n    a\n        b\n        c\n    d\n    d';

    test('is that of the cursor', () {
      createEditor(text);
      select(3);
      expect(verticals(), {'i0 1-6', 'I4 3-4'});
      select(1);
      expect(verticals(), {'I0 1-6', 'i4 3-4'});
      select(4, 9);
      expect(verticals(), {'i0 1-6', 'I4 3-4'});
      // Above lines that are further in it is theirs.
      select(2);
      expect(verticals(), {'i0 1-6', 'I4 3-4'});
    });

    test('is there before the cursor has moved, too', () {
      final own = editor = TestEditor('    a');
      addTearDown(own.dispose);
      own.view.render();
      expect(own.view.indentGuides.guides[1]!.single.color.isActive, isTrue);
    });

    test('is that of the first cursor', () {
      createEditor(text);
      editor.viewModel.setSelections('test', [
        const Selection(3, 1, 3, 1),
        const Selection(1, 1, 1, 1),
      ]);
      expect(verticals(), {'i0 1-6', 'I4 3-4'});
    });

    test('can be left out', () {
      createEditor(
        text,
        options: EditorOptions(
          guides: const EditorGuidesOptions(highlightActiveIndentation: .off),
        ),
      );
      select(3);
      expect(verticals(), {'i0 1-6', 'i4 3-4'});
    });

    test('is not shown beside guides of brackets, or always', () {
      createEditor(
        '{\n    a\n    {\n        b\n    }\n}',
        options: EditorOptions(
          guides: const EditorGuidesOptions(bracketPairs: .all),
        ),
      );
      select(4, 9);
      expect(verticals(), isNot(contains(startsWith('I'))));
      createEditor(
        '{\n            a\n}',
        options: EditorOptions(
          guides: const EditorGuidesOptions(
            bracketPairs: .all,
            highlightActiveIndentation: .always,
          ),
        ),
      );
      select(2, 13);
      expect(verticals(), {'B0 2-2', 'i4 2-2', 'I8 2-2'});
    });
  });

  group('the guides of the brackets', () {
    const text = '{\n    a(\n        b\n    )\n}';

    void createWith(EditorGuidesOptions guides) =>
        createEditor(text, options: EditorOptions(guides: guides));

    test('are there only when they are wanted', () {
      createWith(const EditorGuidesOptions());
      expect(verticals().where((it) => it.startsWith(RegExp('[bB]'))), isEmpty);
      setGuides(const EditorGuidesOptions(bracketPairs: .all));
      expect(verticals(), {'b0 2-4', 'c4 3-3'});
      setGuides(
        const EditorGuidesOptions(bracketPairs: .all, indentation: false),
      );
      expect(verticals(), {'b0 2-4', 'c4 3-3'});
      setGuides(
        const EditorGuidesOptions(bracketPairs: .none, indentation: false),
      );
      expect(draw(), isEmpty);
    });

    test('are those around the cursor with active', () {
      createWith(
        const EditorGuidesOptions(bracketPairs: .active, indentation: false),
      );
      select(3, 9);
      expect(verticals(), {'C4 3-3'});
      select(5);
      expect(verticals(), {'B0 2-4'});
      // Within a line, too
      select(2, 7);
      expect(verticals(), {'C4 3-3'});
      select(2, 5);
      expect(verticals(), {'B0 2-4'});
      select(5, 2);
      expect(verticals(), isEmpty);
    });

    test('go along the line to a bracket that is further right', () {
      createWith(
        const EditorGuidesOptions(bracketPairs: .all, indentation: false),
      );
      select(3, 9);
      expect(horizontals(), {'C4-5 below 2'});
      setGuides(
        const EditorGuidesOptions(
          bracketPairs: .all,
          bracketPairsHorizontal: .none,
          indentation: false,
        ),
      );
      expect(horizontals(), isEmpty);
    });

    test('are in front of the one that they begin at', () {
      createEditor(
        '        a(\n    b\n        )',
        options: EditorOptions(
          guides: const EditorGuidesOptions(
            bracketPairs: .all,
            bracketPairsHorizontal: .all,
          ),
        ),
      );
      final painted = draw().toList();
      final along = [
        for (final it in painted)
          if (it.$1.width > it.$1.height) it,
      ];
      expect(along, hasLength(2));
      for (final it in along) {
        final corner = it.$1.topLeft + const Offset(0.5, 0.5);
        expect(painted.lastWhere((other) => other.$1.contains(corner)), it);
      }
    });

    test('begin with the text in a line that could not be drawn', () {
      final own = editor = TestEditor(
        '    a\n    (b)\n    c',
        options: EditorOptions(
          guides: const EditorGuidesOptions(
            bracketPairs: .all,
            bracketPairsHorizontal: .all,
          ),
        ),
        styleOfDecoration: (className) => throw className,
      );
      addTearDown(own.dispose);
      own.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(2, 5, 2, 6),
          options: ModelDecorationOptions(
            description: 'test',
            inlineClassName: 'fails',
          ),
        ),
      ]);
      expectReportedErrors();
      own.view.render();
      expect(
        [
          for (final (:left, :width, side: _, color: _)
              in own.view.indentGuides.guides[2]!)
            (left, width),
        ],
        [(0.0, _kSpace), (0.0, _kSpace)],
      );
    });

    test('follow a letter in the line of a bracket', () {
      createWith(
        const EditorGuidesOptions(bracketPairs: .all, indentation: false),
      );
      select(3, 9);
      draw();
      edit(const Range(2, 5, 2, 5), 'xyz');
      expect(horizontals(), {'C4-8 below 2'});
    });
  });

  group('the colors', () {
    List<String> colorsOf(Map<String, String> colors) {
      changeColors(colors);
      final found = draw(colors)
        ..sort((a, b) => a.$1.left.compareTo(b.$1.left));
      return [
        for (final (_, color) in found)
          '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16)}',
      ];
    }

    test('go around the levels that have both', () {
      createEditor('${' ' * 16}a\nb\nc');
      select(3);
      expect(
        colorsOf(const {
          'editorIndentGuide.background1': '#111111',
          'editorIndentGuide.activeBackground1': '#aaaaaa',
          'editorIndentGuide.background2': '#222222',
          'editorIndentGuide.background3': '#333333',
          'editorIndentGuide.activeBackground3': '#cccccc',
        }),
        ['#111111', '#333333', '#111111', '#333333'],
      );
    });

    test('change with the theme in the next picture', () {
      createEditor('    a\nb\nc');
      select(3);
      for (final color in ['#111111', '#222222']) {
        expect(
          colorsOf({
            'editorIndentGuide.background1': color,
            'editorIndentGuide.activeBackground1': '#aaaaaa',
          }),
          [color],
        );
      }
    });

    test('are none if the only ones cannot be seen', () {
      createEditor('    a\nb\nc');
      select(3);
      expect(
        colorsOf(const {
          'editorIndentGuide.background1': '#11111100',
          'editorIndentGuide.activeBackground1': '#aaaaaa',
        }),
        isEmpty,
      );
    });

    test(
      'of brackets come from those of the brackets, if it has no others',
      () {
        createEditor(
          '{\n    a\n}\n{\n    a\n}',
          options: EditorOptions(
            guides: const EditorGuidesOptions(
              bracketPairs: .all,
              indentation: false,
            ),
          ),
        );
        select(2);
        changeColors(const {'editorBracketHighlight.foreground1': '#ff0000'});
        final paintsOf = <int>{};
        final canvas = _Colors(paintsOf);
        editor.view.render();
        editor.view.indentGuides.paint(canvas, const Size(1000, 240));
        expect(paintsOf, {0xFFFF0000, 0x4DFF0000});
      },
    );
  });

  group('the work', () {
    test('a letter that changes no guide does not paint them', () {
      createEditor('    a\n    b');
      select(1, 6);
      draw();
      paints = 0;
      edit(const Range(1, 6, 1, 6), 'c');
      editor.view.render();
      expect(paints, 0);
      edit(const Range(1, 1, 1, 1), '    ');
      editor.view.render();
      expect(paints, 1);
    });

    test('a cursor paints them only when another one gets active', () {
      createEditor('    a\n    b\n    b\n        c');
      select(1);
      draw();
      paints = 0;
      select(1, 3);
      editor.view.render();
      select(2);
      editor.view.render();
      expect(paints, 0);
      select(4);
      editor.view.render();
      expect(paints, 1);
    });

    test('a cursor paints them when a guide gets or loses its highlight', () {
      createEditor('a\n\n\nb\n    c');
      select(1);
      expect(verticals(), {'i0 5-5'});
      paints = 0;
      select(5, 5);
      editor.view.render();
      expect(paints, 1);
      expect(verticals(), {'I0 5-5'});
      paints = 0;
      select(1);
      editor.view.render();
      expect(paints, 1);
      expect(verticals(), {'i0 5-5'});
    });

    test('a cursor paints nothing for a guide behind the wrapped lines', () {
      createEditor(
        'x\n${' ' * 20}a b c d e f',
        options: EditorOptions(
          wordWrap: .wordWrapColumn,
          wordWrapColumn: 12,
          wrappingIndent: .same,
        ),
      );
      select(1);
      draw();
      // Of five there is room for four, and the last would be the active one.
      expect(editor.view.indentGuides.guides[2], hasLength(4));
      paints = 0;
      select(2, 21);
      editor.view.render();
      select(1);
      editor.view.render();
      expect(paints, 0);
    });

    test('a cursor does not look for the guides again', () {
      createEditor('    a\n        b');
      select(1);
      editor.view.render();
      final before = editor.view.indentGuides.guides[1];
      select(2);
      editor.view.render();
      expect(editor.view.indentGuides.guides[1], same(before));
    });

    test('a cursor that blinks paints nothing', () {
      createEditor('    a', options: EditorOptions(cursorBlinking: .blink));
      editor.viewModel.hasFocus = true;
      draw();
      paints = 0;
      for (var i = 0; i < 10; i++) {
        editor
          ..nextFrame(300)
          ..view.render();
      }
      expect(paints, 0);
    });

    test('without guides nothing is painted by them', () {
      createEditor(
        '    a\n    b',
        options: EditorOptions(
          guides: const EditorGuidesOptions(indentation: false),
        ),
      );
      select(2);
      edit(const Range(1, 1, 1, 1), '    ');
      editor.view.render();
      expect(paints, 0);
      expect(editor.view.indentGuides.guides, isEmpty);
    });

    test('they are painted once more when the last one has gone', () {
      createEditor('    a');
      draw();
      paints = 0;
      edit(const Range(1, 1, 1, 5), '');
      expect(draw(), isEmpty);
      expect(paints, 1);
      edit(const Range(1, 1, 1, 1), 'x');
      editor.view.render();
      expect(paints, 1);
    });
  });

  group('what they hear of', () {
    late TestEditor alone;
    late IndentGuidesOverlay overlay;

    void createAlone(EditorGuidesOptions guides) {
      final own = alone = TestEditor(
        List.filled(100, '    {').join('\n'),
        hasOnlyLines: true,
        options: EditorOptions(guides: guides),
      );
      addTearDown(own.dispose);
      overlay = IndentGuidesOverlay(own.context);
      addTearDown(overlay.dispose);
      alone
        ..prepare()
        ..prepareParts([overlay]);
    }

    bool isHeard(ViewEvent event) {
      overlay
        ..onDidRender()
        ..handleEvents([event]);
      return overlay.shouldRender;
    }

    ViewEvent cursorAt(int lineNumber, int column) =>
        ViewCursorStateChangedEvent(
          selections: [Selection(lineNumber, column, lineNumber, column)],
          modelSelections: const [],
          reason: .notSet,
        );

    test('is what can change them or their places', () {
      for (final bracketPairs in BracketPairGuides.values) {
        createAlone(EditorGuidesOptions(bracketPairs: bracketPairs));
        for (final (event, expected) in [
          (
            const ViewDecorationsChangedEvent(
              affectsMinimap: false,
              affectsOverviewRuler: false,
              affectsGlyphMargin: false,
              affectsLineNumber: false,
            ),
            true,
          ),
          (const ViewLinesChangedEvent(fromLineNumber: 1, count: 1), true),
          (const ViewLanguageConfigurationEvent(), true),
          (const ViewZonesChangedEvent(), true),
          (const ViewFlushedEvent(), true),
          (const ViewFocusChangedEvent(isFocused: true), false),
          (const ViewTokensColorsChangedEvent(), false),
          (
            const ViewTokensChangedEvent([
              (fromLineNumber: 1, toLineNumber: 1),
            ]),
            false,
          ),
          // The guides were found for the cursor at the start.
          (cursorAt(1, 1), false),
          (cursorAt(1, 3), bracketPairs != .none),
          (cursorAt(2, 1), true),
        ]) {
          expect(isHeard(event), expected, reason: '$bracketPairs, $event');
        }
      }
    });

    test('is no cursor when none is active', () {
      createAlone(const EditorGuidesOptions(highlightActiveIndentation: .off));
      expect(isHeard(cursorAt(2, 1)), isFalse);
      expect(isHeard(cursorAt(3, 1)), isFalse);
    });
  });

  test('what is kept is what a new editor finds', () {
    final random = math.Random(3);
    const parts = [
      ...['    ', '    ', '\t', '  ', '\n', '\n', '\n    ', '\n        '],
      ...['a', 'b c', '{', '}', '(', ')', ' '],
    ];
    String text(int count) => [
      for (var i = random.nextInt(count); i > 0; i--)
        parts[random.nextInt(parts.length)],
    ].join();
    for (var run = 0; run < 60; run++) {
      final options = EditorOptions(
        guides: EditorGuidesOptions(
          bracketPairs: BracketPairGuides.values[random.nextInt(3)],
          bracketPairsHorizontal: BracketPairGuides.values[random.nextInt(3)],
          highlightActiveIndentation:
              ActiveIndentationHighlight.values[random.nextInt(3)],
        ),
        wordWrap: random.nextBool() ? .on : .off,
      );
      createEditor(text(80), width: 300, options: options);
      final own = editor;
      for (var step = 0; step < 12; step++) {
        Position place() => own.model.getPositionAt(
          random.nextInt(own.model.getValueLength() + 1),
        );
        switch (random.nextInt(5)) {
          case 0 || 1:
            edit(Range.fromPositions(place(), place()), text(4));
          case 2:
            final Position(:lineNumber, :column) = place();
            select(lineNumber, column);
          case 3:
            own.layout.setScrollPosition(
              .immediate,
              scrollTop: random.nextInt(300).toDouble(),
            );
          case _:
            final size = 2 + random.nextInt(4);
            own.model.updateOptions(
              tabSize: size,
              indentSize: IndentSize(size),
            );
        }
        own.view.render();
        final fresh = IndentGuidesOverlay(own.context)
          ..prepareRender(
            RenderingContext(own.layout, own.viewport, own.view.lines),
          );
        expect(own.view.indentGuides.guides, fresh.guides);
        fresh.dispose();
      }
    }
  });
}

class _Colors(final Set<int> found) extends TextCanvas {
  @override
  void drawRect(Rect rect, Paint paint) => found.add(paint.color.toARGB32());
}
