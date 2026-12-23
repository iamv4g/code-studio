// Upstream: src/vs/editor/test/common/model/modelDecorations.test.ts
import 'package:donaco/src/base/common/html_content.dart';
import 'package:donaco/src/editor/common/core/edit_operation.dart';
import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_text_model.dart';

typedef _Decoration = (Range range, String? className);

/// Where a decoration is after an edit, for each stickiness: without and with
/// `forceMoveMarkers`.
typedef _Case = (
  String name,
  Range decoration,
  Range edit,
  String text,
  List<List<Range>> expected,
);

ModelDeltaDecoration decorate(
  Range range, {
  String? className,
  TrackedRangeStickiness stickiness = .alwaysGrowsWhenTypingAtEdges,
}) => ModelDeltaDecoration(
  range: range,
  options: ModelDecorationOptions(
    description: 'test',
    className: className,
    stickiness: stickiness,
  ),
);

void main() {
  group('model decorations', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    late TextModel model;
    setUp(() {
      model = createTextModel(
        'My First Line\r\n'
        '\t\tMy Second Line\n'
        '    Third Line\n'
        '\r\n'
        '1',
      );
    });
    tearDown(() => model.dispose());

    void expectDecorations(List<_Decoration> expected) => expect(
      [
        for (final ModelDecoration(:range, :options)
            in model.getAllDecorations())
          (range, options.className),
      ]..sort((a, b) => Range.compareRangesUsingStarts(a.$1, b.$1)),
      expected,
    );

    String add(Range range, String className) => model.changeDecorations(
      (accessor) => accessor.addDecoration(
        range,
        decorate(range, className: className).options,
      ),
    )!;

    void expectOnLine(
      int line,
      List<(int start, int end, String className)> expected,
    ) => expect(
      [
        for (final ModelDecoration(:range, :options)
            in model.getLineDecorations(line))
          (range.startColumn, range.endColumn, options.className),
      ],
      expected,
      reason: 'line $line',
    );

    /// Counts the events for what [body] does.
    int eventsOf(void Function() body) {
      var count = 0;
      final subscription = model.onDidChangeDecorations.listen((_) => count++);
      body();
      subscription.dispose();
      return count;
    }

    test('single character decoration', () {
      add(const Range(1, 1, 1, 2), 'myType');
      expectOnLine(1, [(1, 2, 'myType')]);
      for (var line = 2; line <= 5; line++) {
        expectOnLine(line, []);
      }
    });

    test('injected text width must be finite and non-negative', () {
      final ids = model.deltaDecorations(const [], [
        for (final width in <double>[
          .nan,
          .infinity,
          .negativeInfinity,
          -1,
          0,
          1,
        ])
          ModelDeltaDecoration(
            range: const Range(1, 1, 1, 1),
            options: ModelDecorationOptions(
              description: 'test',
              after: InjectedTextOptions(content: 'x', widthInEm: width),
            ),
          ),
      ]);
      expect(
        [
          for (final id in ids)
            model.getDecorationOptions(id)?.after?.widthInEm,
        ],
        [null, null, null, null, 0, 1],
      );
    });

    test('injected text class names are cleaned', () {
      final [id] = model.deltaDecorations(const [], [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 1),
          options: ModelDecorationOptions(
            description: 'test',
            before: const InjectedTextOptions(
              content: 'x',
              inlineClassName: 'a"><b c="d',
            ),
            after: const InjectedTextOptions(
              content: 'y',
              inlineClassName: 'my-class other_class',
            ),
          ),
        ),
      ]);
      final options = model.getDecorationOptions(id)!;
      expect(options.before!.inlineClassName, 'a   b c  d');
      expect(options.after!.inlineClassName, 'my-class other_class');
    });

    test('line decoration', () {
      add(const Range(1, 1, 1, 14), 'myType');
      expectOnLine(1, [(1, 14, 'myType')]);
      for (var line = 2; line <= 5; line++) {
        expectOnLine(line, []);
      }
    });

    // Upstream asks for line 1 again where it means the next lines.
    test('full line decoration', () {
      add(const Range(1, 1, 2, 1), 'myType');
      expectOnLine(1, [(1, 1, 'myType')]);
      expectOnLine(2, [(1, 1, 'myType')]);
      for (var line = 3; line <= 5; line++) {
        expectOnLine(line, []);
      }
    });

    test('multiple line decoration', () {
      add(const Range(1, 2, 3, 2), 'myType');
      for (var line = 1; line <= 3; line++) {
        expectOnLine(line, [(2, 2, 'myType')]);
      }
      expectOnLine(4, []);
      expectOnLine(5, []);
    });

    test('decoration gets removed', () {
      final id = add(const Range(1, 2, 3, 2), 'myType');
      expectDecorations([(const Range(1, 2, 3, 2), 'myType')]);
      model.changeDecorations((accessor) => accessor.removeDecoration(id));
      expect(model.getAllDecorations(), isEmpty);
    });

    test('decorations get removed', () {
      final id1 = add(const Range(1, 2, 3, 2), 'myType1');
      final id2 = add(const Range(1, 2, 3, 1), 'myType2');
      expectDecorations([
        (const Range(1, 2, 3, 1), 'myType2'),
        (const Range(1, 2, 3, 2), 'myType1'),
      ]);
      model.changeDecorations((accessor) => accessor.removeDecoration(id1));
      expectDecorations([(const Range(1, 2, 3, 1), 'myType2')]);
      model.changeDecorations((accessor) => accessor.removeDecoration(id2));
      expect(model.getAllDecorations(), isEmpty);
    });

    test('decoration range can be changed', () {
      final id = add(const Range(1, 2, 3, 2), 'myType');
      expectDecorations([(const Range(1, 2, 3, 2), 'myType')]);
      model.changeDecorations(
        (accessor) => accessor.changeDecoration(id, const Range(1, 1, 1, 2)),
      );
      expectDecorations([(const Range(1, 1, 1, 2), 'myType')]);
    });

    test('decorations emit event on add', () {
      expect(eventsOf(() => add(const Range(1, 2, 3, 2), 'myType')), 1);
    });

    test('decorations emit event on change', () {
      final id = add(const Range(1, 2, 3, 2), 'myType');
      expect(
        eventsOf(
          () => model.changeDecorations(
            (accessor) =>
                accessor.changeDecoration(id, const Range(1, 1, 1, 2)),
          ),
        ),
        1,
      );
    });

    test('decorations emit event on remove', () {
      final id = add(const Range(1, 2, 3, 2), 'myType');
      expect(
        eventsOf(
          () => model.changeDecorations(
            (accessor) => accessor.removeDecoration(id),
          ),
        ),
        1,
      );
    });

    test('decorations emit event when inserting one line text before it', () {
      add(const Range(1, 2, 3, 2), 'myType');
      expect(
        eventsOf(
          () => model.applyEdits([
            SingleEditOperation.insert(const Position(1, 1), 'Hallo '),
          ]),
        ),
        1,
      );
    });

    test('decorations do not emit event on no-op deltaDecorations', () {
      expect(
        eventsOf(() {
          model
            ..deltaDecorations([], [])
            ..changeDecorations(
              (accessor) => accessor.deltaDecorations([], []),
            );
        }),
        0,
      );
    });

    for (final (name, before, edits, after)
        in <(String, Range, List<SingleEditOperation>, Range)>[
          (
            'decorations are updated when inserting one line text before it',
            const Range(1, 2, 3, 2),
            [SingleEditOperation.insert(const Position(1, 1), 'Hallo ')],
            const Range(1, 8, 3, 2),
          ),
          (
            'decorations are updated when inserting one line text before it 2',
            const Range(1, 1, 3, 2),
            [const SingleEditOperation.replace(Range(1, 1, 1, 1), 'Hallo ')],
            const Range(1, 1, 3, 2),
          ),
          (
            'decorations are updated when inserting multiple lines text before it',
            const Range(1, 2, 3, 2),
            [
              SingleEditOperation.insert(
                const Position(1, 1),
                'Hallo\nI\'m inserting multiple\nlines',
              ),
            ],
            const Range(3, 7, 5, 2),
          ),
          (
            'decorations change when inserting text after them',
            const Range(1, 2, 3, 2),
            [SingleEditOperation.insert(const Position(3, 2), 'Hallo')],
            const Range(1, 2, 3, 7),
          ),
          (
            'decorations are updated when inserting text inside',
            const Range(1, 2, 3, 2),
            [SingleEditOperation.insert(const Position(1, 3), 'Hallo ')],
            const Range(1, 2, 3, 2),
          ),
          (
            'decorations are updated when inserting text inside 2',
            const Range(1, 2, 3, 2),
            [SingleEditOperation.insert(const Position(3, 1), 'Hallo ')],
            const Range(1, 2, 3, 8),
          ),
          (
            'decorations are updated when inserting text inside 3',
            const Range(1, 1, 2, 16),
            [SingleEditOperation.insert(const Position(2, 2), '\n')],
            const Range(1, 1, 3, 15),
          ),
          (
            'decorations are updated when inserting multiple lines text inside',
            const Range(1, 2, 3, 2),
            [
              SingleEditOperation.insert(
                const Position(1, 3),
                'Hallo\nI\'m inserting multiple\nlines',
              ),
            ],
            const Range(1, 2, 5, 2),
          ),
          (
            'decorations are updated when deleting one line text before it',
            const Range(1, 2, 3, 2),
            [const SingleEditOperation.delete(Range(1, 1, 1, 2))],
            const Range(1, 1, 3, 2),
          ),
          (
            'decorations are updated when deleting multiple lines text before it',
            const Range(2, 2, 3, 2),
            [const SingleEditOperation.delete(Range(1, 1, 2, 1))],
            const Range(1, 2, 2, 2),
          ),
          (
            'decorations are updated when deleting multiple lines text before it 2',
            const Range(2, 3, 3, 2),
            [const SingleEditOperation.delete(Range(1, 1, 2, 2))],
            const Range(1, 2, 2, 2),
          ),
          (
            'decorations are updated when deleting text inside',
            const Range(1, 2, 4, 1),
            [const SingleEditOperation.delete(Range(1, 3, 2, 1))],
            const Range(1, 2, 3, 1),
          ),
          (
            'decorations are updated when deleting text inside 2',
            const Range(1, 2, 4, 1),
            [
              const SingleEditOperation.delete(Range(1, 1, 1, 2)),
              const SingleEditOperation.delete(Range(4, 1, 4, 1)),
            ],
            const Range(1, 1, 4, 1),
          ),
          (
            'decorations are updated when deleting multiple lines text',
            const Range(1, 2, 4, 1),
            [const SingleEditOperation.delete(Range(1, 1, 3, 1))],
            const Range(1, 1, 2, 1),
          ),
        ]) {
      test(name, () {
        add(before, 'myType');
        expectDecorations([(before, 'myType')]);
        model.applyEdits(edits);
        expectDecorations([(after, 'myType')]);
      });
    }

    test('decorations are updated when changing EOL', () {
      for (var i = 1; i <= 9; i++) {
        add(Range(1, 1 + i, 4, 1), 'myType$i');
      }
      final insert = SingleEditOperation.insert(const Position(1, 1), 'x');
      model
        ..applyEdits([insert])
        ..setEol(.crlf)
        ..applyEdits([insert]);
      expectDecorations([
        for (var i = 1; i <= 9; i++) (Range(1, 3 + i, 4, 1), 'myType$i'),
      ]);
    });

    test('an apparently simple edit', () {
      add(const Range(1, 2, 4, 1), 'myType1');
      model.applyEdits([
        const SingleEditOperation.replace(Range(1, 14, 2, 1), 'x'),
      ]);
      expectDecorations([(const Range(1, 2, 3, 1), 'myType1')]);
    });

    test(
      'removeAllDecorationsWithOwnerId can be called after model dispose',
      () {
        createTextModel('asd')
          ..dispose()
          ..removeAllDecorationsWithOwnerId(1);
      },
    );

    test('removeAllDecorationsWithOwnerId works', () {
      model
        ..deltaDecorations([], [
          decorate(const Range(1, 2, 4, 1), className: 'myType1'),
        ], ownerId: 1)
        ..removeAllDecorationsWithOwnerId(1);
      expect(model.getAllDecorations(), isEmpty);
    });
  });

  group('decorations and editing', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    void registerTests(List<_Case> cases) {
      for (final (name, range, edit, text, expected) in cases) {
        test(name, () {
          for (final (forceMoveMarkers, ranges) in [
            (false, expected[0]),
            (true, expected[1]),
          ]) {
            for (final stickiness in TrackedRangeStickiness.values) {
              final model = createTextModel(
                'My First Line\nMy Second Line\nThird Line',
              );
              final [id] = model.deltaDecorations(const [], [
                decorate(range, stickiness: stickiness),
              ]);
              model.applyEdits([
                SingleEditOperation(
                  range: edit,
                  text: text,
                  forceMoveMarkers: forceMoveMarkers,
                ),
              ]);
              expect(
                model.getDecorationRange(id),
                ranges[stickiness.index],
                reason: '$stickiness, forceMoveMarkers: $forceMoveMarkers',
              );
              model.dispose();
            }
          }
        });
      }
    }

    group('insert', () {
      group('collapsed dec', () {
        registerTests([
          (
            'before',
            const Range(1, 4, 1, 4),
            const Range(1, 3, 1, 3),
            'xx',
            [
              [
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
              ],
              [
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
              ],
            ],
          ),
          (
            'equal',
            const Range(1, 4, 1, 4),
            const Range(1, 4, 1, 4),
            'xx',
            [
              [
                const Range(1, 4, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 4, 1, 4),
                const Range(1, 6, 1, 6),
              ],
              [
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
              ],
            ],
          ),
          (
            'after',
            const Range(1, 4, 1, 4),
            const Range(1, 5, 1, 5),
            'xx',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
            ],
          ),
        ]);
      });
      group('non-collapsed dec', () {
        registerTests([
          (
            'before',
            const Range(1, 4, 1, 9),
            const Range(1, 3, 1, 3),
            'xx',
            [
              [
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
              ],
              [
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
              ],
            ],
          ),
          (
            'start',
            const Range(1, 4, 1, 9),
            const Range(1, 4, 1, 4),
            'xx',
            [
              [
                const Range(1, 4, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 6, 1, 11),
              ],
              [
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
              ],
            ],
          ),
          (
            'inside',
            const Range(1, 4, 1, 9),
            const Range(1, 5, 1, 5),
            'xx',
            [
              [
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
              ],
              [
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
              ],
            ],
          ),
          (
            'end',
            const Range(1, 4, 1, 9),
            const Range(1, 9, 1, 9),
            'xx',
            [
              [
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 11),
              ],
              [
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
              ],
            ],
          ),
          (
            'after',
            const Range(1, 4, 1, 9),
            const Range(1, 10, 1, 10),
            'xx',
            [
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
            ],
          ),
        ]);
      });
    });

    group('delete', () {
      group('collapsed dec', () {
        registerTests([
          (
            'edit.end < range.start',
            const Range(1, 4, 1, 4),
            const Range(1, 1, 1, 3),
            '',
            [
              [
                const Range(1, 2, 1, 2),
                const Range(1, 2, 1, 2),
                const Range(1, 2, 1, 2),
                const Range(1, 2, 1, 2),
              ],
              [
                const Range(1, 2, 1, 2),
                const Range(1, 2, 1, 2),
                const Range(1, 2, 1, 2),
                const Range(1, 2, 1, 2),
              ],
            ],
          ),
          (
            'edit.end <= range.start',
            const Range(1, 4, 1, 4),
            const Range(1, 2, 1, 4),
            '',
            [
              [
                const Range(1, 2, 1, 2),
                const Range(1, 2, 1, 2),
                const Range(1, 2, 1, 2),
                const Range(1, 2, 1, 2),
              ],
              [
                const Range(1, 2, 1, 2),
                const Range(1, 2, 1, 2),
                const Range(1, 2, 1, 2),
                const Range(1, 2, 1, 2),
              ],
            ],
          ),
          (
            'edit.start < range.start && edit.end > range.end',
            const Range(1, 4, 1, 4),
            const Range(1, 3, 1, 5),
            '',
            [
              [
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
              ],
              [
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
              ],
            ],
          ),
          (
            'edit.start >= range.end',
            const Range(1, 4, 1, 4),
            const Range(1, 4, 1, 6),
            '',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
            ],
          ),
          (
            'edit.start > range.end',
            const Range(1, 4, 1, 4),
            const Range(1, 5, 1, 7),
            '',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
            ],
          ),
        ]);
      });
      group('non-collapsed dec', () {
        registerTests([
          (
            'edit.end < range.start',
            const Range(1, 4, 1, 9),
            const Range(1, 1, 1, 3),
            '',
            [
              [
                const Range(1, 2, 1, 7),
                const Range(1, 2, 1, 7),
                const Range(1, 2, 1, 7),
                const Range(1, 2, 1, 7),
              ],
              [
                const Range(1, 2, 1, 7),
                const Range(1, 2, 1, 7),
                const Range(1, 2, 1, 7),
                const Range(1, 2, 1, 7),
              ],
            ],
          ),
          (
            'edit.end <= range.start',
            const Range(1, 4, 1, 9),
            const Range(1, 2, 1, 4),
            '',
            [
              [
                const Range(1, 2, 1, 7),
                const Range(1, 2, 1, 7),
                const Range(1, 2, 1, 7),
                const Range(1, 2, 1, 7),
              ],
              [
                const Range(1, 2, 1, 7),
                const Range(1, 2, 1, 7),
                const Range(1, 2, 1, 7),
                const Range(1, 2, 1, 7),
              ],
            ],
          ),
          (
            'edit.start < range.start && edit.end < range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 3, 1, 5),
            '',
            [
              [
                const Range(1, 3, 1, 7),
                const Range(1, 3, 1, 7),
                const Range(1, 3, 1, 7),
                const Range(1, 3, 1, 7),
              ],
              [
                const Range(1, 3, 1, 7),
                const Range(1, 3, 1, 7),
                const Range(1, 3, 1, 7),
                const Range(1, 3, 1, 7),
              ],
            ],
          ),
          (
            'edit.start < range.start && edit.end == range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 3, 1, 9),
            '',
            [
              [
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
              ],
              [
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
              ],
            ],
          ),
          (
            'edit.start < range.start && edit.end > range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 3, 1, 10),
            '',
            [
              [
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
              ],
              [
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
              ],
            ],
          ),
          (
            'edit.start == range.start && edit.end < range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 4, 1, 6),
            '',
            [
              [
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
              ],
              [
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
              ],
            ],
          ),
          (
            'edit.start == range.start && edit.end == range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 4, 1, 9),
            '',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
            ],
          ),
          (
            'edit.start == range.start && edit.end > range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 4, 1, 10),
            '',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
            ],
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end < range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 5, 1, 7),
            '',
            [
              [
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
              ],
              [
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
              ],
            ],
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end == range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 5, 1, 9),
            '',
            [
              [
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
              ],
              [
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
              ],
            ],
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end > range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 5, 1, 10),
            '',
            [
              [
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
              ],
              [
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
              ],
            ],
          ),
          (
            'edit.start == range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 9, 1, 11),
            '',
            [
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
            ],
          ),
          (
            'edit.start > range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 10, 1, 11),
            '',
            [
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
            ],
          ),
        ]);
      });
    });

    group('replace short', () {
      group('collapsed dec', () {
        registerTests([
          (
            'edit.end < range.start',
            const Range(1, 4, 1, 4),
            const Range(1, 1, 1, 3),
            'c',
            [
              [
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
              ],
              [
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
              ],
            ],
          ),
          (
            'edit.end <= range.start',
            const Range(1, 4, 1, 4),
            const Range(1, 2, 1, 4),
            'c',
            [
              [
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
              ],
              [
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
                const Range(1, 3, 1, 3),
              ],
            ],
          ),
          (
            'edit.start < range.start && edit.end > range.end',
            const Range(1, 4, 1, 4),
            const Range(1, 3, 1, 5),
            'c',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
            ],
          ),
          (
            'edit.start >= range.end',
            const Range(1, 4, 1, 4),
            const Range(1, 4, 1, 6),
            'c',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 5, 1, 5),
                const Range(1, 5, 1, 5),
                const Range(1, 5, 1, 5),
                const Range(1, 5, 1, 5),
              ],
            ],
          ),
          (
            'edit.start > range.end',
            const Range(1, 4, 1, 4),
            const Range(1, 5, 1, 7),
            'c',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
            ],
          ),
        ]);
      });
      group('non-collapsed dec', () {
        registerTests([
          (
            'edit.end < range.start',
            const Range(1, 4, 1, 9),
            const Range(1, 1, 1, 3),
            'c',
            [
              [
                const Range(1, 3, 1, 8),
                const Range(1, 3, 1, 8),
                const Range(1, 3, 1, 8),
                const Range(1, 3, 1, 8),
              ],
              [
                const Range(1, 3, 1, 8),
                const Range(1, 3, 1, 8),
                const Range(1, 3, 1, 8),
                const Range(1, 3, 1, 8),
              ],
            ],
          ),
          (
            'edit.end <= range.start',
            const Range(1, 4, 1, 9),
            const Range(1, 2, 1, 4),
            'c',
            [
              [
                const Range(1, 3, 1, 8),
                const Range(1, 3, 1, 8),
                const Range(1, 3, 1, 8),
                const Range(1, 3, 1, 8),
              ],
              [
                const Range(1, 3, 1, 8),
                const Range(1, 3, 1, 8),
                const Range(1, 3, 1, 8),
                const Range(1, 3, 1, 8),
              ],
            ],
          ),
          (
            'edit.start < range.start && edit.end < range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 3, 1, 5),
            'c',
            [
              [
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
              ],
              [
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
              ],
            ],
          ),
          (
            'edit.start < range.start && edit.end == range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 3, 1, 9),
            'c',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
            ],
          ),
          (
            'edit.start < range.start && edit.end > range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 3, 1, 10),
            'c',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
            ],
          ),
          (
            'edit.start == range.start && edit.end < range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 4, 1, 6),
            'c',
            [
              [
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
              ],
              [
                const Range(1, 5, 1, 8),
                const Range(1, 5, 1, 8),
                const Range(1, 5, 1, 8),
                const Range(1, 5, 1, 8),
              ],
            ],
          ),
          (
            'edit.start == range.start && edit.end == range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 4, 1, 9),
            'c',
            [
              [
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
              ],
              [
                const Range(1, 5, 1, 5),
                const Range(1, 5, 1, 5),
                const Range(1, 5, 1, 5),
                const Range(1, 5, 1, 5),
              ],
            ],
          ),
          (
            'edit.start == range.start && edit.end > range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 4, 1, 10),
            'c',
            [
              [
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
                const Range(1, 4, 1, 5),
              ],
              [
                const Range(1, 5, 1, 5),
                const Range(1, 5, 1, 5),
                const Range(1, 5, 1, 5),
                const Range(1, 5, 1, 5),
              ],
            ],
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end < range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 5, 1, 7),
            'c',
            [
              [
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
              ],
              [
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
              ],
            ],
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end == range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 5, 1, 9),
            'c',
            [
              [
                const Range(1, 4, 1, 6),
                const Range(1, 4, 1, 6),
                const Range(1, 4, 1, 6),
                const Range(1, 4, 1, 6),
              ],
              [
                const Range(1, 4, 1, 6),
                const Range(1, 4, 1, 6),
                const Range(1, 4, 1, 6),
                const Range(1, 4, 1, 6),
              ],
            ],
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end > range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 5, 1, 10),
            'c',
            [
              [
                const Range(1, 4, 1, 6),
                const Range(1, 4, 1, 6),
                const Range(1, 4, 1, 6),
                const Range(1, 4, 1, 6),
              ],
              [
                const Range(1, 4, 1, 6),
                const Range(1, 4, 1, 6),
                const Range(1, 4, 1, 6),
                const Range(1, 4, 1, 6),
              ],
            ],
          ),
          (
            'edit.start == range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 9, 1, 11),
            'c',
            [
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
              [
                const Range(1, 4, 1, 10),
                const Range(1, 4, 1, 10),
                const Range(1, 4, 1, 10),
                const Range(1, 4, 1, 10),
              ],
            ],
          ),
          (
            'edit.start > range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 10, 1, 11),
            'c',
            [
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
            ],
          ),
        ]);
      });
    });

    group('replace long', () {
      group('collapsed dec', () {
        registerTests([
          (
            'edit.end < range.start',
            const Range(1, 4, 1, 4),
            const Range(1, 1, 1, 3),
            'cccc',
            [
              [
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
              ],
              [
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
              ],
            ],
          ),
          (
            'edit.end <= range.start',
            const Range(1, 4, 1, 4),
            const Range(1, 2, 1, 4),
            'cccc',
            [
              [
                const Range(1, 4, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 4, 1, 4),
                const Range(1, 6, 1, 6),
              ],
              [
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
                const Range(1, 6, 1, 6),
              ],
            ],
          ),
          (
            'edit.start < range.start && edit.end > range.end',
            const Range(1, 4, 1, 4),
            const Range(1, 3, 1, 5),
            'cccc',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 7, 1, 7),
                const Range(1, 7, 1, 7),
                const Range(1, 7, 1, 7),
                const Range(1, 7, 1, 7),
              ],
            ],
          ),
          (
            'edit.start >= range.end',
            const Range(1, 4, 1, 4),
            const Range(1, 4, 1, 6),
            'cccc',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 8, 1, 8),
                const Range(1, 8, 1, 8),
                const Range(1, 8, 1, 8),
                const Range(1, 8, 1, 8),
              ],
            ],
          ),
          (
            'edit.start > range.end',
            const Range(1, 4, 1, 4),
            const Range(1, 5, 1, 7),
            'cccc',
            [
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
              [
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
                const Range(1, 4, 1, 4),
              ],
            ],
          ),
        ]);
      });
      group('non-collapsed dec', () {
        registerTests([
          (
            'edit.end < range.start',
            const Range(1, 4, 1, 9),
            const Range(1, 1, 1, 3),
            'cccc',
            [
              [
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
              ],
              [
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
              ],
            ],
          ),
          (
            'edit.end <= range.start',
            const Range(1, 4, 1, 9),
            const Range(1, 2, 1, 4),
            'cccc',
            [
              [
                const Range(1, 4, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 6, 1, 11),
              ],
              [
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
                const Range(1, 6, 1, 11),
              ],
            ],
          ),
          (
            'edit.start < range.start && edit.end < range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 3, 1, 5),
            'cccc',
            [
              [
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
              ],
              [
                const Range(1, 7, 1, 11),
                const Range(1, 7, 1, 11),
                const Range(1, 7, 1, 11),
                const Range(1, 7, 1, 11),
              ],
            ],
          ),
          (
            'edit.start < range.start && edit.end == range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 3, 1, 9),
            'cccc',
            [
              [
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
              ],
              [
                const Range(1, 7, 1, 7),
                const Range(1, 7, 1, 7),
                const Range(1, 7, 1, 7),
                const Range(1, 7, 1, 7),
              ],
            ],
          ),
          (
            'edit.start < range.start && edit.end > range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 3, 1, 10),
            'cccc',
            [
              [
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
                const Range(1, 4, 1, 7),
              ],
              [
                const Range(1, 7, 1, 7),
                const Range(1, 7, 1, 7),
                const Range(1, 7, 1, 7),
                const Range(1, 7, 1, 7),
              ],
            ],
          ),
          (
            'edit.start == range.start && edit.end < range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 4, 1, 6),
            'cccc',
            [
              [
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
              ],
              [
                const Range(1, 8, 1, 11),
                const Range(1, 8, 1, 11),
                const Range(1, 8, 1, 11),
                const Range(1, 8, 1, 11),
              ],
            ],
          ),
          (
            'edit.start == range.start && edit.end == range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 4, 1, 9),
            'cccc',
            [
              [
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
              ],
              [
                const Range(1, 8, 1, 8),
                const Range(1, 8, 1, 8),
                const Range(1, 8, 1, 8),
                const Range(1, 8, 1, 8),
              ],
            ],
          ),
          (
            'edit.start == range.start && edit.end > range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 4, 1, 10),
            'cccc',
            [
              [
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
                const Range(1, 4, 1, 8),
              ],
              [
                const Range(1, 8, 1, 8),
                const Range(1, 8, 1, 8),
                const Range(1, 8, 1, 8),
                const Range(1, 8, 1, 8),
              ],
            ],
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end < range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 5, 1, 7),
            'cccc',
            [
              [
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
              ],
              [
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
                const Range(1, 4, 1, 11),
              ],
            ],
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end == range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 5, 1, 9),
            'cccc',
            [
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
            ],
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end > range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 5, 1, 10),
            'cccc',
            [
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
            ],
          ),
          (
            'edit.start == range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 9, 1, 11),
            'cccc',
            [
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
              [
                const Range(1, 4, 1, 13),
                const Range(1, 4, 1, 13),
                const Range(1, 4, 1, 13),
                const Range(1, 4, 1, 13),
              ],
            ],
          ),
          (
            'edit.start > range.end',
            const Range(1, 4, 1, 9),
            const Range(1, 10, 1, 11),
            'cccc',
            [
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
              [
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
                const Range(1, 4, 1, 9),
              ],
            ],
          ),
        ]);
      });
    });
  });

  group('deltaDecorations', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    (String, Range) decoration(
      String id,
      int startLineNumber,
      int startColumn,
      int endLineNumber,
      int endColumn,
    ) => (id, Range(startLineNumber, startColumn, endLineNumber, endColumn));

    TextModel create(String text) {
      final model = createTextModel(text);
      addTearDown(model.dispose);
      return model;
    }

    List<ModelDeltaDecoration> toModel(List<(String, Range)> decorations) => [
      for (final (id, range) in decorations) decorate(range, className: id),
    ];

    void testDeltaDecorations(
      List<String> text,
      List<(String, Range)> decorations,
      List<(String, Range)> newDecorations,
    ) {
      final model = create(text.join('\n'));
      List<(String, Range)> read(List<String> ids) => [
        for (final id in ids)
          (
            model.getDecorationOptions(id)!.className!,
            model.getDecorationRange(id)!,
          ),
      ];

      final initialIds = model.deltaDecorations([], toModel(decorations));
      expect(model.getAllDecorations(), hasLength(decorations.length));
      expect(read(initialIds), decorations);

      final newIds = model.deltaDecorations(
        initialIds,
        toModel(newDecorations),
      );
      expect(model.getAllDecorations(), hasLength(newDecorations.length));
      // Upstream compares the old ones again.
      expect(read(newIds), newDecorations);
    }

    test('result respects input', () {
      final model = create('Hello world,\nHow are you?');
      final ids = model.deltaDecorations(
        [],
        toModel([decoration('a', 1, 1, 1, 12), decoration('b', 2, 1, 2, 13)]),
      );
      expect(ids.map(model.getDecorationRange), [
        const Range(1, 1, 1, 12),
        const Range(2, 1, 2, 13),
      ]);
    });

    test('deltaDecorations 1', () {
      testDeltaDecorations(
        [
          'This is a text',
          'That has multiple lines',
          'And is very friendly',
          'Towards testing',
        ],
        [
          decoration('a', 1, 1, 1, 2),
          decoration('b', 1, 1, 1, 15),
          decoration('c', 1, 1, 2, 1),
          decoration('d', 1, 1, 2, 24),
          decoration('e', 2, 1, 2, 24),
          decoration('f', 2, 1, 4, 16),
        ],
        [
          decoration('x', 1, 1, 1, 2),
          decoration('b', 1, 1, 1, 15),
          decoration('c', 1, 1, 2, 1),
          decoration('d', 1, 1, 2, 24),
          decoration('e', 2, 1, 2, 21),
          decoration('f', 2, 17, 4, 16),
        ],
      );
    });

    test('deltaDecorations 2', () {
      testDeltaDecorations(
        [
          'This is a text',
          'That has multiple lines',
          'And is very friendly',
          'Towards testing',
        ],
        [
          decoration('a', 1, 1, 1, 2),
          decoration('b', 1, 2, 1, 3),
          decoration('c', 1, 3, 1, 4),
          decoration('d', 1, 4, 1, 5),
          decoration('e', 1, 5, 1, 6),
        ],
        [
          decoration('a', 1, 2, 1, 3),
          decoration('b', 1, 3, 1, 4),
          decoration('c', 1, 4, 1, 5),
          decoration('d', 1, 5, 1, 6),
        ],
      );
    });

    test('deltaDecorations 3', () {
      testDeltaDecorations(
        [
          'This is a text',
          'That has multiple lines',
          'And is very friendly',
          'Towards testing',
        ],
        [
          decoration('a', 1, 1, 1, 2),
          decoration('b', 1, 2, 1, 3),
          decoration('c', 1, 3, 1, 4),
          decoration('d', 1, 4, 1, 5),
          decoration('e', 1, 5, 1, 6),
        ],
        [],
      );
    });

    test(
      "issue #4317: editor.setDecorations doesn't update the hover message",
      () {
        final model = create('Hello world!');
        ModelDeltaDecoration withHover(String message) => ModelDeltaDecoration(
          range: const Range(1, 1, 100, 1),
          options: ModelDecorationOptions(
            description: 'test',
            hoverMessage: [MarkdownString(message)],
          ),
        );
        var ids = model.deltaDecorations([], [withHover('hello1')]);
        ids = model.deltaDecorations(ids, [withHover('hello2')]);
        expect(
          model.getDecorationOptions(ids.single)!.hoverMessage!.single.value,
          'hello2',
        );
      },
    );

    test(
      'hover copy content survives decoration updates and can be cleared',
      () {
        final model = create('Hello world!');
        ModelDecorationOptions options([String? copyContent]) =>
            ModelDecorationOptions(
              description: 'test',
              hoverMessage: const [MarkdownString('Follow link')],
              hoverMessageCopyContent: copyContent,
            );
        final [id] = model.deltaDecorations([], [
          ModelDeltaDecoration(
            range: const Range(1, 1, 1, 5),
            options: options('https://example.com'),
          ),
        ]);
        String? copyContent() =>
            model.getDecorationOptions(id)!.hoverMessageCopyContent;
        expect(copyContent(), 'https://example.com');
        model.changeDecorations(
          (accessor) => accessor.changeDecorationOptions(id, options('')),
        );
        expect(copyContent(), '');
        model.changeDecorations(
          (accessor) => accessor.changeDecorationOptions(id, options()),
        );
        expect(copyContent(), isNull);
      },
    );

    test("model doesn't get confused with individual tracked ranges", () {
      final model = create('Hello world,\nHow are you?');
      final trackedRangeId = model.changeDecorations(
        (accessor) => accessor.addDecoration(
          const Range(1, 1, 1, 1),
          decorate(const Range(1, 1, 1, 1)).options,
        ),
      )!;
      model.changeDecorations(
        (accessor) => accessor.removeDecoration(trackedRangeId),
      );

      final decorations = toModel([
        decoration('a', 1, 1, 1, 12),
        decoration('b', 2, 1, 2, 13),
      ]);
      var ids = <String>[];
      for (var i = 0; i < 2; i++) {
        ids = model.deltaDecorations(ids, decorations);
        expect(ids.map(model.getDecorationRange), [
          const Range(1, 1, 1, 12),
          const Range(2, 1, 2, 13),
        ]);
      }
    });

    test("issue #16922: Clicking on link doesn't seem to do anything", () {
      final model = create('Hello world,\nHow are you?\nFine.\nGood.')
        ..deltaDecorations([], [
          decorate(const Range(1, 1, 1, 1), className: '1'),
          decorate(const Range(1, 13, 1, 13), className: '2'),
          decorate(const Range(2, 1, 2, 1), className: '3'),
          decorate(const Range(2, 1, 2, 4), className: '4'),
          decorate(const Range(2, 8, 2, 13), className: '5'),
          decorate(const Range(3, 1, 4, 6), className: '6'),
          decorate(const Range(1, 1, 3, 6), className: 'x1'),
          decorate(const Range(2, 5, 2, 8), className: 'x2'),
          decorate(const Range(1, 1, 2, 8), className: 'x3'),
          decorate(const Range(2, 5, 3, 1), className: 'x4'),
        ]);
      expect(
        [
          for (final decoration in model.getDecorationsInRange(
            const Range(2, 6, 2, 6),
          ))
            decoration.options.className!,
        ]..sort(),
        ['x1', 'x2', 'x3', 'x4'],
      );
    });

    test('issue #41492: URL highlighting persists after pasting over url', () {
      final model = create('My First Line');
      final [id] = model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(1, 2, 1, 14),
          options: ModelDecorationOptions(
            description: 'test',
            stickiness: .neverGrowsWhenTypingAtEdges,
            collapseOnReplaceEdit: true,
          ),
        ),
      ]);
      model.applyEdits([
        const SingleEditOperation(
          range: Range(1, 1, 1, 14),
          text: 'Some new text that is longer than the previous one',
          forceMoveMarkers: false,
        ),
      ]);
      expect(model.getDecorationRange(id), const Range(1, 1, 1, 1));
    });
  });
}
