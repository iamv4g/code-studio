// Upstream: src/vs/editor/test/common/model/intervalTree.test.ts
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/interval_tree.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/rb_tree_base.dart'
    show NodeColor;
import 'package:test/test.dart';

/// Does the same as the tree in a simple way.
class _Oracle {
  final List<_Interval> intervals = [];

  _Interval insert(_Interval interval) {
    intervals.add(interval);
    mergeSort(
      intervals,
      compare: (a, b) => intervalCompare(a.start, a.end, b.start, b.end),
    );
    return interval;
  }

  void delete(_Interval interval) =>
      intervals.removeWhere((other) => identical(other, interval));

  List<(int, int)> search(int start, int end) => [
    for (final interval in intervals)
      if (interval.start <= end && interval.end >= start) interval.offsets,
  ];
}

class _Interval(var int start, var int end) {
  (int, int) get offsets => (start, end);
}

sealed class const _Operation();

class const _Insert(final int begin, final int end) extends _Operation;

class const _Delete(final int id) extends _Operation;

class const _Change(final int id, final int begin, final int end)
    extends _Operation;

class const _Search(final int begin, final int end) extends _Operation;

class _TestState {
  final _Oracle _oracle = _Oracle();
  final IntervalTree _tree = IntervalTree();
  final List<IntervalNode> _treeNodes = [];
  final List<_Interval> _oracleNodes = [];

  void acceptOperation(_Operation operation) {
    switch (operation) {
      case _Insert(:final begin, :final end):
        final node = IntervalNode('', begin, end);
        _treeNodes.add(node);
        _tree.insert(node);
        _oracleNodes.add(_oracle.insert(_Interval(begin, end)));
      case _Delete(:final id):
        _tree.delete(_treeNodes[id]);
        _oracle.delete(_oracleNodes[id]);
      case _Change(:final id, :final begin, :final end):
        final node = _treeNodes[id];
        _tree.delete(node);
        node.reset(begin, end, versionId: 0, range: null);
        _tree.insert(node);

        final interval = _oracleNodes[id];
        _oracle.delete(interval);
        interval
          ..start = begin
          ..end = end;
        _oracle.insert(interval);
      case _Search(:final begin, :final end):
        expect(_search(_tree, begin, end), _oracle.search(begin, end));
        return;
    }

    _expectTreeInvariants(_tree);
    expect(_offsets(_tree.getAllInOrder()), [
      for (final interval in _oracle.intervals) interval.offsets,
    ]);
  }
}

List<(int, int)> _offsets(List<IntervalNode> nodes) => [
  for (final node in nodes) (node.cachedAbsoluteStart, node.cachedAbsoluteEnd),
];

List<(int, int)> _search(IntervalTree tree, int start, int end) => _offsets(
  tree.intervalSearch(
    start,
    end,
    filterOwnerId: 0,
    filterOutValidation: false,
    filterFontDecorations: false,
    cachedVersionId: 0,
    onlyMarginDecorations: false,
  ),
);

void _expectTreeInvariants(IntervalTree tree) {
  expect(kSentinel.color, NodeColor.black);
  expect(kSentinel.parent, same(kSentinel));
  expect(kSentinel.left, same(kSentinel));
  expect(kSentinel.right, same(kSentinel));
  expect(kSentinel.start, 0);
  expect(kSentinel.end, 0);
  expect(kSentinel.delta, 0);
  expect(tree.root.parent, same(kSentinel));
  expect(tree.root.color, NodeColor.black);
  _expectValid(tree.root);
}

/// Returns the number of black nodes on each way down from [node].
int _expectValid(IntervalNode node) {
  if (node == kSentinel) {
    return 1;
  }
  final IntervalNode(:left, :right) = node;
  if (node.color == .red) {
    expect(left.color, NodeColor.black);
    expect(right.color, NodeColor.black);
  }

  var expectedMaxEnd = node.end;
  if (left != kSentinel) {
    expect(left.parent, same(node));
    expect(
      intervalCompare(left.start, left.end, node.start, node.end),
      lessThanOrEqualTo(0),
    );
    expectedMaxEnd = [expectedMaxEnd, left.maxEnd].max;
  }
  if (right != kSentinel) {
    expect(right.parent, same(node));
    expect(
      intervalCompare(
        node.start,
        node.end,
        right.start + node.delta,
        right.end + node.delta,
      ),
      lessThanOrEqualTo(0),
    );
    expectedMaxEnd = [expectedMaxEnd, right.maxEnd + node.delta].max;
  }
  expect(node.maxEnd, expectedMaxEnd);

  final depth = _expectValid(left);
  expect(_expectValid(right), depth);
  return depth + (node.color == .black ? 1 : 0);
}

