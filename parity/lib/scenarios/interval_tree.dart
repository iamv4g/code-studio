import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/interval_tree.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';

import '../scenario.dart';

/// Covers `intervalTree.ts`: decorations in two trees that edits move.
class IntervalTreeScenario extends Scenario {
  const IntervalTreeScenario();

  static const _classNames = [
    null,
    ClassName.editorErrorDecoration,
    ClassName.editorWarningDecoration,
    ClassName.editorInfoDecoration,
    ClassName.editorHintDecoration,
  ];

  @override
  String get name => 'intervalTree';

  @override
  Object? generate(Rng rng) {
    // The offsets of some texts are so large that the deltas have to be
    // corrected. It takes many operations until a deletion needs that.
    final large = rng.below(40) == 0;
    final scale = large ? 1 << 24 + rng.below(5) : 1;
    int offset() => rng.below(40) * scale;
    int length() => rng.below(rng.below(4) == 0 ? 20 : 4) * scale;
    return [
      for (var i = rng.below(large ? 120 : 40); i > 0; i--)
        [
          rng.below(19),
          rng.below(1000000),
          offset(),
          length(),
          length(),
          rng.below(4),
          rng.below(_classNames.length),
          rng.below(64),
        ],
    ];
  }

  @override
  Object? run(Object? input) {
    // Most operations are for the first tree, so that it grows.
    final trees = [IntervalTree(), IntervalTree()];
    final nodes = [<IntervalNode>[], <IntervalNode>[]];
    return [
      for (final (i, operation) in (input! as List<Object?>).indexed)
        _apply(trees, nodes, i, (operation! as List<Object?>).cast()),
    ];
  }

  static Object? _apply(
    List<IntervalTree> trees,
    List<List<IntervalNode>> allNodes,
    int index,
    List<int> operation,
  ) {
    final [kind, place, offset, length, textLength, small, className, flags] =
        operation;
    bool flag(int bit) => flags & 1 << bit != 0;
    final which = flags >> 3 == 0 ? 1 : 0;
    final tree = trees[which];
    final nodes = allNodes[which];
    ModelDecorationOptions options() => ModelDecorationOptions(
      description: 'test',
      stickiness: TrackedRangeStickiness.values[place % 4],
      className: _classNames[className],
      glyphMarginClassName: flag(0) ? 'x' : null,
      collapseOnReplaceEdit: flag(1),
      fontSize: flag(2) ? '1px' : null,
    );
    final node = nodes.isEmpty ? null : nodes[place % nodes.length];
    List<IntervalNode>? found;
    switch (kind) {
      case < 7:
        final node = IntervalNode('$index', offset, offset + length)
          ..ownerId = small
          ..options = options();
        nodes.add(node);
        tree.insert(node);
      case < 11:
        tree.acceptReplace(
          offset,
          length,
          textLength,
          forceMoveMarkers: flag(0),
        );
      case 11 when node != null:
        nodes.remove(node);
        tree.delete(node);
      case 12 when node != null:
        tree.delete(node);
        node.reset(
          offset,
          offset + length,
          versionId: small,
          range: const Range(1, 1, 1, 1),
        );
        tree.insert(node);
      case 13:
        found = tree.intervalSearch(
          offset,
          offset + length,
          filterOwnerId: small,
          filterOutValidation: flag(0),
          filterFontDecorations: flag(1),
          cachedVersionId: textLength % 3,
          onlyMarginDecorations: flag(2),
        );
      case 14:
        found = tree.search(
          filterOwnerId: small,
          filterOutValidation: flag(0),
          filterFontDecorations: flag(1),
          cachedVersionId: textLength % 3,
          onlyMarginDecorations: flag(2),
        );
      case 15 when node != null:
        tree.resolveNode(node, small);
      case 16 when node != null:
        node.options = options();
      case 17:
        // As the text model does it when it changes the line endings
        tree.getAllInOrder();
        for (final node in tree.collectNodesPostOrder()) {
          final delta = node.cachedAbsoluteStart - node.start;
          int moved(int offset) => offset + offset * small ~/ 4;
          node
            ..cachedAbsoluteStart = moved(node.cachedAbsoluteStart)
            ..cachedAbsoluteEnd = moved(node.cachedAbsoluteEnd)
            ..start = node.cachedAbsoluteStart - delta
            ..end = node.cachedAbsoluteEnd - delta
            ..recomputeMaxEnd();
        }
      case 18 when node != null:
        nodes.remove(node);
        tree.delete(node);
        node.reset(offset, offset + length, versionId: small, range: null);
        allNodes[1 - which].add(node);
        trees[1 - which].insert(node);
      default:
    }
    return [
      found?.map((node) => node.id).join(' '),
      tree.collectNodesFromOwner(small).map((node) => node.id).join(' '),
      [
        for (final node in tree.collectNodesPostOrder())
          [
            node.id,
            node.color.index,
            node.start,
            node.end,
            node.delta,
            node.maxEnd,
            node.cachedVersionId,
            node.cachedAbsoluteStart,
            node.cachedAbsoluteEnd,
            node.range == null,
          ].join(' '),
      ],
    ];
  }
}
