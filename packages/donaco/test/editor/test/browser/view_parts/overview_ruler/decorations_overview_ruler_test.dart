import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../view_model/test_view_model.dart';

typedef _Lines = (OverviewRulerLane lane, int from, int to);

// These are our own tests. Upstream has none of this file, and the scenario
// `overviewMarks` compares it.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  final red = EditorColor.fromHex('#ff0000');
  final blue = EditorColor.fromHex('#0000ff');

  /// Runs [test] with a ruler for 100 lines of 19 pixels.
  void withRuler(
    void Function(OverviewRulerLayout ruler, ViewModel viewModel) test, {
    int width = 13,
    int height = 1900,
    int laneCount = 3,
    double pixelRatio = 1,
    int lineHeight = 19,
  }) => testViewModel(
    List.filled(100, ''),
    EditorOptions(scrollBeyondLastLine: false),
    (viewModel, _, _) {
      expect(viewModel.viewLayout.scrollHeight, 1900);
      test(
        OverviewRulerLayout(
          viewModel.viewLayout,
          width: width,
          height: height,
          laneCount: laneCount,
          lineHeight: lineHeight,
          pixelRatio: pixelRatio,
        ),
        viewModel,
      );
    },
  );

  OverviewRulerDecorationsGroup groupOf(
    EditorColor? color,
    List<_Lines> lines,
  ) {
    final result = OverviewRulerDecorationsGroup(color, 0);
    for (final (lane, from, to) in lines) {
      result.add(lane, from, to);
    }
    return result;
  }

  /// Each mark as `color left+width top+height`.
  List<String> show(List<OverviewMark> marks) => [
    for (final (:color, :left, :top, :width, :height) in marks)
      '${color == red ? 'red' : 'blue'} $left+$width $top+$height',
  ];

  group('The marks of decorations', () {
    test('are where the lines are in the whole text', () {
      withRuler((ruler, _) {
        expect(
          show(
            ruler.findMarks([
              groupOf(red, const [(.full, 1, 1), (.full, 50, 59)]),
              groupOf(blue, const [(.full, 100, 100)]),
            ]),
          ),
          ['red 1+12 0+19', 'red 1+12 931+190', 'blue 1+12 1881+19'],
        );
      });
    });

    test('are high enough to be seen, inside of the ruler', () {
      withRuler(height: 100, (ruler, _) {
        final marks = ruler.findMarks([
          groupOf(red, const [
            (.full, 1, 1),
            (.full, 50, 50),
            (.full, 100, 100),
          ]),
        ]);
        expect(show(marks), ['red 1+12 0+6', 'red 1+12 46+6', 'red 1+12 94+6']);
      });
      withRuler(height: 100, pixelRatio: 2.5, (ruler, _) {
        final marks = ruler.findMarks([
          groupOf(red, const [(.full, 50, 50)]),
        ]);
        expect(show(marks), ['red 1+12 42+14']);
      });
    });

    test('keep their height when it is enough', () {
      withRuler(height: 100, (ruler, _) {
        // Seven pixels
        final marks = ruler.findMarks([
          groupOf(red, const [(.full, 41, 47)]),
        ]);
        expect(show(marks), ['red 1+12 40+7']);
      });
    });

    test('can end behind the ruler if the last line is less high', () {
      withRuler(height: 100, lineHeight: 114, (ruler, _) {
        final marks = ruler.findMarks([
          groupOf(red, const [(.full, 100, 100)]),
        ]);
        expect(show(marks), ['red 1+12 99+6']);
      });
    });

    test('are in a ruler of one pixel, too', () {
      final groups = [
        groupOf(red, const [(.full, 1, 100)]),
      ];
      withRuler(width: 1, height: 1, (ruler, _) {
        expect(ruler.findMarks(groups), hasLength(1));
      });
      for (final (width, height) in const [(0, 1), (1, 0)]) {
        withRuler(width: width, height: height, (ruler, _) {
          expect(ruler.findMarks(groups), isEmpty);
        });
      }
    });

    test('end at the lower edge of a ruler that is too small', () {
      withRuler(height: 5, (ruler, _) {
        final marks = ruler.findMarks([
          groupOf(red, const [(.full, 1, 1)]),
          groupOf(blue, const [(.full, 62, 62)]),
        ]);
        expect(show(marks), ['red 1+12 0+6', 'blue 1+12 -1+6']);
      });
    });

    test('that touch each other in one lane are one', () {
      withRuler((ruler, _) {
        expect(
          show(
            ruler.findMarks([
              groupOf(red, const [
                (.left, 1, 10),
                (.left, 5, 12),
                (.right, 12, 12),
                (.right, 14, 14),
              ]),
              groupOf(blue, const [(.right, 14, 14)]),
            ]),
          ),
          [
            'red 1+4 0+228',
            'red 9+4 209+19',
            'red 9+4 247+19',
            'blue 9+4 247+19',
          ],
        );
      });
      withRuler(height: 100, (ruler, _) {
        expect(
          show(
            ruler.findMarks([
              // Six pixels around the lines 10, 17 and 25
              groupOf(red, const [
                (.left, 10, 10),
                (.left, 17, 17),
                (.left, 25, 25),
              ]),
            ]),
          ),
          ['red 1+4 6+13', 'red 1+4 21+6'],
        );
      });
    });

    test('are not there without a color', () {
      withRuler((ruler, _) {
        final marks = ruler.findMarks([
          groupOf(null, const [(.full, 1, 1)]),
          groupOf(red, const [(.full, 2, 2)]),
        ]);
        expect(show(marks), ['red 1+12 19+19']);
      });
    });

    test('are in the lanes that there are', () {
      for (final (laneCount, places) in const [
        (1, ['1+13', '1+13', '1+13', '1+13']),
        (2, ['1+6', '1+6', '7+7', '1+13']),
        (3, ['1+4', '5+5', '10+4', '1+13']),
      ]) {
        withRuler(width: 14, laneCount: laneCount, (ruler, _) {
          expect(
            [
              for (final lane in const <OverviewRulerLane>[
                .left,
                .center,
                .right,
                .full,
              ])
                show(
                  ruler.findMarks([
                    groupOf(red, [(lane, 1, 1)]),
                  ]),
                ).single.split(' ')[1],
            ],
            places,
            reason: '$laneCount lanes',
          );
        });
      }
    });

    test('are not there without room', () {
      for (final (width, height, lanes) in [(0, 9, 3), (9, 0, 3), (9, 9, 0)]) {
        withRuler(width: width, height: height, laneCount: lanes, (ruler, _) {
          expect(
            ruler.findMarks([
              groupOf(red, const [(.full, 1, 1)]),
            ]),
            isEmpty,
          );
          expect(
            ruler.findCursorMarks(
              const [Selection(1, 1, 1, 1)],
              single: red,
              primary: red,
              secondary: red,
            ),
            isEmpty,
          );
        });
      }
    });
  });

  group('The marks of cursors', () {
    List<String> marksOf(
      OverviewRulerLayout ruler,
      List<Selection> selections, {
      EditorColor? single,
      bool hasPrimary = true,
    }) => show(
      ruler.findCursorMarks(
        selections,
        single: single,
        primary: hasPrimary ? red : null,
        secondary: blue,
      ),
    );

    test('are at the end of each selection', () {
      withRuler((ruler, _) {
        expect(marksOf(ruler, const [Selection(1, 1, 50, 1)], single: blue), [
          'blue 1+12 930+2',
        ]);
        expect(marksOf(ruler, const [Selection(1, 1, 50, 1)]), isEmpty);
      });
    });

    test('are inside of the ruler', () {
      withRuler(pixelRatio: 2, height: 100, (ruler, _) {
        expect(
          marksOf(ruler, const [
            Selection(1, 1, 1, 1),
            Selection(100, 1, 100, 1),
          ]),
          ['red 1+12 0+4', 'blue 1+12 96+4'],
        );
      });
    });

    test('of several have the color of the first or of the others', () {
      withRuler((ruler, _) {
        const selections = [
          Selection(50, 1, 50, 1),
          Selection(20, 1, 20, 1),
          Selection(50, 5, 50, 5),
        ];
        expect(marksOf(ruler, selections), [
          'blue 1+12 360+2',
          'red 1+12 930+2',
          'blue 1+12 930+2',
        ]);
        expect(marksOf(ruler, selections, hasPrimary: false), [
          'blue 1+12 360+2',
          'blue 1+12 930+2',
        ]);
      });
    });

    test('of one color that touch each other are one', () {
      // Also with one pixel between them
      withRuler(height: 300, (ruler, _) {
        expect(
          marksOf(ruler, const [
            Selection(90, 1, 90, 1),
            Selection(10, 1, 10, 1),
            Selection(11, 1, 11, 1),
          ]),
          ['blue 1+12 26+5', 'red 1+12 266+2'],
        );
      });
      withRuler(height: 200, (ruler, _) {
        expect(
          marksOf(ruler, const [
            Selection(90, 1, 90, 1),
            Selection(10, 1, 10, 1),
            Selection(11, 1, 11, 1),
            Selection(13, 1, 13, 1),
          ]),
          ['blue 1+12 17+4', 'blue 1+12 23+2', 'red 1+12 177+2'],
        );
      });
    });
  });
}
