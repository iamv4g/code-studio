@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show IconData, PaintingBinding, TextPainter;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/decorations/decoration_style.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kRed = Color(0xFFFF0000);
const _kGreen = Color(0xFF00FF00);
const _kBlue = Color(0xFF0000FF);

/// A block that fills its place.
const _kBlock = IconData(0x2588, fontFamily: kTestFontFamily);

/// A thin line that is as high as a block.
const _kLine = IconData(0x2502, fontFamily: kTestFontFamily);

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  late Map<String, DecorationStyle> styles;

  setUp(
    () => styles = {
      'icon': const DecorationStyle(icon: DecorationIcon(_kBlock, size: 10)),
    },
  );

  void create(String text, {bool isKept = true}) {
    final own = editor = TestEditor(
      text,
      pixelRatio: 1,
      options: EditorOptions(renderLineHighlight: .none, lineNumbers: .off),
      boxStyleOfDecoration: (className) => styles[className],
    );
    if (isKept) {
      addTearDown(own.dispose);
    }
  }

  /// Beside the number of the first line
  List<String> decorate(String className, {List<String> instead = const []}) =>
      editor.model.deltaDecorations(instead, [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 1),
          options: ModelDecorationOptions(
            description: 'test',
            linesDecorationsClassName: className,
          ),
        ),
      ]);

  EditorLayoutInfo layoutInfo() =>
      editor.configuration.options.get(.layoutInfo);

  Color textColor() {
    final Rgba(:r, :g, :b) = editor.theme.getColor(kEditorForeground)!.rgba;
    return Color.fromARGB(255, r, g, b);
  }

  Future<TestPicture> draw() {
    editor.view.render();
    return editor.drawLayer(editor.view.marginLayer);
  }

  /// How many pixels in the middle of the first line have [color].
  int widthOf(TestPicture picture, Color color) => [
    for (var x = 0; x < picture.width; x++)
      if (picture.colorAt(x, 12) == color) x,
  ].length;

  test('an icon is in the middle, in the color of the text', () async {
    create('a');
    decorate('icon');
    final picture = await draw();
    final EditorLayoutInfo(:decorationsLeft, :decorationsWidth) = layoutInfo();
    final ink = picture.inkIn(const Rect.fromLTWH(0, 0, 400, 240))!;
    // Its edges can be soft.
    expect(ink.width, inInclusiveRange(6, 8));
    expect(ink.center.dx, closeTo(decorationsLeft + decorationsWidth / 2, 1));
    expect(ink.center.dy, closeTo(12, 1.5));
    expect(widthOf(picture, textColor()), greaterThan(4));
    editor.changeTheme(.light);
    expect(widthOf(await draw(), textColor()), greaterThan(4));
  });

  test('a box has its lines outside if its look says so', () async {
    Future<Rect> boxWith({required bool hasLinesOutside}) async {
      styles['framed'] = DecorationStyle.bordered(
        const DecorationLine(_kGreen),
        hasLinesOutside: hasLinesOutside,
      );
      create('a');
      decorate('framed');
      return (await draw()).inkIn(const Rect.fromLTWH(0, 0, 400, 240))!;
    }

    final Rect(:height) = await boxWith(hasLinesOutside: false);
    // It is wider too, but the margin ends there.
    expect((await boxWith(hasLinesOutside: true)).height, height + 2);
  });

  test('an icon has a color and a size of its own', () async {
    styles['icon'] = const DecorationStyle(
      icon: DecorationIcon(_kBlock, color: _kGreen, size: 20),
    );
    create('a');
    final ids = decorate('icon');
    expect(widthOf(await draw(), _kGreen), inInclusiveRange(11, 12));
    var paints = 0;
    editor.view.marginLayer.addListener(() => paints++);
    // Another look comes with the next change of the decorations.
    for (final (i, (icon, width)) in const [
      (DecorationIcon(_kBlock, color: _kBlue, size: 20), 12),
      (DecorationIcon(_kBlock, color: _kBlue, size: 10), 6),
      (DecorationIcon(_kBlock, color: _kBlue), 9.6),
      (DecorationIcon(_kLine, color: _kBlue), 1.5),
    ].indexed) {
      styles['icon'] = DecorationStyle(icon: icon);
      ids.setAll(0, decorate('icon', instead: ids));
      final picture = await draw();
      expect(paints, i + 1);
      expect(widthOf(picture, _kBlue), closeTo(width, 1), reason: '$i');
      expect(widthOf(picture, _kGreen), 0);
    }
    decorate('icon', instead: ids);
    await draw();
    expect(paints, 4);
  });

  test('an icon is as large as those of VS Code by itself', () {
    expect(
      const DecorationIcon(_kBlock),
      const DecorationIcon(_kBlock, size: 16),
    );
  });

  test('an icon is on the background of its decoration', () async {
    styles['icon'] = const DecorationStyle(
      background: _kRed,
      icon: DecorationIcon(_kBlock, color: _kGreen, size: 20),
    );
    styles['blue'] = const DecorationStyle(background: _kBlue);
    create('a');
    final ids = decorate('icon');
    final picture = await draw();
    expect(widthOf(picture, _kRed), isPositive);
    expect(widthOf(picture, _kGreen), isPositive);
    // With another class, which has no icon
    decorate('icon blue', instead: ids);
    final both = await draw();
    expect(widthOf(both, _kBlue), isPositive);
    expect(widthOf(both, _kRed), 0);
    expect(widthOf(both, _kGreen), isPositive);
    // Of two icons the later one counts, as of two colors.
    const style = DecorationStyle(icon: DecorationIcon(_kBlock));
    const other = DecorationStyle(icon: DecorationIcon(_kLine));
    expect(style.merge(other), other);
  });

  test('an icon has the new font when that comes later', () async {
    styles['icon'] = const DecorationStyle(
      icon: DecorationIcon(
        IconData(0x2588, fontFamily: 'later'),
        color: _kGreen,
        size: 20,
      ),
    );
    create('a');
    decorate('icon');
    // Another font stands for it, whose characters look different.
    expect(widthOf(await draw(), _kGreen), lessThan(10));
    await loadTestFont('later');
    await PaintingBinding.instance.handleSystemMessage({'type': 'fontsChange'});
    expect(widthOf(await draw(), _kGreen), inInclusiveRange(11, 12));
  });

  test(
    'an icon has the font of its package, and another where it is missing',
    () async {
      // The font that stands for all others has other characters.
      await loadTestFont('packages/some_icons/Icons');
      for (final icon in const [
        IconData(0x2588, fontFamily: 'Icons', fontPackage: 'some_icons'),
        IconData(
          0x2588,
          fontFamily: 'missing',
          fontFamilyFallback: [kTestFontFamily],
        ),
      ]) {
        styles['icon'] = DecorationStyle(
          icon: DecorationIcon(icon, color: _kGreen, size: 20),
        );
        create('a');
        decorate('icon');
        expect(
          widthOf(await draw(), _kGreen),
          inInclusiveRange(11, 12),
          reason: '$icon',
        );
      }
    },
  );

  test(
    'an icon is laid out once, and thrown away when it is not seen',
    () async {
      final painters = <Object>{};
      var made = 0;
      void onEvent(ObjectEvent event) {
        if (event.object is! TextPainter) {
          return;
        }
        if (event is ObjectCreated) {
          made++;
          painters.add(event.object);
        } else {
          painters.remove(event.object);
        }
      }

      create(List.filled(100, 'a').join('\n'), isKept: false);
      await draw();
      FlutterMemoryAllocations.instance.addListener(onEvent);
      addTearDown(
        () => FlutterMemoryAllocations.instance.removeListener(onEvent),
      );
      var ids = decorate('icon');
      await draw();
      expect((made, painters.length), (1, 1));
      editor.layout.setScrollPosition(.immediate, scrollTop: 10);
      await draw();
      expect((made, painters.length), (1, 1));
      // Out of view
      editor.layout.setScrollPosition(.immediate, scrollTop: 1000);
      await draw();
      expect((made, painters.length), (1, 0));
      editor.layout.setScrollPosition(.immediate, scrollTop: 0);
      await draw();
      expect((made, painters.length), (2, 1));
      ids = decorate('none', instead: ids);
      await draw();
      expect(painters, isEmpty);
      ids = decorate('icon', instead: ids);
      await draw();
      expect(painters, hasLength(1));
      editor.model.deltaDecorations(ids, []);
      await draw();
      expect(painters, isEmpty);
      decorate('icon');
      await draw();
      expect(painters, hasLength(1));
      editor.dispose();
      expect(painters, isEmpty);
    },
  );

  test('both layers are painted again for a new font', () async {
    create('a');
    await draw();
    final painted = <String>[];
    editor.view.marginLayer.addListener(() => painted.add('margin'));
    editor.view.backgroundLayer.addListener(() => painted.add('background'));
    await PaintingBinding.instance.handleSystemMessage({'type': 'fontsChange'});
    expect(painted, unorderedEquals(['margin', 'background']));
  });

  test('an icon can also be behind the text', () async {
    create('a');
    editor.model.deltaDecorations([], [
      ModelDeltaDecoration(
        range: const Range(1, 1, 1, 2),
        options: ModelDecorationOptions(description: 'test', className: 'icon'),
      ),
    ]);
    editor.view.render();
    final picture = await editor.drawLayer(editor.view.backgroundLayer);
    expect(picture.colorAt(layoutInfo().contentLeft + 6, 12), textColor());
  });
}