void main() {
  void testIntervalTree(List<_Operation> operations) {
    final state = _TestState();
    operations.forEach(state.acceptOperation);
  }

  // Before all others: a deletion in any tree sets these to 0.
  test('the sentinel starts at 0, not in upstream', () {
    _expectTreeInvariants(IntervalTree());
  });

  test('a tree is empty as long as it has no node, not in upstream', () {
    final tree = IntervalTree();
    expect(tree.isEmpty, isTrue);
    final node = IntervalNode('a', 1, 1)
      ..options = ModelDecorationOptions(description: 'test');
    tree.insert(node);
    expect(tree.isEmpty, isFalse);
    tree.delete(node);
    expect(tree.isEmpty, isTrue);
  });

  test(
    'acceptReplace tells whether the order is another one, not in upstream',
    () {
      expect(
        IntervalTree().acceptReplace(0, 1, 0, forceMoveMarkers: false),
        isFalse,
      );
      final random = Random(3);
      final counts = {true: 0, false: 0};
      for (var run = 0; run < 400; run++) {
        final tree = IntervalTree();
        for (var i = random.nextInt(12); i >= 0; i--) {
          final start = random.nextInt(30);
          tree.insert(
            IntervalNode('$i', start, start + random.nextInt(8))
              ..options = ModelDecorationOptions(
                description: 'test',
                stickiness: TrackedRangeStickiness.values[random.nextInt(4)],
                collapseOnReplaceEdit: random.nextBool(),
              ),
          );
        }
        for (var step = 0; step < 5; step++) {
          List<String> order() => [
            for (final it in tree.getAllInOrder()) it.id,
          ];
          final before = order();
          final hasOtherOrder = tree.acceptReplace(
            random.nextInt(30),
            random.nextInt(6),
            random.nextInt(4),
            forceMoveMarkers: random.nextBool(),
          );
          expect(hasOtherOrder, order().join(',') != before.join(','));
          counts.update(hasOtherOrder, (it) => it + 1);
        }
      }
      expect(counts.values, everyElement(greaterThan(50)), reason: '$counts');
    },
  );

  test('takeApart and build give the same tree as single changes, '
      'not in upstream', () {
    final random = Random(1);
    for (var size = 0; size <= 140; size++) {
      final single = IntervalTree();
      final many = IntervalTree();
      IntervalNode create(int i) {
        final start = random.nextInt(60);
        return IntervalNode('$i', start, start + random.nextInt(8))
          ..options = ModelDecorationOptions(description: 'test');
      }

      void insert(IntervalTree tree, IntervalNode node) => tree.insert(
        IntervalNode(node.id, node.start, node.end)..options = node.options,
      );
      void expectSame() {
        _expectTreeInvariants(many);
        expect(
          [
            for (final node in many.getAllInOrder())
              (node.id, node.cachedAbsoluteStart, node.cachedAbsoluteEnd),
          ],
          [
            for (final node in single.getAllInOrder())
              (node.id, node.cachedAbsoluteStart, node.cachedAbsoluteEnd),
          ],
        );
      }

      for (var i = 0; i < size; i++) {
        final node = create(i);
        insert(single, node);
        insert(many, node);
      }
      // so that nodes have a delta
      for (final tree in [single, many]) {
        for (var offset = 50; offset > 0; offset -= 10) {
          tree.acceptReplace(offset, 1, 4, forceMoveMarkers: false);
        }
      }
      final leaving = {
        for (var i = 0; i < size; i++)
          if (random.nextInt(3) == 0) '$i',
      };
      for (final node in single.getAllInOrder()) {
        if (leaving.contains(node.id)) {
          single.delete(node);
        }
      }
      many.build(many.takeApart((node) => leaving.contains(node.id)));
      expectSame();

      // It can be changed as any other one.
      for (final tree in [single, many]) {
        tree.acceptReplace(20, 2, 5, forceMoveMarkers: true);
      }
      expectSame();
      final node = create(size);
      insert(single, node);
      insert(many, node);
      expectSame();
      for (final id in [for (final node in single.getAllInOrder()) node.id]) {
        for (final tree in [single, many]) {
          tree.delete(tree.getAllInOrder().firstWhere((node) => node.id == id));
        }
        if (size % 20 == 7) {
          expectSame();
        }
      }
      expect(many.root, same(kSentinel));
    }
  });

  test('isInOrder compares each node with the one before, not in upstream', () {
    final random = Random(1);
    final seen = {true: 0, false: 0};
    for (var round = 0; round < 10000; round++) {
      final intervals = [
        for (var i = random.nextInt(12); i > 0; i--)
          (random.nextInt(9), random.nextInt(3)),
      ]..sort((a, b) => intervalCompare(a.$1, a.$2, b.$1, b.$2));
      if (intervals.length > 1 && random.nextBool()) {
        // Often only by one, and at any place of the tree
        final i = random.nextInt(intervals.length);
        final (start, length) = intervals[i];
        intervals[i] = random.nextBool()
            ? (start + random.nextInt(3) - 1, length)
            : (start, length + random.nextInt(3) - 1);
      }
      final nodes = [
        for (final (i, (start, length)) in intervals.indexed)
          IntervalNode('$i', 100 + start, 100 + start + length),
      ];
      final expected = nodes.isSorted(
        (a, b) => intervalCompare(a.start, a.end, b.start, b.end),
      );
      final tree = IntervalTree()..build(nodes);
      // The same places, but some of them with a delta
      void move(IntervalNode node, int by) {
        if (node != kSentinel) {
          node
            ..start += by
            ..end += by;
          move(node.left, by);
          move(node.right, by);
        }
      }

      for (final node in nodes) {
        if (node.right != kSentinel && random.nextBool()) {
          final delta = random.nextInt(21) - 10;
          node.delta += delta;
          move(node.right, -delta);
        }
      }
      expect(tree.isInOrder, expected, reason: '$intervals');
      seen[expected] = seen[expected]! + 1;
    }
    expect(seen.values, everyElement(greaterThan(500)));
  });

  group('IntervalTree 1', () {
    group('generated', () {
      test('gen01', () {
        testIntervalTree(const [
          _Insert(28, 35),
          _Insert(52, 54),
          _Insert(63, 69),
        ]);
      });

      test('gen02', () {
        testIntervalTree(const [
          _Insert(80, 89),
          _Insert(92, 100),
          _Insert(99, 99),
        ]);
      });

      test('gen03', () {
        testIntervalTree(const [_Insert(89, 96), _Insert(71, 74), _Delete(1)]);
      });

      test('gen04', () {
        testIntervalTree(const [_Insert(44, 46), _Insert(85, 88), _Delete(0)]);
      });

      test('gen05', () {
        testIntervalTree(const [
          _Insert(82, 90),
          _Insert(69, 73),
          _Delete(0),
          _Delete(1),
        ]);
      });

      test('gen06', () {
        testIntervalTree(const [
          _Insert(41, 63),
          _Insert(98, 98),
          _Insert(47, 51),
          _Delete(2),
        ]);
      });

      test('gen07', () {
        testIntervalTree(const [
          _Insert(24, 26),
          _Insert(11, 28),
          _Insert(27, 30),
          _Insert(80, 85),
          _Delete(1),
        ]);
      });

      test('gen08', () {
        testIntervalTree(const [_Insert(100, 100), _Insert(100, 100)]);
      });

      test('gen09', () {
        testIntervalTree(const [
          _Insert(58, 65),
          _Insert(82, 96),
          _Insert(58, 65),
        ]);
      });

      test('gen10', () {
        testIntervalTree(const [
          _Insert(32, 40),
          _Insert(25, 29),
          _Insert(24, 32),
        ]);
      });

      test('gen11', () {
        testIntervalTree(const [
          _Insert(25, 70),
          _Insert(99, 100),
          _Insert(46, 51),
          _Insert(57, 57),
          _Delete(2),
        ]);
      });

      test('gen12', () {
        testIntervalTree(const [
          _Insert(20, 26),
          _Insert(10, 18),
          _Insert(99, 99),
          _Insert(37, 59),
          _Delete(2),
        ]);
      });

      test('gen13', () {
        testIntervalTree(const [
          _Insert(3, 91),
          _Insert(57, 57),
          _Insert(35, 44),
          _Insert(72, 81),
          _Delete(2),
        ]);
      });

      test('gen14', () {
        testIntervalTree(const [
          _Insert(58, 61),
          _Insert(34, 35),
          _Insert(56, 62),
          _Insert(69, 78),
          _Delete(0),
        ]);
      });

      test('gen15', () {
        testIntervalTree(const [
          _Insert(63, 69),
          _Insert(17, 24),
          _Insert(3, 13),
          _Insert(84, 94),
          _Insert(18, 23),
          _Insert(96, 98),
          _Delete(1),
        ]);
      });

      test('gen16', () {
        testIntervalTree(const [
          _Insert(27, 27),
          _Insert(42, 87),
          _Insert(42, 49),
          _Insert(69, 71),
          _Insert(20, 27),
          _Insert(8, 9),
          _Insert(42, 49),
          _Delete(1),
        ]);
      });

      test('gen17', () {
        testIntervalTree(const [
          _Insert(21, 23),
          _Insert(83, 87),
          _Insert(56, 58),
          _Insert(1, 55),
          _Insert(56, 59),
          _Insert(58, 60),
          _Insert(56, 65),
          _Delete(1),
          _Delete(0),
          _Delete(6),
        ]);
      });

      test('gen18', () {
        testIntervalTree(const [
          _Insert(25, 25),
          _Insert(67, 79),
          _Delete(0),
          _Search(65, 75),
        ]);
      });

      test('force delta overflow', () {
        testIntervalTree(const [
          _Insert(686081138593427, 733009856502260),
          _Insert(591031326181669, 591031326181672),
          _Insert(940037682731896, 940037682731903),
          _Insert(598413641151120, 598413641151128),
          _Insert(800564156553344, 800564156553351),
          _Insert(894198957565481, 894198957565491),
        ]);
      });
    });

    group('searching', () {
      final tree = IntervalTree();
      for (final (start, end) in const [
        (16, 21),
        (8, 9),
        (25, 30),
        (5, 8),
        (15, 23),
        (17, 19),
        (26, 26),
        (0, 3),
        (6, 10),
        (19, 20),
      ]) {
        tree.insert(IntervalNode('', start, end));
      }

      void assertIntervalSearch(
        int start,
        int end,
        List<(int, int)> expected,
      ) => expect(_search(tree, start, end), expected);

      test('cormen 1->2', () {
        assertIntervalSearch(1, 2, [(0, 3)]);
      });

      test('cormen 4->8', () {
        assertIntervalSearch(4, 8, [(5, 8), (6, 10), (8, 9)]);
      });

      test('cormen 10->15', () {
        assertIntervalSearch(10, 15, [(6, 10), (15, 23)]);
      });

      test('cormen 21->25', () {
        assertIntervalSearch(21, 25, [(15, 23), (16, 21), (25, 30)]);
      });

      test('cormen 24->24', () {
        assertIntervalSearch(24, 24, []);
      });
    });
  });

  group('IntervalTree 2', () {
    void assertNodeAcceptEdit(
      String message,
      int nodeStart,
      int nodeEnd,
      TrackedRangeStickiness stickiness,
      int start,
      int end,
      int textLength, {
      required bool forceMoveMarkers,
      required (int, int) expected,
    }) {
      final node = IntervalNode('', nodeStart, nodeEnd)
        // Upstream sets the stickiness of the node, which has none of its own
        // here.
        ..options = ModelDecorationOptions(
          description: 'test',
          stickiness: stickiness,
        )
        ..acceptEdit(
          start,
          end,
          textLength,
          forceMoveMarkers: forceMoveMarkers,
        );
      expect((node.start, node.end), expected, reason: message);
    }

    test('nodeAcceptEdit', () {
      // A. collapsed decoration
      {
        // no-op
        assertNodeAcceptEdit(
          'A.000',
          0,
          0,
          .alwaysGrowsWhenTypingAtEdges,
          0,
          0,
          0,
          forceMoveMarkers: false,
          expected: (0, 0),
        );
        assertNodeAcceptEdit(
          'A.001',
          0,
          0,
          .neverGrowsWhenTypingAtEdges,
          0,
          0,
          0,
          forceMoveMarkers: false,
          expected: (0, 0),
        );
        assertNodeAcceptEdit(
          'A.002',
          0,
          0,
          .growsOnlyWhenTypingBefore,
          0,
          0,
          0,
          forceMoveMarkers: false,
          expected: (0, 0),
        );
        assertNodeAcceptEdit(
          'A.003',
          0,
          0,
          .growsOnlyWhenTypingAfter,
          0,
          0,
          0,
          forceMoveMarkers: false,
          expected: (0, 0),
        );
        assertNodeAcceptEdit(
          'A.004',
          0,
          0,
          .alwaysGrowsWhenTypingAtEdges,
          0,
          0,
          0,
          forceMoveMarkers: true,
          expected: (0, 0),
        );
        assertNodeAcceptEdit(
          'A.005',
          0,
          0,
          .neverGrowsWhenTypingAtEdges,
          0,
          0,
          0,
          forceMoveMarkers: true,
          expected: (0, 0),
        );
        assertNodeAcceptEdit(
          'A.006',
          0,
          0,
          .growsOnlyWhenTypingBefore,
          0,
          0,
          0,
          forceMoveMarkers: true,
          expected: (0, 0),
        );
        assertNodeAcceptEdit(
          'A.007',
          0,
          0,
          .growsOnlyWhenTypingAfter,
          0,
          0,
          0,
          forceMoveMarkers: true,
          expected: (0, 0),
        );
        // insertion
        assertNodeAcceptEdit(
          'A.008',
          0,
          0,
          .alwaysGrowsWhenTypingAtEdges,
          0,
          0,
          1,
          forceMoveMarkers: false,
          expected: (0, 1),
        );
        assertNodeAcceptEdit(
          'A.009',
          0,
          0,
          .neverGrowsWhenTypingAtEdges,
          0,
          0,
          1,
          forceMoveMarkers: false,
          expected: (1, 1),
        );
        assertNodeAcceptEdit(
          'A.010',
          0,
          0,
          .growsOnlyWhenTypingBefore,
          0,
          0,
          1,
          forceMoveMarkers: false,
          expected: (0, 0),
        );
        assertNodeAcceptEdit(
          'A.011',
          0,
          0,
          .growsOnlyWhenTypingAfter,
          0,
          0,
          1,
          forceMoveMarkers: false,
          expected: (1, 1),
        );
        assertNodeAcceptEdit(
          'A.012',
          0,
          0,
          .alwaysGrowsWhenTypingAtEdges,
          0,
          0,
          1,
          forceMoveMarkers: true,
          expected: (1, 1),
        );
        assertNodeAcceptEdit(
          'A.013',
          0,
          0,
          .neverGrowsWhenTypingAtEdges,
          0,
          0,
          1,
          forceMoveMarkers: true,
          expected: (1, 1),
        );
        assertNodeAcceptEdit(
          'A.014',
          0,
          0,
          .growsOnlyWhenTypingBefore,
          0,
          0,
          1,
          forceMoveMarkers: true,
          expected: (1, 1),
        );
        assertNodeAcceptEdit(
          'A.015',
          0,
          0,
          .growsOnlyWhenTypingAfter,
          0,
          0,
          1,
          forceMoveMarkers: true,
          expected: (1, 1),
        );
      }

      // B. non collapsed decoration
      {
        // no-op
        assertNodeAcceptEdit(
          'B.000',
          0,
          5,
          .alwaysGrowsWhenTypingAtEdges,
          0,
          0,
          0,
          forceMoveMarkers: false,
          expected: (0, 5),
        );
        assertNodeAcceptEdit(
          'B.001',
          0,
          5,
          .neverGrowsWhenTypingAtEdges,
          0,
          0,
          0,
          forceMoveMarkers: false,
          expected: (0, 5),
        );
        assertNodeAcceptEdit(
          'B.002',
          0,
          5,
          .growsOnlyWhenTypingBefore,
          0,
          0,
          0,
          forceMoveMarkers: false,
          expected: (0, 5),
        );
        assertNodeAcceptEdit(
          'B.003',
          0,
          5,
          .growsOnlyWhenTypingAfter,
          0,
          0,
          0,
          forceMoveMarkers: false,
          expected: (0, 5),
        );
        assertNodeAcceptEdit(
          'B.004',
          0,
          5,
          .alwaysGrowsWhenTypingAtEdges,
          0,
          0,
          0,
          forceMoveMarkers: true,
          expected: (0, 5),
        );
        assertNodeAcceptEdit(
          'B.005',
          0,
          5,
          .neverGrowsWhenTypingAtEdges,
          0,
          0,
          0,
          forceMoveMarkers: true,
          expected: (0, 5),
        );
        assertNodeAcceptEdit(
          'B.006',
          0,
          5,
          .growsOnlyWhenTypingBefore,
          0,
          0,
          0,
          forceMoveMarkers: true,
          expected: (0, 5),
        );
        assertNodeAcceptEdit(
          'B.007',
          0,
          5,
          .growsOnlyWhenTypingAfter,
          0,
          0,
          0,
          forceMoveMarkers: true,
          expected: (0, 5),
        );
        // insertion at start
        assertNodeAcceptEdit(
          'B.008',
          0,
          5,
          .alwaysGrowsWhenTypingAtEdges,
          0,
          0,
          1,
          forceMoveMarkers: false,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.009',
          0,
          5,
          .neverGrowsWhenTypingAtEdges,
          0,
          0,
          1,
          forceMoveMarkers: false,
          expected: (1, 6),
        );
        assertNodeAcceptEdit(
          'B.010',
          0,
          5,
          .growsOnlyWhenTypingBefore,
          0,
          0,
          1,
          forceMoveMarkers: false,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.011',
          0,
          5,
          .growsOnlyWhenTypingAfter,
          0,
          0,
          1,
          forceMoveMarkers: false,
          expected: (1, 6),
        );
        assertNodeAcceptEdit(
          'B.012',
          0,
          5,
          .alwaysGrowsWhenTypingAtEdges,
          0,
          0,
          1,
          forceMoveMarkers: true,
          expected: (1, 6),
        );
        assertNodeAcceptEdit(
          'B.013',
          0,
          5,
          .neverGrowsWhenTypingAtEdges,
          0,
          0,
          1,
          forceMoveMarkers: true,
          expected: (1, 6),
        );
        assertNodeAcceptEdit(
          'B.014',
          0,
          5,
          .growsOnlyWhenTypingBefore,
          0,
          0,
          1,
          forceMoveMarkers: true,
          expected: (1, 6),
        );
        assertNodeAcceptEdit(
          'B.015',
          0,
          5,
          .growsOnlyWhenTypingAfter,
          0,
          0,
          1,
          forceMoveMarkers: true,
          expected: (1, 6),
        );
        // insertion in middle
        assertNodeAcceptEdit(
          'B.016',
          0,
          5,
          .alwaysGrowsWhenTypingAtEdges,
          2,
          2,
          1,
          forceMoveMarkers: false,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.017',
          0,
          5,
          .neverGrowsWhenTypingAtEdges,
          2,
          2,
          1,
          forceMoveMarkers: false,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.018',
          0,
          5,
          .growsOnlyWhenTypingBefore,
          2,
          2,
          1,
          forceMoveMarkers: false,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.019',
          0,
          5,
          .growsOnlyWhenTypingAfter,
          2,
          2,
          1,
          forceMoveMarkers: false,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.020',
          0,
          5,
          .alwaysGrowsWhenTypingAtEdges,
          2,
          2,
          1,
          forceMoveMarkers: true,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.021',
          0,
          5,
          .neverGrowsWhenTypingAtEdges,
          2,
          2,
          1,
          forceMoveMarkers: true,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.022',
          0,
          5,
          .growsOnlyWhenTypingBefore,
          2,
          2,
          1,
          forceMoveMarkers: true,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.023',
          0,
          5,
          .growsOnlyWhenTypingAfter,
          2,
          2,
          1,
          forceMoveMarkers: true,
          expected: (0, 6),
        );
        // insertion at end
        assertNodeAcceptEdit(
          'B.024',
          0,
          5,
          .alwaysGrowsWhenTypingAtEdges,
          5,
          5,
          1,
          forceMoveMarkers: false,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.025',
          0,
          5,
          .neverGrowsWhenTypingAtEdges,
          5,
          5,
          1,
          forceMoveMarkers: false,
          expected: (0, 5),
        );
        assertNodeAcceptEdit(
          'B.026',
          0,
          5,
          .growsOnlyWhenTypingBefore,
          5,
          5,
          1,
          forceMoveMarkers: false,
          expected: (0, 5),
        );
        assertNodeAcceptEdit(
          'B.027',
          0,
          5,
          .growsOnlyWhenTypingAfter,
          5,
          5,
          1,
          forceMoveMarkers: false,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.028',
          0,
          5,
          .alwaysGrowsWhenTypingAtEdges,
          5,
          5,
          1,
          forceMoveMarkers: true,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.029',
          0,
          5,
          .neverGrowsWhenTypingAtEdges,
          5,
          5,
          1,
          forceMoveMarkers: true,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.030',
          0,
          5,
          .growsOnlyWhenTypingBefore,
          5,
          5,
          1,
          forceMoveMarkers: true,
          expected: (0, 6),
        );
        assertNodeAcceptEdit(
          'B.031',
          0,
          5,
          .growsOnlyWhenTypingAfter,
          5,
          5,
          1,
          forceMoveMarkers: true,
          expected: (0, 6),
        );

        // replace with larger text until start
        assertNodeAcceptEdit(
          'B.032',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          4,
          5,
          2,
          forceMoveMarkers: false,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.033',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          4,
          5,
          2,
          forceMoveMarkers: false,
          expected: (6, 11),
        );
        assertNodeAcceptEdit(
          'B.034',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          4,
          5,
          2,
          forceMoveMarkers: false,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.035',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          4,
          5,
          2,
          forceMoveMarkers: false,
          expected: (6, 11),
        );
        assertNodeAcceptEdit(
          'B.036',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          4,
          5,
          2,
          forceMoveMarkers: true,
          expected: (6, 11),
        );
        assertNodeAcceptEdit(
          'B.037',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          4,
          5,
          2,
          forceMoveMarkers: true,
          expected: (6, 11),
        );
        assertNodeAcceptEdit(
          'B.038',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          4,
          5,
          2,
          forceMoveMarkers: true,
          expected: (6, 11),
        );
        assertNodeAcceptEdit(
          'B.039',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          4,
          5,
          2,
          forceMoveMarkers: true,
          expected: (6, 11),
        );
        // replace with smaller text until start
        assertNodeAcceptEdit(
          'B.040',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          3,
          5,
          1,
          forceMoveMarkers: false,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.041',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          3,
          5,
          1,
          forceMoveMarkers: false,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.042',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          3,
          5,
          1,
          forceMoveMarkers: false,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.043',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          3,
          5,
          1,
          forceMoveMarkers: false,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.044',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          3,
          5,
          1,
          forceMoveMarkers: true,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.045',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          3,
          5,
          1,
          forceMoveMarkers: true,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.046',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          3,
          5,
          1,
          forceMoveMarkers: true,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.047',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          3,
          5,
          1,
          forceMoveMarkers: true,
          expected: (4, 9),
        );

        // replace with larger text select start
        assertNodeAcceptEdit(
          'B.048',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          4,
          6,
          3,
          forceMoveMarkers: false,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.049',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          4,
          6,
          3,
          forceMoveMarkers: false,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.050',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          4,
          6,
          3,
          forceMoveMarkers: false,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.051',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          4,
          6,
          3,
          forceMoveMarkers: false,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.052',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          4,
          6,
          3,
          forceMoveMarkers: true,
          expected: (7, 11),
        );
        assertNodeAcceptEdit(
          'B.053',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          4,
          6,
          3,
          forceMoveMarkers: true,
          expected: (7, 11),
        );
        assertNodeAcceptEdit(
          'B.054',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          4,
          6,
          3,
          forceMoveMarkers: true,
          expected: (7, 11),
        );
        assertNodeAcceptEdit(
          'B.055',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          4,
          6,
          3,
          forceMoveMarkers: true,
          expected: (7, 11),
        );
        // replace with smaller text select start
        assertNodeAcceptEdit(
          'B.056',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          4,
          6,
          1,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.057',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          4,
          6,
          1,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.058',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          4,
          6,
          1,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.059',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          4,
          6,
          1,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.060',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          4,
          6,
          1,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.061',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          4,
          6,
          1,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.062',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          4,
          6,
          1,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.063',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          4,
          6,
          1,
          forceMoveMarkers: true,
          expected: (5, 9),
        );

        // replace with larger text from start
        assertNodeAcceptEdit(
          'B.064',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          5,
          6,
          2,
          forceMoveMarkers: false,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.065',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          5,
          6,
          2,
          forceMoveMarkers: false,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.066',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          5,
          6,
          2,
          forceMoveMarkers: false,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.067',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          5,
          6,
          2,
          forceMoveMarkers: false,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.068',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          5,
          6,
          2,
          forceMoveMarkers: true,
          expected: (7, 11),
        );
        assertNodeAcceptEdit(
          'B.069',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          5,
          6,
          2,
          forceMoveMarkers: true,
          expected: (7, 11),
        );
        assertNodeAcceptEdit(
          'B.070',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          5,
          6,
          2,
          forceMoveMarkers: true,
          expected: (7, 11),
        );
        assertNodeAcceptEdit(
          'B.071',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          5,
          6,
          2,
          forceMoveMarkers: true,
          expected: (7, 11),
        );
        // replace with smaller text from start
        assertNodeAcceptEdit(
          'B.072',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          5,
          7,
          1,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.073',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          5,
          7,
          1,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.074',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          5,
          7,
          1,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.075',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          5,
          7,
          1,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.076',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          5,
          7,
          1,
          forceMoveMarkers: true,
          expected: (6, 9),
        );
        assertNodeAcceptEdit(
          'B.077',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          5,
          7,
          1,
          forceMoveMarkers: true,
          expected: (6, 9),
        );
        assertNodeAcceptEdit(
          'B.078',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          5,
          7,
          1,
          forceMoveMarkers: true,
          expected: (6, 9),
        );
        assertNodeAcceptEdit(
          'B.079',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          5,
          7,
          1,
          forceMoveMarkers: true,
          expected: (6, 9),
        );

        // replace with larger text to end
        assertNodeAcceptEdit(
          'B.080',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          9,
          10,
          2,
          forceMoveMarkers: false,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.081',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          9,
          10,
          2,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.082',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          9,
          10,
          2,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.083',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          9,
          10,
          2,
          forceMoveMarkers: false,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.084',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          9,
          10,
          2,
          forceMoveMarkers: true,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.085',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          9,
          10,
          2,
          forceMoveMarkers: true,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.086',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          9,
          10,
          2,
          forceMoveMarkers: true,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.087',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          9,
          10,
          2,
          forceMoveMarkers: true,
          expected: (5, 11),
        );
        // replace with smaller text to end
        assertNodeAcceptEdit(
          'B.088',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          8,
          10,
          1,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.089',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          8,
          10,
          1,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.090',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          8,
          10,
          1,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.091',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          8,
          10,
          1,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.092',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          8,
          10,
          1,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.093',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          8,
          10,
          1,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.094',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          8,
          10,
          1,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.095',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          8,
          10,
          1,
          forceMoveMarkers: true,
          expected: (5, 9),
        );

        // replace with larger text select end
        assertNodeAcceptEdit(
          'B.096',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          9,
          11,
          3,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.097',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          9,
          11,
          3,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.098',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          9,
          11,
          3,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.099',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          9,
          11,
          3,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.100',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          9,
          11,
          3,
          forceMoveMarkers: true,
          expected: (5, 12),
        );
        assertNodeAcceptEdit(
          'B.101',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          9,
          11,
          3,
          forceMoveMarkers: true,
          expected: (5, 12),
        );
        assertNodeAcceptEdit(
          'B.102',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          9,
          11,
          3,
          forceMoveMarkers: true,
          expected: (5, 12),
        );
        assertNodeAcceptEdit(
          'B.103',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          9,
          11,
          3,
          forceMoveMarkers: true,
          expected: (5, 12),
        );
        // replace with smaller text select end
        assertNodeAcceptEdit(
          'B.104',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          9,
          11,
          1,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.105',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          9,
          11,
          1,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.106',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          9,
          11,
          1,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.107',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          9,
          11,
          1,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.108',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          9,
          11,
          1,
          forceMoveMarkers: true,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.109',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          9,
          11,
          1,
          forceMoveMarkers: true,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.110',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          9,
          11,
          1,
          forceMoveMarkers: true,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.111',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          9,
          11,
          1,
          forceMoveMarkers: true,
          expected: (5, 10),
        );

        // replace with larger text from end
        assertNodeAcceptEdit(
          'B.112',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          10,
          11,
          3,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.113',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          10,
          11,
          3,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.114',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          10,
          11,
          3,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.115',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          10,
          11,
          3,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.116',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          10,
          11,
          3,
          forceMoveMarkers: true,
          expected: (5, 13),
        );
        assertNodeAcceptEdit(
          'B.117',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          10,
          11,
          3,
          forceMoveMarkers: true,
          expected: (5, 13),
        );
        assertNodeAcceptEdit(
          'B.118',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          10,
          11,
          3,
          forceMoveMarkers: true,
          expected: (5, 13),
        );
        assertNodeAcceptEdit(
          'B.119',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          10,
          11,
          3,
          forceMoveMarkers: true,
          expected: (5, 13),
        );
        // replace with smaller text from end
        assertNodeAcceptEdit(
          'B.120',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          10,
          12,
          1,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.121',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          10,
          12,
          1,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.122',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          10,
          12,
          1,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.123',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          10,
          12,
          1,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.124',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          10,
          12,
          1,
          forceMoveMarkers: true,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.125',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          10,
          12,
          1,
          forceMoveMarkers: true,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.126',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          10,
          12,
          1,
          forceMoveMarkers: true,
          expected: (5, 11),
        );
        assertNodeAcceptEdit(
          'B.127',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          10,
          12,
          1,
          forceMoveMarkers: true,
          expected: (5, 11),
        );

        // delete until start
        assertNodeAcceptEdit(
          'B.128',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          4,
          5,
          0,
          forceMoveMarkers: false,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.129',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          4,
          5,
          0,
          forceMoveMarkers: false,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.130',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          4,
          5,
          0,
          forceMoveMarkers: false,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.131',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          4,
          5,
          0,
          forceMoveMarkers: false,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.132',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          4,
          5,
          0,
          forceMoveMarkers: true,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.133',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          4,
          5,
          0,
          forceMoveMarkers: true,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.134',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          4,
          5,
          0,
          forceMoveMarkers: true,
          expected: (4, 9),
        );
        assertNodeAcceptEdit(
          'B.135',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          4,
          5,
          0,
          forceMoveMarkers: true,
          expected: (4, 9),
        );

        // delete select start
        assertNodeAcceptEdit(
          'B.136',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          4,
          6,
          0,
          forceMoveMarkers: false,
          expected: (4, 8),
        );
        assertNodeAcceptEdit(
          'B.137',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          4,
          6,
          0,
          forceMoveMarkers: false,
          expected: (4, 8),
        );
        assertNodeAcceptEdit(
          'B.138',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          4,
          6,
          0,
          forceMoveMarkers: false,
          expected: (4, 8),
        );
        assertNodeAcceptEdit(
          'B.139',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          4,
          6,
          0,
          forceMoveMarkers: false,
          expected: (4, 8),
        );
        assertNodeAcceptEdit(
          'B.140',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          4,
          6,
          0,
          forceMoveMarkers: true,
          expected: (4, 8),
        );
        assertNodeAcceptEdit(
          'B.141',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          4,
          6,
          0,
          forceMoveMarkers: true,
          expected: (4, 8),
        );
        assertNodeAcceptEdit(
          'B.142',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          4,
          6,
          0,
          forceMoveMarkers: true,
          expected: (4, 8),
        );
        assertNodeAcceptEdit(
          'B.143',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          4,
          6,
          0,
          forceMoveMarkers: true,
          expected: (4, 8),
        );

        // delete from start
        assertNodeAcceptEdit(
          'B.144',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          5,
          6,
          0,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.145',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          5,
          6,
          0,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.146',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          5,
          6,
          0,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.147',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          5,
          6,
          0,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.148',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          5,
          6,
          0,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.149',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          5,
          6,
          0,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.150',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          5,
          6,
          0,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.151',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          5,
          6,
          0,
          forceMoveMarkers: true,
          expected: (5, 9),
        );

        // delete to end
        assertNodeAcceptEdit(
          'B.152',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          9,
          10,
          0,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.153',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          9,
          10,
          0,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.154',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          9,
          10,
          0,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.155',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          9,
          10,
          0,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.156',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          9,
          10,
          0,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.157',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          9,
          10,
          0,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.158',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          9,
          10,
          0,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.159',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          9,
          10,
          0,
          forceMoveMarkers: true,
          expected: (5, 9),
        );

        // delete select end
        assertNodeAcceptEdit(
          'B.160',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          9,
          11,
          0,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.161',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          9,
          11,
          0,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.162',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          9,
          11,
          0,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.163',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          9,
          11,
          0,
          forceMoveMarkers: false,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.164',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          9,
          11,
          0,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.165',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          9,
          11,
          0,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.166',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          9,
          11,
          0,
          forceMoveMarkers: true,
          expected: (5, 9),
        );
        assertNodeAcceptEdit(
          'B.167',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          9,
          11,
          0,
          forceMoveMarkers: true,
          expected: (5, 9),
        );

        // delete from end
        assertNodeAcceptEdit(
          'B.168',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          10,
          11,
          0,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.169',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          10,
          11,
          0,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.170',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          10,
          11,
          0,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.171',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          10,
          11,
          0,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.172',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          10,
          11,
          0,
          forceMoveMarkers: true,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.173',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          10,
          11,
          0,
          forceMoveMarkers: true,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.174',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          10,
          11,
          0,
          forceMoveMarkers: true,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.175',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          10,
          11,
          0,
          forceMoveMarkers: true,
          expected: (5, 10),
        );

        // replace with larger text entire
        assertNodeAcceptEdit(
          'B.176',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          5,
          10,
          3,
          forceMoveMarkers: false,
          expected: (5, 8),
        );
        assertNodeAcceptEdit(
          'B.177',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          5,
          10,
          3,
          forceMoveMarkers: false,
          expected: (5, 8),
        );
        assertNodeAcceptEdit(
          'B.178',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          5,
          10,
          3,
          forceMoveMarkers: false,
          expected: (5, 8),
        );
        assertNodeAcceptEdit(
          'B.179',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          5,
          10,
          3,
          forceMoveMarkers: false,
          expected: (5, 8),
        );
        assertNodeAcceptEdit(
          'B.180',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          5,
          10,
          3,
          forceMoveMarkers: true,
          expected: (8, 8),
        );
        assertNodeAcceptEdit(
          'B.181',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          5,
          10,
          3,
          forceMoveMarkers: true,
          expected: (8, 8),
        );
        assertNodeAcceptEdit(
          'B.182',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          5,
          10,
          3,
          forceMoveMarkers: true,
          expected: (8, 8),
        );
        assertNodeAcceptEdit(
          'B.183',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          5,
          10,
          3,
          forceMoveMarkers: true,
          expected: (8, 8),
        );
        // replace with smaller text entire
        assertNodeAcceptEdit(
          'B.184',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          5,
          10,
          7,
          forceMoveMarkers: false,
          expected: (5, 12),
        );
        assertNodeAcceptEdit(
          'B.185',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          5,
          10,
          7,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.186',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          5,
          10,
          7,
          forceMoveMarkers: false,
          expected: (5, 10),
        );
        assertNodeAcceptEdit(
          'B.187',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          5,
          10,
          7,
          forceMoveMarkers: false,
          expected: (5, 12),
        );
        assertNodeAcceptEdit(
          'B.188',
          5,
          10,
          .alwaysGrowsWhenTypingAtEdges,
          5,
          10,
          7,
          forceMoveMarkers: true,
          expected: (12, 12),
        );
        assertNodeAcceptEdit(
          'B.189',
          5,
          10,
          .neverGrowsWhenTypingAtEdges,
          5,
          10,
          7,
          forceMoveMarkers: true,
          expected: (12, 12),
        );
        assertNodeAcceptEdit(
          'B.190',
          5,
          10,
          .growsOnlyWhenTypingBefore,
          5,
          10,
          7,
          forceMoveMarkers: true,
          expected: (12, 12),
        );
        assertNodeAcceptEdit(
          'B.191',
          5,
          10,
          .growsOnlyWhenTypingAfter,
          5,
          10,
          7,
          forceMoveMarkers: true,
          expected: (12, 12),
        );
      }
    });
  });

  group('IntervalTree, not in upstream:', () {
    late IntervalTree tree;
    setUp(() => tree = IntervalTree());

    IntervalNode add(
      String id,
      int start,
      int end, {
      int ownerId = 0,
      ModelDecorationOptions? options,
    }) {
      final node = IntervalNode(id, start, end)
        ..ownerId = ownerId
        ..options = options ?? ModelDecorationOptions.empty;
      tree.insert(node);
      return node;
    }

    List<String> ids(List<IntervalNode> nodes) => [
      for (final node in nodes) node.id,
    ];

    /// The nodes that both searches give, which are the same for a range that
    /// has all of them.
    List<String> filter({
      int ownerId = 0,
      bool validation = false,
      bool font = false,
      bool margin = false,
    }) {
      final all = ids(
        tree.search(
          filterOwnerId: ownerId,
          filterOutValidation: validation,
          filterFontDecorations: font,
          cachedVersionId: 1,
          onlyMarginDecorations: margin,
        ),
      );
      expect(
        ids(
          tree.intervalSearch(
            0,
            100,
            filterOwnerId: ownerId,
            filterOutValidation: validation,
            filterFontDecorations: font,
            cachedVersionId: 1,
            onlyMarginDecorations: margin,
          ),
        ),
        all,
      );
      return all;
    }

    test('filters by the owner', () {
      add('a', 1, 2, ownerId: 1);
      add('b', 2, 3, ownerId: 2);
      add('c', 3, 4);
      expect(filter(), ['a', 'b', 'c']);
      expect(filter(ownerId: 1), ['a', 'c']);
      expect(filter(ownerId: 3), ['c']);
      expect(ids(tree.collectNodesFromOwner(2)), ['b']);
      expect(ids(tree.collectNodesFromOwner(0)), ['c']);
    });

    test(
      'filters a node without options only when it is not in the margin',
      () {
        final node = IntervalNode('a', 1, 2);
        tree.insert(node);
        expect(node.ownerId, 0);
        expect(filter(ownerId: 1, validation: true, font: true), ['a']);
        expect(filter(margin: true), isEmpty);
      },
    );

    test('only errors, warnings and information are for validation', () {
      bool isForValidation(String? className) => ModelDecorationOptions(
        description: 'test',
        className: className,
      ).isForValidation;
      expect(isForValidation(ClassName.editorErrorDecoration), isTrue);
      expect(isForValidation(ClassName.editorWarningDecoration), isTrue);
      expect(isForValidation(ClassName.editorInfoDecoration), isTrue);
      for (final className in [
        ClassName.editorHintDecoration,
        ClassName.editorUnnecessaryDecoration,
        ClassName.editorUnnecessaryInlineDecoration,
        ClassName.editorDeprecatedInlineDecoration,
        'squiggly_error',
        null,
      ]) {
        expect(isForValidation(className), isFalse, reason: className);
      }
    });

    test('has all nodes in order, whatever they are', () {
      add('b', 2, 2, ownerId: 2);
      add(
        'c',
        3,
        3,
        options: ModelDecorationOptions(
          description: 'test',
          className: ClassName.editorErrorDecoration,
          fontSize: '1px',
        ),
      );
      add('a', 1, 1, ownerId: 1);
      expect(ids(tree.getAllInOrder()), ['a', 'b', 'c']);
    });

    test('filters by the options', () {
      for (final (i, className) in const [
        ClassName.editorErrorDecoration,
        ClassName.editorWarningDecoration,
        ClassName.editorInfoDecoration,
        ClassName.editorHintDecoration,
      ].indexed) {
        add(
          '$i',
          i,
          i,
          options: ModelDecorationOptions(
            description: 'test',
            className: className,
          ),
        );
      }
      add(
        '4',
        4,
        4,
        options: ModelDecorationOptions(description: 'test', fontSize: '1px'),
      );
      add(
        '5',
        5,
        5,
        options: ModelDecorationOptions(
          description: 'test',
          glyphMarginClassName: 'x',
        ),
      );
      expect(filter(), ['0', '1', '2', '3', '4', '5']);
      expect(filter(validation: true), ['3', '4', '5']);
      expect(filter(font: true), ['0', '1', '2', '3', '5']);
      expect(filter(margin: true), ['5']);
    });

    test('collects the nodes below a node before it', () {
      add('b', 2, 2);
      add('a', 1, 1);
      add('c', 3, 3);
      expect(ids(tree.collectNodesPostOrder()), ['a', 'c', 'b']);
      expect(IntervalTree().collectNodesPostOrder(), isEmpty);
    });

    test('forgets the range of a node when the version changes', () {
      final node = add('a', 1, 2)..range = const Range(1, 2, 1, 3);
      tree.resolveNode(node, 0);
      expect(node.range, isNotNull);
      tree.resolveNode(node, 1);
      expect(node.range, isNull);
      expect(node.cachedVersionId, 1);
    });

    test('keeps the offsets that a node is created with', () {
      add('a', 10, 20);
      tree.acceptReplace(0, 0, 5, forceMoveMarkers: false);
      // Its own offsets depend on the delta of the node above.
      final node = add('b', 30, 40);
      expect((node.start, node.end, node.maxEnd), (25, 35, 35));
      expect(_offsets([node]).single, (30, 40));
    });

    test('takes over what a reset gives', () {
      final node = IntervalNode('', 1, 2)
        ..reset(3, 4, versionId: 5, range: const Range(1, 4, 1, 5));
      expect((node.start, node.end, node.maxEnd), (3, 4, 4));
      expect((node.cachedAbsoluteStart, node.cachedAbsoluteEnd), (3, 4));
      expect(node.cachedVersionId, 5);
      expect(node.range, const Range(1, 4, 1, 5));
    });

    test('takes the stickiness from the options', () {
      final node = IntervalNode('', 0, 0);
      expect(
        node.stickiness,
        TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
      );
      node.options = ModelDecorationOptions(
        description: 'test',
        stickiness: .growsOnlyWhenTypingAfter,
      );
      expect(node.stickiness, TrackedRangeStickiness.growsOnlyWhenTypingAfter);
    });

    test('refuses a node that is not in the tree', () {
      final other = IntervalTree();
      void expectRefused(IntervalNode node) {
        expect(() => tree.resolveNode(node, 1), throwsStateError);
        expect(() => tree.delete(node), throwsStateError);
      }

      final only = add('a', 1, 1);
      tree.delete(only);
      expectRefused(only);

      final [first, ...] = [for (var i = 0; i < 5; i++) add('$i', i, i)];
      tree.delete(first);
      expectRefused(first);
      expectRefused(IntervalNode('new', 1, 1));
      _expectTreeInvariants(tree);

      for (var i = 0; i < 5; i++) {
        other.insert(IntervalNode('other $i', i, i));
      }
      other.collectNodesPostOrder().forEach(expectRefused);
      _expectTreeInvariants(tree);
      _expectTreeInvariants(other);
    });

    test('moves what is behind an edit', () {
      final nodes = [
        for (var i = 0; i < 20; i++) add('$i', i * 10, i * 10 + 5),
      ];
      tree.acceptReplace(52, 10, 1, forceMoveMarkers: false);
      _expectTreeInvariants(tree);
      for (final (i, node) in nodes.indexed) {
        tree.resolveNode(node, 1);
        final expected = switch (i) {
          < 5 => (i * 10, i * 10 + 5),
          5 => (50, 53),
          6 => (53, 56),
          _ => (i * 10 - 9, i * 10 - 4),
        };
        expect(_offsets([node]).single, expected, reason: node.id);
      }
    });

    test('neither collapses nor changes the font by default', () {
      final node = add('a', 3, 6);
      expect(filter(font: true), ['a']);
      node.acceptEdit(2, 7, 5, forceMoveMarkers: false);
      expect((node.start, node.end), (3, 6));
    });

    test('collapses a decoration that asks for it', () {
      for (final (collapse, expected) in [(true, (2, 2)), (false, (3, 6))]) {
        final node = IntervalNode('', 3, 6)
          ..options = ModelDecorationOptions(
            description: 'test',
            collapseOnReplaceEdit: collapse,
            stickiness: .neverGrowsWhenTypingAtEdges,
          )
          ..acceptEdit(2, 6, 4, forceMoveMarkers: false);
        expect((node.start, node.end), expected);
      }
      // Not when the edit leaves a part of it.
      final node = IntervalNode('', 3, 6)
        ..options = ModelDecorationOptions(
          description: 'test',
          collapseOnReplaceEdit: true,
        )
        ..acceptEdit(4, 6, 1, forceMoveMarkers: false);
      expect((node.start, node.end), (3, 5));
    });

    test('keeps the deltas small', () {
      // Upstream normalizes them past 2^30.
      const far = 1 << 31;
      for (var i = 0; i < 20; i++) {
        add('$i', i, i);
      }
      for (var i = 0; i < 4; i++) {
        tree.acceptReplace(5, 0, far, forceMoveMarkers: true);
        _expectTreeInvariants(tree);
        for (final node in tree.collectNodesPostOrder()) {
          expect(node.delta.abs(), lessThanOrEqualTo(1 << 30));
        }
        tree.acceptReplace(5, far, 0, forceMoveMarkers: true);
      }
      expect(_offsets(tree.getAllInOrder()), [
        for (var i = 0; i < 20; i++) (i, i),
      ]);
    });
  });
}
