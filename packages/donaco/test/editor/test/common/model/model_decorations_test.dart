// Upstream: src/vs/editor/test/common/model/modelDecorations.test.ts
import 'dart:collection';
import 'dart:math';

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

    group('many at once give the same as one after the other, '
        'not in upstream:', () {
      final kinds = [
        ModelDecorationOptions(description: 'test', className: 'plain'),
        ModelDecorationOptions(
          description: 'test',
          className: 'ruler',
          overviewRuler: ModelDecorationOverviewRulerOptions(
            color: FixedDecorationColor(.fromHex('#ff0000')),
          ),
        ),
        ModelDecorationOptions(
          description: 'test',
          className: 'text',
          after: const InjectedTextOptions(content: 'x'),
        ),
        ModelDecorationOptions(
          description: 'test',
          className: 'height',
          lineHeight: 40,
        ),
      ];

      /// A model that writes down what it tells.
      (TextModel, List<Object?>) createAndListen() {
        final model = create('some words of text\n' * 40);
        final log = <Object?>[];
        final listeners = [
          model.onDidChangeDecorations.listen(
            (event) => log.add((
              event.affectsMinimap,
              event.affectsOverviewRuler,
              event.affectsGlyphMargin,
              event.affectsLineNumber,
            )),
          ),
          model.onDidChangeLineHeight.listen(
            (event) => log.add([
              for (final change in event.changes)
                (
                  change.decorationId.split(';').last,
                  change.lineNumber,
                  change.lineHeightMultiplier,
                ),
            ]),
          ),
        ];
        for (final listener in listeners) {
          addTearDown(listener.dispose);
        }
        return (model, log);
      }

      /// What `deltaDecorations` does, with a call for each decoration.
      List<String> oneByOne(
        TextModel model,
        List<String> oldIds,
        List<ModelDeltaDecoration> decorations, {
        bool deletesTheRest = true,
      }) {
        final result = <String>[];
        model.changeDecorations((accessor) {
          var next = 0;
          List<String> takeOldId() {
            while (next < oldIds.length) {
              final id = oldIds[next++];
              if (model.getDecorationOptions(id) != null) {
                return [id];
              }
            }
            return const [];
          }

          for (final decoration in decorations) {
            result.addAll(accessor.deltaDecorations(takeOldId(), [decoration]));
          }
          while (deletesTheRest && next < oldIds.length) {
            if (takeOldId() case final id when id.isNotEmpty) {
              accessor.deltaDecorations(id, const []);
            }
          }
        });
        return result;
      }

      List<Object?> read(TextModel model) => [
        for (final it in model.getAllDecorations())
          (it.id.split(';').last, it.range, it.options.className),
      ];

      test('with random decorations and edits', () {
        final random = Random(1);
        for (var round = 0; round < 60; round++) {
          final (many, manyLog) = createAndListen();
          final (single, singleLog) = createAndListen();
          var manyIds = <String>[];
          var singleIds = <String>[];
          final isSorted = random.nextBool();

          List<ModelDeltaDecoration> decorations(int count) {
            final offsets = [
              for (var i = 0; i < count; i++) random.nextInt(700),
            ];
            if (isSorted) {
              offsets.sort();
            }
            return [
              for (final offset in offsets)
                ModelDeltaDecoration(
                  range: .fromPositions(
                    many.getPositionAt(offset),
                    many.getPositionAt(offset + random.nextInt(3)),
                  ),
                  options: kinds[random.nextInt(round.isEven ? 1 : 4)],
                ),
            ];
          }

          void change(int count, {bool withStrangeIds = false}) {
            final fresh = decorations(count);
            List<String> old(List<String> ids) => withStrangeIds
                ? ['none', ...ids, ids[3], ids[90], ids[3]]
                : ids;
            manyLog.clear();
            singleLog.clear();
            manyIds = many.deltaDecorations(old(manyIds), fresh);
            singleIds = oneByOne(single, old(singleIds), fresh);
            expect(read(many), read(single));
            expect(
              [for (final id in manyIds) id.split(';').last],
              [for (final id in singleIds) id.split(';').last],
            );
            expect(manyLog, singleLog);
          }

          final others = decorations(random.nextInt(60));
          many.deltaDecorations(const [], others, ownerId: 7);
          single.deltaDecorations(const [], others, ownerId: 7);
          change(100 + random.nextInt(60));
          for (final model in [many, single]) {
            model.applyEdits([
              for (var line = 3; line < 30; line += 9)
                SingleEditOperation(
                  range: Range(line, 2, line + 1, 4),
                  text: 'abc' * (line % 4),
                ),
            ]);
          }
          change(100 + random.nextInt(60));
          // more than there were, fewer, and none
          change(170);
          change(110);
          change(100 + random.nextInt(60), withStrangeIds: true);
          change(0);
        }
      });

      test('when those of one pass stay in the next one', () {
        List<ModelDeltaDecoration> decorations(int count, int column) => [
          for (var i = 0; i < count; i++)
            ModelDeltaDecoration(
              range: Range(i % 40 + 1, column + i % 7, i % 40 + 1, column + 8),
              options: kinds[i % 4],
            ),
        ];
        // How many of those before go each time, or change their place
        for (final leaving in [0, 20]) {
          final (many, manyLog) = createAndListen();
          final (single, singleLog) = createAndListen();
          var manyIds = <String>[];
          var singleIds = <String>[];
          // Each time at least 3 for each one that stays
          for (final (count, column) in [(120, 1), (400, 3), (1600, 5)]) {
            manyLog.clear();
            singleLog.clear();
            final fresh = decorations(count, column);
            manyIds = many.deltaDecorations([...manyIds.take(leaving)], fresh);
            singleIds = oneByOne(single, [...singleIds.take(leaving)], fresh);
            expect(read(many), read(single));
            expect(manyLog, singleLog);
          }
          expect(many.getAllDecorations(), hasLength(2120 - 2 * leaving));
        }
      });

      test('when an error comes in the middle', () {
        final (many, _) = createAndListen();
        final (single, _) = createAndListen();
        final decorations = [
          for (var i = 0; i < 120; i++)
            ModelDeltaDecoration(
              range: Range(i ~/ 4 + 1, 1, i ~/ 4 + 1, 3),
              options: kinds[i % 4],
            ),
        ];
        final manyIds = many.deltaDecorations(const [], decorations);
        final singleIds = single.deltaDecorations(const [], decorations);
        Iterable<ModelDeltaDecoration> moved(int count) => [
          for (var i = 0; i < count; i++)
            ModelDeltaDecoration(
              range: Range(40 - i ~/ 4, 2, 40 - i ~/ 4, 2),
              options: kinds[i % 3],
            ),
        ];
        expect(
          () => many.deltaDecorations(
            manyIds,
            _LazyList(
              120,
              (i) => i < 50 ? moved(50).elementAt(i) : throw StateError('$i'),
            ),
          ),
          throwsStateError,
        );
        oneByOne(single, singleIds, [...moved(50)], deletesTheRest: false);
        expect(read(many), read(single));
      });

      test('when the model is read, edited and changed in the middle', () {
        for (final what in <Object? Function(TextModel, String)>[
          (model, id) => model.getDecorationRange(id),
          (model, id) => model.getDecorationOptions(id),
          (model, _) => model.getAllDecorations().length,
          (model, _) => model.getLineDecorations(3).length,
          (model, id) => model.changeDecorations((accessor) {
            accessor.changeDecoration(id, const Range(5, 1, 6, 2));
            return 'moved';
          }),
          (model, id) => model.changeDecorations((accessor) {
            accessor.changeDecorationOptions(id, kinds[1]);
            return 'changed';
          }),
          (model, _) {
            model.applyEdits([
              const SingleEditOperation(range: Range(2, 3, 3, 1), text: 'x'),
            ]);
            return null;
          },
          (model, _) {
            model.setEol(.crlf);
            return null;
          },
        ]) {
          final (many, _) = createAndListen();
          final (single, _) = createAndListen();
          final seen = <(int, Object?)>[];
          List<ModelDeltaDecoration> decorations(
            TextModel model,
            List<String> ids,
          ) => _LazyList(150, (i) {
            // before and behind the place of the change
            if (ids.isNotEmpty && i % 40 == 20) {
              seen.add((i, what(model, ids[i - 5])));
              seen.add((i, what(model, ids[i + 5])));
            }
            return ModelDeltaDecoration(
              range: Range(i ~/ 4 + 1, 1 + i % 3, i ~/ 4 + 1, 3 + ids.length),
              options: kinds[(i + ids.length) % 4],
            );
          });
          final manyIds = many.deltaDecorations([], decorations(many, []));
          many.deltaDecorations(manyIds, decorations(many, manyIds));
          final manySeen = [...seen];
          seen.clear();
          final singleIds = single.deltaDecorations(
            [],
            decorations(single, []),
          );
          oneByOne(single, singleIds, decorations(single, singleIds));
          expect(manySeen, seen);
          expect(seen, hasLength(8));
          expect(read(many), read(single));
          expect(many.getValue(), single.getValue());
        }
      });

      test('when a listener reads them', () {
        final decorations = [
          for (var i = 0; i < 120; i++)
            ModelDeltaDecoration(
              range: Range(i ~/ 4 + 1, 1, i ~/ 4 + 1, 3),
              options: kinds[i % 4],
            ),
        ];
        final [many, single] = [
          for (final change in [
            (
              TextModel model,
              List<String> ids,
              List<ModelDeltaDecoration> it,
            ) => model.deltaDecorations(ids, it),
            oneByOne,
          ])
            () {
              final (model, _) = createAndListen();
              final seen = <Object?>[];
              final listener = model.onDidChangeDecorations.listen(
                (_) => seen.add(read(model)),
              );
              addTearDown(listener.dispose);
              change(model, change(model, [], decorations), []);
              return seen;
            }(),
        ];
        expect(many, single);
        expect(many.first, hasLength(120));
        expect(many.last, isEmpty);
      });

      test('after any edit, which leaves them in their order', () {
        final random = Random(1);
        for (var round = 0; round < 60; round++) {
          final model = create('some words\r\nof text\r\n' * 8);
          Range randomRange() {
            final length = model.getValueLength();
            final start = random.nextInt(length + 1);
            final end = min(length, start + random.nextInt(9));
            return Range.fromPositions(
              model.getPositionAt(start),
              model.getPositionAt(end),
            );
          }

          List<ModelDeltaDecoration> decorations(int count) => [
            for (var i = 0; i < count; i++)
              ModelDeltaDecoration(
                range: randomRange(),
                options: ModelDecorationOptions(
                  description: 'test',
                  stickiness: TrackedRangeStickiness.values[i % 4],
                  collapseOnReplaceEdit: i % 5 == 0,
                ),
              ),
          ];
          model.deltaDecorations([], decorations(40));
          for (var step = 0; step < 25; step++) {
            switch (random.nextInt(8)) {
              case 0:
                model.undo();
              case 1:
                model.redo();
              case 2 when round.isEven:
                model.setEol(random.nextBool() ? .lf : .crlf);
              default:
                model.pushEditOperations(null, [
                  SingleEditOperation(
                    range: randomRange(),
                    text: const [
                      '', '', 'a', '\n', '\r\n', 'ab\r\ncd', '\r\n\r\n', //
                    ][random.nextInt(7)],
                    forceMoveMarkers: random.nextBool(),
                  ),
                ], (_) => null);
            }
            // An assert in the model checks the order of all trees here.
            final before = read(model);
            model.deltaDecorations(
              model.deltaDecorations([], decorations(120)),
              [],
            );
            expect(read(model), before);
          }
        }
      });

      test('when another line ending has changed their order', () {
        TextModel make() {
          final model = create('abcdefgh\r\n${'line\r\n' * 5}');
          ModelDeltaDecoration decoration(Range range) => ModelDeltaDecoration(
            range: range,
            options: ModelDecorationOptions(
              description: 'test',
              className: '$range',
              stickiness: .neverGrowsWhenTypingAtEdges,
            ),
          );
          model
            ..deltaDecorations([], [
              decoration(const Range(1, 4, 6, 1)),
              decoration(const Range(1, 5, 1, 6)),
              decoration(const Range(3, 1, 3, 2)),
            ])
            // The first one starts between the two characters of a line ending
            // after that.
            ..applyEdits([
              const SingleEditOperation(
                range: Range(1, 1, 1, 9),
                text: 'xy\r\nz1234',
              ),
            ])
            ..setEol(.lf);
          return model;
        }

        final many = make();
        final single = make();
        final decorations = [
          for (var i = 0; i < 120; i++)
            ModelDeltaDecoration(
              range: i == 0 ? const Range(2, 1, 2, 4) : const Range(5, 1, 5, 2),
              options: kinds[0],
            ),
        ];
        many.deltaDecorations([], decorations);
        oneByOne(single, [], decorations);
        expect(read(many), read(single));
      });
    });
  });
}

/// Makes each element when it is asked for it.
class _LazyList(
  @override final int length,
  final ModelDeltaDecoration Function(int index) _elementAt,
) extends ListBase<ModelDeltaDecoration> {
  @override
  ModelDeltaDecoration operator [](int index) => _elementAt(index);

  @override
  void operator []=(int index, ModelDeltaDecoration value) =>
      throw UnsupportedError('It cannot be changed');

  @override
  set length(int length) => throw UnsupportedError('It cannot be changed');
}
