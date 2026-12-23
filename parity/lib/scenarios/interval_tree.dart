import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/interval_tree.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';

import '../scenario.dart';

/// Covers `intervalTree.ts`: decorations that edits move.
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
    // The offsets of a few texts are so large that the deltas have to be
    // corrected.
    final scale = rng.below(20) == 0 ? 1 << 27 : 1;
    int offset() => rng.below(40) * scale;
    int length() => rng.below(rng.below(4) == 0 ? 20 : 4) * scale;
    return [
      for (var i = rng.below(rng.below(200) == 0 ? 200 : 40); i > 0; i--)
        [
          rng.below(16),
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
    final tree = IntervalTree();
    final nodes = <IntervalNode>[];
    return [
      for (final (i, operation) in (input! as List<Object?>).indexed)
        _apply(tree, nodes, i, (operation! as List<Object?>).cast()),
    ];
  }

  static Object? _apply(
    IntervalTree tree,
    List<IntervalNode> nodes,
    int index,
    List<int> operation,
  ) {
    final [kind, place, offset, length, textLength, small, className, flags] =
        operation;
    bool flag(int bit) => flags & 1 << bit != 0;
    final node = nodes.isEmpty ? null : nodes[place % nodes.length];
    List<IntervalNode>? found;
    switch (kind) {
      case < 7:
        final node = IntervalNode('$index', offset, offset + length)
          ..ownerId = small
          ..options = ModelDecorationOptions(
            stickiness: TrackedRangeStickiness.values[place % 4],
            className: _classNames[className],
            glyphMarginClassName: flag(0) ? 'x' : null,
            collapseOnReplaceEdit: flag(1),
            affectsFont: flag(2),
          );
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
