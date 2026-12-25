import 'ast.dart';

/// Concatenates a list of (2,3) trees into a single (2,3) tree.
///
/// This mutates [items] and the nodes in it! If all items have the same
/// height, this function has runtime O(items.length). Otherwise, it has runtime
/// O(items.length * max(log(items.length), items.max(i => i.height))).
AstNode? concat23Trees(List<AstNode> items) {
  if (items.length < 2) {
    return items.firstOrNull;
  }

  var i = 0;

  /// Reads nodes of the same height and concatenates them to a single node.
  AstNode? readNode() {
    if (i >= items.length) {
      return null;
    }
    final start = i;
    final height = items[start].listHeight;

    i++;
    while (i < items.length && items[i].listHeight == height) {
      i++;
    }
    return concat23TreesOfSameHeight(items, start: start, end: i);
  }

  // The items might not have the same height.
  // We merge all items by using a binary concat operator.
  var first = readNode()!; // There must be a first item
  var second = readNode();
  if (second == null) {
    return first;
  }

  for (var item = readNode(); item != null; item = readNode()) {
    // Prefer concatenating smaller trees, as the runtime of concat depends on
    // the tree height.
    if (_heightDiff(first, second!) <= _heightDiff(second, item)) {
      first = _concat(first, second);
      second = item;
    } else {
      second = _concat(second, item);
    }
  }
  return _concat(first, second!);
}

/// Concatenates the (2,3) trees from [start] to [end] of [items], which have
/// one [AstNode.listHeight], into a single one.
///
/// This mutates that part of [items]!
AstNode? concat23TreesOfSameHeight(
  List<AstNode> items, {
  int start = 0,
  int? end,
  bool createImmutableLists = false,
}) {
  var length = (end ?? items.length) - start;
  if (length < 2) {
    return length == 0 ? null : items[start];
  }

  // All trees have the same height, just create parent nodes.
  while (length > 3) {
    final newLength = length >> 1;
    for (var i = 0; i < newLength; i++) {
      items[start + i] = _createParent(
        items,
        start + (i << 1),
        // Only the last one can have 3 children.
        hasThree: i == newLength - 1 && length.isOdd,
        immutable: createImmutableLists,
      );
    }
    length = newLength;
  }
  return _createParent(
    items,
    start,
    hasThree: length == 3,
    immutable: createImmutableLists,
  );
}

ListAstNode _createParent(
  List<AstNode> items,
  int index, {
  required bool hasThree,
  required bool immutable,
}) => ListAstNode.create23(
  items[index],
  items[index + 1],
  hasThree ? items[index + 2] : null,
  immutable: immutable,
);

int _heightDiff(AstNode node1, AstNode node2) =>
    (node1.listHeight - node2.listHeight).abs();

AstNode _concat(AstNode node1, AstNode node2) =>
    switch (node1.listHeight - node2.listHeight) {
      0 => ListAstNode.create23(node1, node2, null),
      // node1 is the tree we want to insert into
      > 0 => _append(node1 as ListAstNode, node2),
      _ => _prepend(node2 as ListAstNode, node1),
    };

/// Appends [node] to the end of the (2,3) tree [list], which is higher.
/// Returns the new root.
AstNode _append(ListAstNode list, AstNode node) {
  final root = list.toMutable();
  // The lists on the way to the place of the node, the lowest one last.
  final parents = [root];
  while (parents.last.listHeight > node.listHeight + 1) {
    parents.add(parents.last.makeLastElementMutable()! as ListAstNode);
  }
  // The list beside the new node does not change, but a copy of it forgets its
  // minimum indentation, which may be that of another place in the text.
  parents.last.makeLastElementMutable();

  AstNode? rest = node;
  for (final parent in parents.reversed) {
    if (rest == null) {
      parent.handleChildrenChanged();
    } else if (parent.childrenLength >= 3) {
      // We need to split to maintain the (2,3) tree property.
      // Send the third element + the new element to the parent.
      rest = ListAstNode.create23(parent.unappendChild()!, rest, null);
    } else {
      parent.appendChildOfSameHeight(rest);
      rest = null;
    }
  }
  return rest == null ? root : ListAstNode.create23(root, rest, null);
}

/// Prepends [node] to the start of the (2,3) tree [list], which is higher.
/// Returns the new root.
AstNode _prepend(ListAstNode list, AstNode node) {
  final root = list.toMutable();
  final parents = [root];
  while (parents.last.listHeight > node.listHeight + 1) {
    parents.add(parents.last.makeFirstElementMutable()! as ListAstNode);
  }
  // As in _append
  parents.last.makeFirstElementMutable();

  AstNode? rest = node;
  for (final parent in parents.reversed) {
    if (rest == null) {
      parent.handleChildrenChanged();
    } else if (parent.childrenLength >= 3) {
      // Send the new element + the first element to the parent.
      rest = ListAstNode.create23(rest, parent.unprependChild()!, null);
    } else {
      parent.prependChildOfSameHeight(rest);
      rest = null;
    }
  }
  return rest == null ? root : ListAstNode.create23(rest, root, null);
}
