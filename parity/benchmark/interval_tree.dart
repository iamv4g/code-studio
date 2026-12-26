import 'package:donaco/src/editor/common/model/interval_tree.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';

import 'measure.dart';

/// The same work as in `interval_tree.ts`: decorations of 5 characters, one in
/// each 20.
void main() {
  _measureDecorations(100);
  _measureDecorations(30000);
}

void _measureDecorations(int count) {
  final options = ModelDecorationOptions(description: 'test');
  final nodes = [
    for (var i = 0; i < count; i++)
      IntervalNode('$i', 20 * i, 20 * i + 5)..options = options,
  ];
  // In a scattered order. No size has the factor 7919.
  final scattered = [for (var i = 0; i < count; i++) nodes[i * 7919 % count]];
  IntervalTree fill() {
    final tree = IntervalTree();
    for (final node in scattered) {
      node.reset(node.start, node.end, versionId: 1, range: null);
      tree.insert(node);
    }
    return tree;
  }

  void clear(IntervalTree tree) {
    for (final node in scattered) {
      tree.resolveNode(node, 1);
      final start = node.cachedAbsoluteStart;
      final end = node.cachedAbsoluteEnd;
      tree.delete(node);
      node
        ..start = start
        ..end = end;
    }
  }

  var sum = 0;
  measure('$count decorations: insert, resolve and delete', count, (_) {
    clear(fill());
  });
  final tree = fill();
  final middle = 10 * count + 2;
  var version = 1;
  measure('$count decorations: type and delete a character', 200, (_) {
    for (var i = 0; i < 100; i++) {
      tree
        ..acceptReplace(middle, 0, 1, forceMoveMarkers: false)
        ..acceptReplace(middle, 1, 0, forceMoveMarkers: false);
    }
  });
  List<IntervalNode> search(int start, {bool isFiltered = false}) =>
      tree.intervalSearch(
        start,
        start + 1000,
        filterOwnerId: 0,
        filterOutValidation: isFiltered,
        filterFontDecorations: isFiltered,
        cachedVersionId: version,
        onlyMarginDecorations: false,
      );
  measure('$count decorations: search 1000 characters', 100, (_) {
    version++;
    for (var i = 0; i < 100; i++) {
      sum += search(i * 7919 % count * 20).length;
    }
  });
  measure('$count decorations: search with filters', 100, (_) {
    version++;
    for (var i = 0; i < 100; i++) {
      sum += search(i * 7919 % count * 20, isFiltered: true).length;
    }
  });
  measure('$count decorations: get all', count, (_) {
    sum += tree.getAllInOrder().length;
  });
  keep(sum);
  final found = search(middle);
  check(
    '$count decorations',
    '${found.length} ${found.first.cachedAbsoluteStart} '
        '${found.last.cachedAbsoluteEnd}',
  );
}
