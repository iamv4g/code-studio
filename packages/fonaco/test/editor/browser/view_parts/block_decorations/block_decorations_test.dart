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
};

// Upstream has no tests of its blocks.
void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  var paints = 0;

  void create({EditorOptions? options}) {
    final own = editor = TestEditor(
      List.filled(100, 'text').join('\n'),
      options: EditorOptions(
        minimap: const EditorMinimapOptions(enabled: false),
      ).updatedWith(options ?? EditorOptions()),
      boxStyleOfDecoration: (className) => _kStyles[className],
    );
    addTearDown(own.dispose);
    own.view.render();
    own.view.blockLayer.addListener(() => paints++);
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
    final picture = await editor.drawLayer(editor.view.blockLayer);
    Rect? box;
    for (var y = 0; y < picture.height; y++) {
      for (var x = 0; x < picture.width; x++) {
        if (picture.colorAt(x, y) == color) {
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
    create();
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
    editor.view.render();
    paints = 0;
    editor.layout.setScrollPosition(.immediate, scrollLeft: 50);
    editor.view.render();
    expect(paints, 0);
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

  test('lies above the text and the scrollbar', () {
    create();
    expect(editor.view.layers.last, editor.view.blockLayer);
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
      editor.layout.setScrollPosition(.immediate, scrollTop: 30);
      editor.view.render();
      editor.layout.setScrollPosition(.immediate, scrollTop: 0);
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

  test('a class without a look paints nothing', () async {
    create();
    add(2, 3, className: 'unknown');
    expect(await draw(), isNull);
  });
}
