@TestOn('vm')
library;

import 'dart:ui' as ui;

import 'package:donaco/donaco.dart' show FindBoxButton;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/contrib/find/browser/find_box_icons.dart';

/// The signs that are no letters.
const _kDrawings = {
  'toggleReplace': [
    '................',
    '................',
    '................',
    '.....##.........',
    '.....###........',
    '......###.......',
    '.......###......',
    '........###.....',
    '........###.....',
    '.......###......',
    '......###.......',
    '.....###........',
    '.....##.........',
    '................',
    '................',
    '................',
  ],
  'toggleReplace on': [
    '................',
    '................',
    '................',
    '................',
    '................',
    '...##......##...',
    '...###....###...',
    '....###..###....',
    '.....######.....',
    '......####......',
    '.......##.......',
    '................',
    '................',
    '................',
    '................',
    '................',
  ],
  'previous': [
    '................',
    '................',
    '.......##.......',
    '......####......',
    '.....######.....',
    '....########....',
    '...###.##.###...',
    '...##..##..##...',
    '.......##.......',
    '.......##.......',
    '.......##.......',
    '.......##.......',
    '.......##.......',
    '.......##.......',
    '................',
    '................',
  ],
  'next': [
    '................',
    '................',
    '................',
    '.......##.......',
    '.......##.......',
    '.......##.......',
    '.......##.......',
    '.......##.......',
    '...##..##..##...',
    '...###.##.###...',
    '....########....',
    '.....######.....',
    '......####......',
    '.......##.......',
    '................',
    '................',
  ],
  'inSelection': [
    '................',
    '................',
    '................',
    '...##########...',
    '..############..',
    '................',
    '................',
    '...##########...',
    '..############..',
    '................',
    '................',
    '...######.......',
    '..########......',
    '................',
    '................',
    '................',
  ],
  'close': [
    '................',
    '................',
    '................',
    '...##......##...',
    '...###....###...',
    '....###..###....',
    '.....######.....',
    '......####......',
    '......####......',
    '.....######.....',
    '....###..###....',
    '...###....###...',
    '...##......##...',
    '................',
    '................',
    '................',
  ],
  'replace': [
    '................',
    '..######........',
    '..######........',
    '..#....#.####...',
    '..#....#....#...',
    '..######....#...',
    '..######....#...',
    '............#...',
    '................',
    '........######..',
    '........######..',
    '........######..',
    '........######..',
    '........######..',
    '................',
    '................',
  ],
  'replaceAll': [
    '................',
    '..######........',
    '..######........',
    '..#....#.####...',
    '..#....#....#...',
    '..######....#...',
    '..######....#...',
    '............#...',
    '................',
    '.######.######..',
    '.######.######..',
    '.######.######..',
    '.######.######..',
    '.######.######..',
    '................',
    '................',
  ],
};

void main() {
  Future<void> show(
    WidgetTester tester,
    FindBoxButton button, {
    Color color = const Color(0xFFFFFFFF),
    bool? isOn,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: .ltr,
      child: Center(
        child: isOn == null
            ? FindBoxIcon(button, color: color)
            : FindBoxIcon(button, color: color, isOn: isOn),
      ),
    ),
  );

  CustomPainter painterOf(WidgetTester tester) => tester
      .widget<CustomPaint>(
        find.descendant(
          of: find.byType(FindBoxIcon),
          matching: find.byType(CustomPaint),
        ),
      )
      .painter!;

  /// What is painted, one letter for each pixel.
  Future<List<String>> drawing(WidgetTester tester) async {
    final recorder = ui.PictureRecorder();
    painterOf(tester).paint(Canvas(recorder), const Size.square(16));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(16, 16);
    final bytes = (await tester.runAsync(image.toByteData))!;
    image.dispose();
    picture.dispose();
    return [
      for (var y = 0; y < 16; y++)
        [
          for (var x = 0; x < 16; x++)
            bytes.getUint8((y * 16 + x) * 4 + 3) > 55 ? '#' : '.',
        ].join(),
    ];
  }

  testWidgets('are drawings', (tester) async {
    for (final MapEntry(key: name, :value) in _kDrawings.entries) {
      final [button, ...rest] = name.split(' ');
      await show(
        tester,
        .values.byName(button),
        // They are off unless it is said.
        isOn: rest.isEmpty ? null : true,
      );
      expect(tester.getSize(find.byType(FindBoxIcon)), const Size(16, 16));
      expect(await drawing(tester), value, reason: name);
    }
  });

  testWidgets('or letters', (tester) async {
    for (final (button, text, decoration) in [
      (FindBoxButton.matchCase, 'Aa', null),
      (FindBoxButton.wholeWord, 'ab', TextDecoration.underline),
      (FindBoxButton.regex, '.*', null),
      (FindBoxButton.preserveCase, 'AB', null),
    ]) {
      await show(tester, button);
      expect(tester.getSize(find.byType(FindBoxIcon)), const Size(16, 16));
      final it = tester.widget<Text>(find.byType(Text));
      final style = it.style!;
      expect((it.data, style.decoration), (text, decoration));
      expect((style.fontSize, style.height), (11, 1));
      expect(
        (style.color, style.decorationColor),
        (const Color(0xFFFFFFFF), const Color(0xFFFFFFFF)),
      );
      // They stay in one line and as large, also where they have no room.
      expect((it.softWrap, it.overflow), (false, TextOverflow.visible));
      expect(it.textScaler, TextScaler.noScaling);
    }
  });

  testWidgets('are painted again when they change', (tester) async {
    await show(tester, .toggleReplace);
    final painter = painterOf(tester);
    await show(tester, .toggleReplace);
    expect(painterOf(tester).shouldRepaint(painter), isFalse);
    await show(tester, .toggleReplace, isOn: true);
    expect(painterOf(tester).shouldRepaint(painter), isTrue);
    await show(tester, .toggleReplace, color: const Color(0xFF000000));
    expect(painterOf(tester).shouldRepaint(painter), isTrue);
    await show(tester, .close);
    expect(painterOf(tester).shouldRepaint(painter), isTrue);
  });
}
