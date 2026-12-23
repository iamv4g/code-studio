import 'ast.dart';
import 'length.dart';

/// Allows to efficiently find a longest child at a given offset in a fixed
/// node.
///
/// The requested offsets must increase monotonously.
class NodeReader(AstNode node) {
  /// The next node and its parents, each with its place in the one before it.
  final List<({AstNode node, Length offset, int index})> _path = [
    (node: node, offset: .zero, index: 0),
  ];
  Length _lastOffset = .zero;

  /// Returns the longest node at [offset] for which [test] is true.
  ///
  /// [offset] must be greater than or equal to the last offset this method has
  /// been called with!
  AstNode? readLongestNodeAt(Length offset, bool Function(AstNode node) test) {
    if (offset.isLessThan(_lastOffset)) {
      throw ArgumentError('Invalid offset');
    }
    _lastOffset = offset;

    // Find the longest node of all those that are closest to the current
    // offset.
    while (_path.isNotEmpty) {
      final (:node, offset: nodeOffset, index: _) = _path.last;
      if (offset.isLessThan(nodeOffset)) {
        // The next best node is not here yet.
        // The reader must advance before a cached node is hit.
        return null;
      }

      final isAtNode = nodeOffset == offset;
      if (isAtNode && test(node)) {
        _nextNodeAfterCurrent();
        return node;
      }

      if (!isAtNode &&
          nodeOffset.add(node.length).isLessThanOrEqualTo(offset)) {
        // The reader is after the end of the current node.
        _nextNodeAfterCurrent();
      } else if (_getNextChildIndex(node, 0) case final index?) {
        // The reader is somewhere in the current node, or looks for a shorter
        // one. Go to the first child and repeat.
        _path.add((
          node: node.getChild(index)!,
          offset: nodeOffset,
          index: index,
        ));
      } else {
        _nextNodeAfterCurrent();
        if (isAtNode) {
          // There is no shorter node.
          return null;
        }
      }
    }
    return null;
  }

  /// Navigates to the longest node that continues after the current node.
  void _nextNodeAfterCurrent() {
    while (true) {
      final current = _path.removeLast();
      if (_path.isEmpty) {
        // That was the root: there is no next node.
        return;
      }
      final parent = _path.last.node;
      if (_getNextChildIndex(parent, current.index + 1) case final index?) {
        _path.add((
          node: parent.getChild(index)!,
          offset: current.offset.add(current.node.length),
          index: index,
        ));
        return;
      }
      // The parent is fully consumed, too.
    }
  }
}

/// The index of the first child of [node] from [index] on that is not null.
int? _getNextChildIndex(AstNode node, int index) {
  for (var i = index; i < node.childrenLength; i++) {
    if (node.getChild(i) != null) {
      return i;
    }
  }
  return null;
}
