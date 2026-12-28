@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart' hide Scrollable;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart';
import 'package:fonaco/src/editor/browser/view_parts/overview_ruler/overview_ruler.dart';

import '../../../../support/shown_ruler.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kRed = '#ff0000';
const _kBlue = '#0000ff';

/// Upstream has no tests for it.
void main() {
  setUpAll(loadTestFont);

  late WidgetTester tester;
  late TestEditor editor;
  late ShownRuler ruler;

  /// 100 lines are 2400 pixels high, so that ten of them are one in the ruler, and five
  /// one of the screen.
  TestEditor createEditor({int lines = 100, EditorOptions? options}) {
    final result = TestEditor(
      List.filled(lines, 'text').join('\n'),
      options: EditorOptions(scrollBeyondLastLine: false)
          .updatedWith(options ?? EditorOptions()),
    );
    addTearDown(result.dispose);
    return result;
  }

  void testRuler(
    String name,
    Future<void> Function() body, {
    int lines = 100,
    EditorOptions? options,
  }) => testWidgets(name, (widgetTester) async {
    tester = widgetTester;
    editor = createEditor(lines: lines, options: options);
    ruler = ShownRuler(tester);
    try {
      await body();
    } finally {
      await ruler.hide();
    }
  });

  /// The lines from [from] to [to].
  OverviewRulerZone zone(int from, int to, [String color = _kRed]) =>
      OverviewRulerZone(from, to, 0, color);

  Future<void> show(
    List<OverviewRulerZone> zones, {
    double width = 14,
    double height = 240,
    double pixelRatio = 2,
  }) => ruler.show(
    editor.editor,
    zones,
    width: width,
    height: height,
    pixelRatio: pixelRatio,
  );

  /// The color of each box, with the pixels of the ruler from which and to which it
  /// goes.
  Future<List<String>> read() async => [
    for (final (box, color) in await ruler.read())
      '${color.toARGB32().toRadixString(16).padLeft(8, '0')} '
          '${box.top}-${box.bottom}',
  ];

  /// How often the ruler is painted because of [change].
  Future<int> countPaints(void Function() change) async {
    await tester.pump();
    final before = ruler.paintCount;
    change();
    await tester.pump();
    return ruler.paintCount - before;
  }

  void insert(int lineNumber, String text) => editor.model.applyEdits([
    .new(range: Range(lineNumber, 1, lineNumber, 1), text: text),
  ]);

  ViewZone addZone(int lineNumber, double height) {
    final result = ViewZone(
      afterLineNumber: lineNumber,
      height: .pixels(height),
    );
    editor.editor.zones.changeZones((changes) => changes.add(result));
    return result;
  }

  /// Makes a line so many times as high as the others.
  void changeHeight(int lineNumber, double lineHeight) =>
      editor.model.deltaDecorations(const [], [
        ModelDeltaDecoration(
          range: Range(lineNumber, 1, lineNumber, 1),
          options: ModelDecorationOptions(
            description: 'test',
            lineHeight: lineHeight,
          ),
        ),
      ]);

  group('The ruler', () {
    testRuler('has the zones where their lines are in the text', () async {
      await show([zone(41, 60), zone(100, 100, _kBlue)]);
      // The blue one is first, by the text of its color, and is higher than its line.
      expect(await read(), ['ff0000ff 236.0-240.0', 'ffff0000 96.0-144.0']);
      expect((await ruler.read()).last.$1, const Rect.fromLTRB(0, 96, 14, 144));
    });

    testRuler('counts the lines of a zone that says how many it has', () async {
      await show([OverviewRulerZone(41, 41, 20, _kRed)]);
      expect(await read(), ['ffff0000 96.0-144.0']);
    });

    testRuler('makes one box of those of a color that touch', () async {
      await show([
        zone(1, 20, '#ff000080'),
        zone(11, 15, '#ff000080'),
        zone(21, 30, '#ff000080'),
        zone(26, 40, '#ff000080'),
        zone(61, 80, '#ff000080'),
        zone(71, 90, _kRed),
      ]);
      expect(await read(), [
        'ffff0000 168.0-216.0',
        '80ff0000 0.0-96.0',
        '80ff0000 144.0-192.0',
      ]);
    });

    testRuler('ends at whole pixels of the screen', () async {
      await show([zone(41, 60)], width: 15, height: 101, pixelRatio: 1.25);
      // It has 126.25 of them from top to bottom, of which the last part is left out.
      final [(box, _)] = await ruler.read();
      expect((box.top * 1.25, box.bottom * 1.25), (49, 75));
      expect((box.left, box.right), (0, 15));
    });

    testRuler('leaves nothing between itself and one beside it', () async {
      final object = RenderOverviewRuler(editor.editor, [zone(1, 100)], 1.25)
        ..layout(BoxConstraints.tight(const Size(15, 80)));
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder)..scale(1.25);
      for (final left in const [0.0, 15.0]) {
        // They meet at 18.75.
        ShownRuler.paintOn(canvas, object, Offset(left, 0));
      }
      object.dispose();
      final picture = (await tester.runAsync(
        () => TestPicture.of(recorder, const Size(40, 100)),
      ))!;
      expect([
        for (var x = 0; x < 37; x++) picture.colorAt(x, 50),
      ], everyElement(const Color(0xFFFF0000)));
      expect(picture.colorAt(38, 50).a, 0);
    });

    testRuler('has zones of lines with another height', () async {
      editor.editor.updateOptions(EditorOptions(lineHeight: 30));
      await show([zone(41, 60)]);
      expect(await read(), ['ffff0000 96.0-144.0']);
    });

    testRuler('paints nothing beside itself when it is too low', () async {
      await show([zone(100, 100)], height: 1);
      // A zone is at least 4 pixels high.
      expect(await read(), ['ffff0000 0.0-1.0']);
      await show([zone(100, 100)], height: 0);
      expect((await ruler.read()).where((it) => !it.$1.isEmpty), isEmpty);
    });

    testRuler(
      'has the colors in the same order whatever it had before',
      () async {
        await show([zone(41, 60)]);
        await show([zone(41, 60), zone(51, 70, _kBlue)]);
        expect(await read(), ['ff0000ff 120.0-168.0', 'ffff0000 96.0-144.0']);
      },
    );

    testRuler('leaves out what has no color', () async {
      await show([zone(1, 20, 'rgb(none)'), zone(41, 60), zone(1, 20, 'no')]);
      expect(await read(), ['ffff0000 96.0-144.0']);
    });

    testRuler('has a zone behind the last line at its lower end', () async {
      await show([zone(200, 200)]);
      expect(await read(), ['ffff0000 236.0-240.0']);
    });

    testRuler('is empty without zones, and without an open text', () async {
      await show([]);
      expect(await read(), isEmpty);
      await show([zone(1, 50)]);
      expect(await read(), ['ffff0000 0.0-120.0']);
      editor.editor.setText(null);
      expect(await read(), isEmpty);
      editor.editor.setText(editor.model);
      expect(await read(), ['ffff0000 0.0-120.0']);
    });

    testRuler('hears the mouse for what is around it', () async {
      var count = 0;
      await ruler.show(
        editor.editor,
        [zone(1, 1)],
        around: (child) =>
            Listener(onPointerDown: (_) => count++, child: child),
      );
      await tester.tapAt(const Offset(7, 200));
      expect(count, 1);
      await tester.tapAt(const Offset(20, 200));
      expect(count, 1);
    });
  });

  group('It is painted again', () {
    testRuler('when it gets something else, and only then', () async {
      final zones = [zone(41, 60)];
      await show(zones);
      expect(ruler.paintCount, 1);
      await show(zones);
      expect(ruler.paintCount, 1);

      await show([zone(1, 50)]);
      expect(ruler.paintCount, 2);
      expect(await read(), ['ffff0000 0.0-120.0']);

      final last = [zone(3, 52)];
      await show(last);
      expect(await read(), ['ffff0000 4.5-124.5']);
      await show(last, pixelRatio: 1);
      expect(await read(), ['ffff0000 4.0-124.0']);
      await show(last, height: 120, pixelRatio: 1);
      expect(await read(), ['ffff0000 2.0-62.0']);
      await show([]);
      expect(await read(), isEmpty);
    });

    testRuler('when lines can stand elsewhere, and for nothing else', () async {
      insert(100, 'text\n' * 100);
      addZone(50, 100);
      await show([zone(41, 60)]);
      final cursors = editor.view.cursors;
      for (final (name, change) in [
        ('a letter', () => insert(50, 'a')),
        (
          'a scroll',
          () => editor.layout.setScrollPosition(.immediate, scrollTop: 500),
        ),
        ('a cursor', () => editor.editor.position = const Position(3, 2)),
        ('a blink', () => cursors.isShown = true),
        (
          'a decoration',
          () => editor.model.deltaDecorations(const [], [
            ModelDeltaDecoration(
              range: const Range(1, 1, 1, 3),
              options: ModelDecorationOptions(
                description: 'test',
                className: 'any',
              ),
            ),
          ]),
        ),
      ]) {
        expect(await countPaints(change), 0, reason: name);
      }
      for (final (name, change) in [
        ('a line', () => insert(1, '\n')),
        ('a zone', () => addZone(1, 100)),
        (
          'another height of all lines',
          () => editor.editor.updateOptions(EditorOptions(lineHeight: 30)),
        ),
        ('another height of one', () => changeHeight(3, 2)),
        (
          'lines that are folded',
          () => editor.viewModel.setHiddenAreas(const [Range(1, 1, 5, 1)]),
        ),
        ('a new text', () => editor.model.setValue('one\ntwo')),
      ]) {
        expect(await countPaints(change), 1, reason: name);
      }
    });

    testRuler('for each event that tells of it', () async {
      await show([zone(41, 60)]);
      for (final (event, expected) in const <(ViewEvent, int)>[
        (ViewFlushedEvent(), 1),
        (ViewLineMappingChangedEvent(), 1),
        (ViewZonesChangedEvent(), 1),
        (ViewLinesInsertedEvent(fromLineNumber: 1, toLineNumber: 1), 1),
        (ViewLinesDeletedEvent(fromLineNumber: 1, toLineNumber: 1), 1),
        (ViewLinesChangedEvent(fromLineNumber: 1, count: 3), 0),
        (ViewFocusChangedEvent(isFocused: true), 0),
      ]) {
        expect(
          await countPaints(() => ruler.tell([event])),
          expected,
          reason: '$event',
        );
        expect(
          await countPaints(
            () => ruler.tell([
              event,
              const ViewFocusChangedEvent(isFocused: true),
            ]),
          ),
          expected,
          reason: '$event with another one',
        );
      }
    });

    testRuler('but not without zones', () async {
      await show([]);
      expect(await countPaints(() => insert(1, '\n')), 0);
    });

    testRuler('not because of what moves over it', () async {
      final zones = [zone(41, 60)];
      Widget Function(Widget) withSlider(double top) =>
          (child) => Stack(
            children: [
              child,
              Positioned(
                top: top,
                width: 14,
                height: 20,
                child: const ColoredBox(color: Color(0xFF00FF00)),
              ),
            ],
          );
      await ruler.show(editor.editor, zones, around: withSlider(0));
      await ruler.show(editor.editor, zones, around: withSlider(50));
      expect(ruler.paintCount, 1);
    });
  });

  group('The zones follow', () {
    // There is room for all lines, so that the text gets no higher.
    testRuler('lines that get another height', lines: 5, () async {
      await show([zone(3, 3)]);
      expect(await read(), ['ffff0000 48.0-72.0']);
      changeHeight(1, 3);
      expect(await read(), ['ffff0000 96.0-120.0']);
      // With the same height in all.
      expect(editor.layout.scrollHeight, 240);
    });

    testRuler('the text when it gets higher by a scrollbar', () async {
      await show([zone(41, 60)]);
      final height = editor.layout.scrollHeight;
      // The scrollbar at the lower edge needs room, and no line moves.
      expect(await countPaints(() => editor.layout.maxLineWidth = 5000), 1);
      expect(editor.layout.scrollHeight, greaterThan(height));
    });

    testRuler('a zone that goes to another line', () async {
      final room = addZone(10, 240);
      await show([zone(56, 66)]);
      expect(await read(), ['ffff0000 141.5-165.5']);
      editor.editor.zones.changeZones(
        (it) => it.move(room, afterLineNumber: 90),
      );
      expect(await read(), ['ffff0000 120.0-144.0']);
    });
  });

  testRuler('A ruler goes on with another text and another editor', () async {
    final zones = [zone(1, 10)];
    await show(zones);
    expect(await read(), ['ffff0000 0.0-24.0']);

    final old = editor.viewModel;
    final text = editor.editor.services.createText('text\n' * 199);
    addTearDown(text.dispose);
    editor.editor.setText(text);
    expect(await read(), ['ffff0000 0.0-12.0']);
    expect(old, isNot(editor.viewModel));
    text.applyEdits([.new(range: const Range(1, 1, 1, 1), text: '\n' * 200)]);
    expect(await read(), ['ffff0000 0.0-6.0']);

    final other = createEditor(lines: 20);
    await ruler.show(other.editor, zones);
    expect(await read(), ['ffff0000 0.0-120.0']);
    // It has left the first one.
    expect(await countPaints(() => text.setValue('')), 0);
    expect(await countPaints(() => editor.editor.setText(null)), 0);
    other.model.setValue('text\n' * 39);
    expect(await read(), ['ffff0000 0.0-60.0']);
  });

  testRuler('A ruler that goes hears of nothing any more', () async {
    await show([zone(1, 10)]);
    await ruler.hide();
    insert(1, '\n');
    editor.editor.setText(null);
    expect(tester.takeException(), isNull);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testRuler('A ruler that is moved in the tree goes on', () async {
    final key = GlobalKey();
    final zones = [zone(1, 10)];
    Future<void> showIn(Widget Function(Widget child) around) => ruler.show(
      editor.editor,
      zones,
      around: (child) => around(KeyedSubtree(key: key, child: child)),
    );
    await showIn((child) => child);
    final object = tester.renderObject(ruler.finder);
    await showIn((child) => Padding(padding: .zero, child: child));
    expect(tester.renderObject(ruler.finder), object);
    insert(1, '\n' * 100);
    expect(await read(), ['ffff0000 0.0-12.0']);
  });

  testRuler('An editor can end before its ruler', () async {
    final short = CodeEditor(editor.editor.services, text: editor.model);
    await ruler.show(short, [zone(1, 10)]);
    expect(await read(), ['ffff0000 0.0-24.0']);
    short.dispose();
    expect(await read(), isEmpty);
    await ruler.show(short, [zone(1, 20)]);
    expect(await read(), isEmpty);
    await ruler.hide();
    await ruler.show(short, [zone(1, 20)]);
    expect(await read(), isEmpty);
  });

  testRuler('Nothing is missed while a ruler moves in the tree', () async {
    final key = GlobalKey();
    final zones = [zone(1, 10)];
    Future<void> showIn({required bool isLast, void Function()? between}) =>
        ruler.show(
          editor.editor,
          zones,
          around: (child) {
            final place = SizedBox(
              width: 14,
              child: KeyedSubtree(key: key, child: child),
            );
            return Row(
              children: [
                if (isLast) const SizedBox() else place,
                Builder(
                  builder: (_) {
                    between?.call();
                    return const SizedBox();
                  },
                ),
                if (isLast) place else const SizedBox(),
              ],
            );
          },
        );
    await showIn(isLast: false);
    expect(await read(), ['ffff0000 0.0-24.0']);
    await showIn(isLast: true, between: () => insert(1, '\n' * 100));
    expect(await read(), ['ffff0000 0.0-12.0']);
  });

  testRuler('It has the new size of the text in the same frame', () async {
    final wide = editor.editor.services.createText(
      List.filled(20, 'word ' * 20).join('\n'),
    );
    addTearDown(wide.dispose);
    editor.editor
      ..updateOptions(EditorOptions(wordWrap: .on))
      ..setText(wide);
    final zones = [zone(1, 10)];
    Future<void> showBeside(double width) => ruler.show(
      editor.editor,
      zones,
      around: (child) => Row(
        // In front of the editor, so that it is laid out first.
        children: [
          SizedBox(width: 14, height: 240, child: child),
          SizedBox(
            width: width,
            height: 240,
            child: CodeEditorView(editor: editor.editor),
          ),
        ],
      ),
    );
    await showBeside(700);
    final height = editor.editor.viewModel.viewLayout.scrollHeight;
    await showBeside(300);
    expect(
      editor.editor.viewModel.viewLayout.scrollHeight,
      greaterThan(height),
    );
    final now = ruler.boxes;
    final count = ruler.paintCount;
    expect(await ruler.read(), now);
    expect(ruler.paintCount, count);
    await ruler.show(editor.editor, [zone(1, 10)]);
    expect(await ruler.read(), now);
  });

  testRuler('what is painted is what a new ruler paints', () async {
    final random = math.Random(5);
    for (var run = 0; run < 12; run++) {
      final own = editor = createEditor(
        lines: 1 + random.nextInt(40),
        options: EditorOptions(wordWrap: random.nextBool() ? .on : .off),
      );
      int line() => 1 + random.nextInt(own.model.lineCount);
      var zones = <OverviewRulerZone>[];
      var heights = <String>[];
      ViewZone? room;
      for (var step = 0; step < 15; step++) {
        switch (random.nextInt(8)) {
          case 0:
            zones = [
              for (var n = random.nextInt(5); n >= 0; n--)
                zone(
                  line(),
                  line() + random.nextInt(5),
                  random.nextBool() ? _kRed : _kBlue,
                ),
            ];
          case 1:
            insert(line(), 'x\n' * random.nextInt(6));
          case 2:
            final [from, to] = [line(), line()]..sort();
            own.model.applyEdits([
              .new(range: Range(from, 1, to, 1), text: null),
            ]);
          case 3:
            insert(line(), 'word ' * random.nextInt(80));
          case 4:
            own.editor.zones.changeZones((changes) {
              if (room case final old?) {
                changes.remove(old);
                room = null;
              } else {
                changes.add(
                  room = ViewZone(
                    afterLineNumber: line(),
                    height: .pixels(20.0 + random.nextInt(300)),
                  ),
                );
              }
            });
          case 5:
            final [from, to] = [line(), line()]..sort();
            own.viewModel.setHiddenAreas([if (from > 1) Range(from, 1, to, 1)]);
          case 6:
            final at = line();
            heights = own.model.deltaDecorations(heights, [
              ModelDeltaDecoration(
                range: Range(at, 1, at, 1),
                options: ModelDecorationOptions(
                  description: 'test',
                  lineHeight: 1.0 + random.nextInt(3),
                ),
              ),
            ]);
          case _:
            own.editor.updateOptions(
              EditorOptions(padding: .new(top: random.nextInt(50))),
            );
        }
        await show(zones);
        final painted = await ruler.read();
        final fresh = RenderOverviewRuler(own.editor, zones, 2)
          ..layout(BoxConstraints.tight(const Size(14, 240)));
        expect(painted, ShownRuler.paint(fresh), reason: '$run, $step');
        fresh.dispose();
      }
    }
  });
}
