@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/decorations/decoration_style.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kLineHeight = 24;

const _kStyles = {
  'red': DecorationStyle(background: Color(0xFFFF0000)),
  'blue': DecorationStyle(background: Color(0xFF0000FF)),
  'framed': DecorationStyle.bordered(DecorationLine(Color(0xFFFF0000))),
};

// Upstream has no tests of its blocks.
void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  var paints = 0;

  /// As on the screen, it stays until its layer asks for another.
  TestPicture? picture;

  void create({
    ScrollbarVisibility scrollbars = .hidden,
    DecorationStyle? Function(String className)? styleOf,
  }) {
    final own = editor = TestEditor(
      List.filled(100, 'text').join('\n'),
      options: EditorOptions(
        minimap: const EditorMinimapOptions(enabled: false),
        scrollbar: EditorScrollbarOptions(
          vertical: scrollbars,
          horizontal: scrollbars,
          // The shadow lies in the same layer.
          useShadows: false,
        ),
      ),
      boxStyleOfDecoration: styleOf ?? (className) => _kStyles[className],
    );
    addTearDown(own.dispose);
    own.view.render();
    picture = null;
    own.view.scrollLayer.addListener(() {
      paints++;
      picture = null;
    });
    paints = 0;
  }

  /// Puts a block around the lines from [from] to [to].
  List<String> add(
    int from,
    int to, {
    String className = 'red',
    ({double top, double right, double bottom, double left})? padding,
    List<String> instead = const [],
  }) => editor.model.deltaDecorations(instead, [
    ModelDeltaDecoration(
      range: Range(from, 1, to, 2),
      options: ModelDecorationOptions(
        description: 'test',
        blockClassName: className,
        blockPadding: padding,
      ),
    ),
  ]);

  EditorLayoutInfo layout() => editor.configuration.options.get(.layoutInfo);

  /// The box of all pixels that have [color].
  Future<Rect?> draw([Color color = const Color(0xFFFF0000)]) async {
    editor.view.render();
    final TestPicture(:width, :height, :colorAt) = picture ??= await editor
        .drawLayer(editor.view.scrollLayer);
    Rect? box;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (colorAt(x, y) == color) {
          final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
          box = box?.expandToInclude(pixel) ?? pixel;
        }
      }
    }
    return box;
  }

  Rect lines(int from, int to) {
    final EditorLayoutInfo(
      :contentLeft,
      :contentWidth,
      :verticalScrollbarWidth,
    ) = layout();
    return Rect.fromLTRB(
      contentLeft.toDouble(),
      (from - 1.0) * _kLineHeight,
      (contentLeft + contentWidth - verticalScrollbarWidth).toDouble(),
      to.toDouble() * _kLineHeight,
    );
  }

  test('is as wide as the text without the scrollbar', () async {
    create(scrollbars: .auto);
    expect(layout().verticalScrollbarWidth, greaterThan(0));
    add(2, 3);
    expect(await draw(), lines(2, 3));
  });

  test('has its padding also over the margin', () async {
    create();
    add(2, 3, padding: (top: 1, right: 2, bottom: 3, left: 4));
    final Rect(:left, :top, :right, :bottom) = lines(2, 3);
    expect(
      await draw(),
      Rect.fromLTRB(left - 4, top - 1, right + 2, bottom + 3),
    );
  });

  test('goes with the lines up and down, and not to the side', () async {
    create();
    add(2, 3);
    editor.view.render();
    editor.layout.setScrollPosition(.immediate, scrollTop: 30);
    expect(
      await draw(),
      lines(
        2,
        3,
      ).translate(0, -30).intersect(const Rect.fromLTWH(0, 0, 400, 240)),
    );
    editor.layout.maxLineWidth = 1000;
    final before = await draw();
    editor.layout.setScrollPosition(.immediate, scrollLeft: 50);
    expect(await draw(), before);
  });

  test('moves with a line that is put in above it', () async {
    create();
    add(2, 3);
    editor.view.render();
    editor.model.pushEditOperations(null, const [
      SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n'),
    ], (_) => null);
    expect(await draw(), lines(3, 4));
  });

  test('moves when a line above it becomes higher', () async {
    create();
    add(2, 3);
    editor.view.render();
    editor.model.deltaDecorations(const [], [
      ModelDeltaDecoration(
        range: const Range(1, 1, 1, 2),
        options: ModelDecorationOptions(description: 'test', lineHeight: 2),
      ),
    ]);
    expect(await draw(), lines(3, 4));
  });

  test('goes with the text by less than a line', () async {
    create();
    add(2, 3);
    expect(await draw(), lines(2, 3));
    editor.layout.setScrollPosition(.immediate, scrollTop: 5);
    expect(await draw(), lines(2, 3).translate(0, -5));
    // The first step has brought another line into view, this one does not.
    editor.layout.setScrollPosition(.immediate, scrollTop: 8);
    expect(await draw(), lines(2, 3).translate(0, -8));
  });

  test('begins with the text when the margin gets wider', () async {
    create();
    add(2, 3);
    final before = await draw();
    expect(before, lines(2, 3));
    editor.configuration.updateOptions(EditorOptions(lineNumbersMinChars: 9));
    expect(await draw(), lines(2, 3));
    expect(lines(2, 3), isNot(before));
  });

  test('is gone when the margin leaves no room for the text', () async {
    create();
    add(2, 3);
    expect(await draw(), lines(2, 3));
    editor.configuration.updateOptions(EditorOptions(lineNumbersMinChars: 60));
    expect(layout().contentWidth, isNegative);
    expect(await draw(), isNull);
  });

  test('goes down with a zone above it', () async {
    create();
    add(2, 3);
    expect(await draw(), lines(2, 3));
    editor.viewModel.changeWhitespace((accessor) {
      accessor.insertWhitespace(1, ordinal: 0, height: 24, minWidth: 0);
    });
    // With the zone in front of its first line
    expect(await draw(), lines(2, 4));
  });

  test('fills a zone behind the last line, which moves no line', () async {
    create();
    editor.model.setValue('text\ntext\ntext');
    editor.model.deltaDecorations(const [], [
      ModelDeltaDecoration(
        range: const Range(3, 1, 3, 1),
        options: ModelDecorationOptions(
          description: 'test',
          blockClassName: 'red',
          blockIsAfterEnd: true,
        ),
      ),
    ]);
    expect(await draw(), isNull);
    editor.viewModel.changeWhitespace((accessor) {
      accessor.insertWhitespace(
        3,
        ordinal: 0,
        height: _kLineHeight.toInt(),
        minWidth: 0,
      );
    });
    expect(await draw(), lines(4, 4));
  });

  test('looks as the class does with a new theme', () async {
    var color = const Color(0xFFFF0000);
    create(styleOf: (_) => DecorationStyle(background: color));
    add(2, 3);
    expect(await draw(), lines(2, 3));
    color = const Color(0xFF0000FF);
    editor.changeTheme(.light);
    expect(await draw(const Color(0xFF0000FF)), lines(2, 3));
  });

  test('is not looked for when only the cursor moves', () async {
    var looks = 0;
    create(
      styleOf: (className) {
        looks++;
        return _kStyles[className];
      },
    );
    add(2, 3);
    editor.view.render();
    expect(looks, 1);
    editor.viewModel.setSelections('test', const [Selection(4, 1, 4, 1)]);
    editor.view.render();
    expect(looks, 1);
  });

  test('is gone with the text that had it', () async {
    create();
    add(2, 3);
    expect(await draw(), lines(2, 3));
    editor.model.setValue(editor.model.getValue());
    expect(await draw(), isNull);
  });

  test('ends at the edges of the editor', () async {
    create();
    add(2, 100, padding: (top: 0, right: 100, bottom: 0, left: 200));
    editor.view.render();
    editor.layout.setScrollPosition(.immediate, scrollTop: 100);
    editor.view.render();
    // With room for more around it
    final EditorLayoutInfo(:width, :height, :contentLeft) = layout();
    final recorder = PictureRecorder();
    editor.view.scrollLayer.paint(
      Canvas(recorder)..translate(20, 20),
      Size(width.toDouble(), height.toDouble()),
    );
    final around = await TestPicture.of(
      recorder,
      Size(width + 40, height + 40),
    );
    final x = 20 + contentLeft;
    final (right, bottom) = (20 + width, 20 + height);
    expect(
      [
        for (final y in [19, 20, bottom - 1, bottom]) around.colorAt(x, y).a,
        for (final x in [19, 20, right - 1, right]) around.colorAt(x, 100).a,
      ],
      [0, 1, 1, 0, 0, 1, 1, 0],
    );
  });

  test('has its lines inside, whatever its look says', () async {
    create(
      styleOf: (_) => const DecorationStyle.bordered(
        DecorationLine(Color(0xFFFF0000), width: 2),
        hasLinesOutside: true,
      ),
    );
    add(2, 3);
    expect(await draw(), lines(2, 3));
  });

  test('lies behind the scrollbars', () async {
    create(scrollbars: .visible);
    // Under the slider, which is at the top
    add(1, 100, padding: (top: 0, right: 100, bottom: 0, left: 0));
    editor.view.render();
    editor.view.scrollbar.onMouseOver(const Offset(100, 100));
    editor
      ..nextFrame(50)
      ..nextFrame(50)
      ..nextFrame();
    final picture = await editor.drawLayer(editor.view.scrollLayer);
    final x = layout().width - 3;
    expect(picture.colorAt(x, 2), isNot(_kStyles['red']!.background));
    expect(
      picture.colorAt(x, layout().height ~/ 2),
      _kStyles['red']!.background,
    );
  });

  test(
    'without a block nothing is painted, and with one only changes',
    () async {
      create();
      void type() => editor.model.pushEditOperations(null, const [
        SingleEditOperation(range: Range(5, 1, 5, 1), text: 'x'),
      ], (_) => null);
      type();
      editor.view.render();
      expect(paints, 0);

      var ids = add(2, 3);
      expect(await draw(), lines(2, 3));
      expect(paints, 1);
      type();
      editor.view.render();
      expect(paints, 1);

      ids = add(2, 3, className: 'blue', instead: ids);
      expect(await draw(const Color(0xFF0000FF)), lines(2, 3));
      expect(paints, 2);

      editor.model.deltaDecorations(ids, const []);
      expect(await draw(const Color(0xFF0000FF)), isNull);
      expect(paints, 3);
      type();
      editor.view.render();
      expect(paints, 3);
    },
  );

  test('shows its lines also where it has no room', () async {
    create();
    editor.model.deltaDecorations(const [], [
      ModelDeltaDecoration(
        range: const Range(2, 1, 2, 1),
        options: ModelDecorationOptions(
          description: 'test',
          blockClassName: 'framed',
          blockIsAfterEnd: true,
        ),
      ),
    ]);
    final Rect(:left, :right, :bottom) = lines(2, 2);
    expect(await draw(), Rect.fromLTRB(left, bottom, right, bottom + 2));
  });

  test('a class without a look paints nothing', () async {
    create();
    add(2, 3, className: 'unknown');
    expect(await draw(), isNull);
  });
}
