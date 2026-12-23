import 'piece_tree_base.dart';

enum NodeColor { black, red }

/// A node of a [RedBlackTree], which holds one [piece].
class TreeNode(var Piece piece, var NodeColor color) {
  late TreeNode parent = this;
  late TreeNode left = this;
  late TreeNode right = this;

  /// The length of the text in the left subtree.
  int sizeLeft = 0;

  /// The number of line feeds in the left subtree.
  int lineFeedsLeft = 0;

  /// Whether the node was deleted from its tree.
  bool get isDetached => _isDetached;
  bool _isDetached = false;

  /// The node after this one in the text, or [kSentinel].
  TreeNode get next {
    if (right != kSentinel) {
      return right.leftmost;
    }
    var node = this;
    while (node.parent != kSentinel && node.parent.left != node) {
      node = node.parent;
    }
    return node.parent;
  }

  /// The node before this one in the text, or [kSentinel].
  TreeNode get prev {
    if (left != kSentinel) {
      return left.rightmost;
    }
    var node = this;
    while (node.parent != kSentinel && node.parent.right != node) {
      node = node.parent;
    }
    return node.parent;
  }

  /// The first node of this subtree.
  TreeNode get leftmost {
    var node = this;
    while (node.left != kSentinel) {
      node = node.left;
    }
    return node;
  }

  /// The last node of this subtree.
  TreeNode get rightmost {
    var node = this;
    while (node.right != kSentinel) {
      node = node.right;
    }
    return node;
  }

  /// The length and the line feeds of the text in this subtree.
  (int, int) _measure() {
    var size = 0;
    var lineFeeds = 0;
    for (var node = this; node != kSentinel; node = node.right) {
      size += node.sizeLeft + node.piece.length;
      lineFeeds += node.lineFeedsLeft + node.piece.lineFeedCount;
    }
    return (size, lineFeeds);
  }

  void _detach() {
    _isDetached = true;
    parent = left = right = kSentinel;
  }
}

/// Stands for every leaf and for the parent of the root. It is black and its
/// piece is empty. A deletion uses its parent for a while.
final TreeNode kSentinel = TreeNode(Piece.empty, .black);

/// The pieces of a text in order. Each node knows how much text is to its left,
/// so that a position is found in logarithmic time.
class RedBlackTree {
  TreeNode root = kSentinel;

  bool get isEmpty => root == kSentinel;

  /// The length and the line feeds of the text.
  (int, int) measure() => root._measure();

  /// The nodes in the order of the text.
  ///
  /// The tree must not change while this is read.
  Iterable<TreeNode> get nodes sync* {
    if (isEmpty) {
      return;
    }
    for (var node = root.leftmost; node != kSentinel; node = node.next) {
      yield node;
    }
  }

  /// Inserts [piece] after [node].
  ///
  /// ```text
  ///      node              node
  ///     /  \              /  \
  ///    a   b    <----   a    b
  ///                         /
  ///                        z
  /// ```
  ///
  /// The tree must be empty when [node] is null.
  TreeNode insertRight(TreeNode? node, Piece piece) {
    final z = _newNode(piece);
    if (isEmpty) {
      root = z;
    } else if (node!.right == kSentinel) {
      node.right = z;
      z.parent = node;
    } else {
      final nextNode = node.right.leftmost;
      nextNode.left = z;
      z.parent = nextNode;
    }
    _fixInsert(z);
    return z;
  }

  /// Inserts [piece] before [node].
  ///
  /// ```text
  ///      node              node
  ///     /  \              /  \
  ///    a   b     ---->   a    b
  ///                       \
  ///                        z
  /// ```
  ///
  /// The tree must be empty when [node] is null.
  TreeNode insertLeft(TreeNode? node, Piece piece) {
    final z = _newNode(piece);
    if (isEmpty) {
      root = z;
    } else if (node!.left == kSentinel) {
      node.left = z;
      z.parent = node;
    } else {
      final prevNode = node.left.rightmost; // a
      prevNode.right = z;
      z.parent = prevNode;
    }
    _fixInsert(z);
    return z;
  }

  static TreeNode _newNode(Piece piece) => TreeNode(piece, .red)
    ..parent = kSentinel
    ..left = kSentinel
    ..right = kSentinel;

  void _leftRotate(TreeNode x) {
    final y = x.right;

    // fix size left
    y.sizeLeft += x.sizeLeft + x.piece.length;
    y.lineFeedsLeft += x.lineFeedsLeft + x.piece.lineFeedCount;
    x.right = y.left;

    if (y.left != kSentinel) {
      y.left.parent = x;
    }
    _replaceChild(x, y);
    y.left = x;
    x.parent = y;
  }

  void _rightRotate(TreeNode y) {
    final x = y.left;
    y.left = x.right;
    if (x.right != kSentinel) {
      x.right.parent = y;
    }

    // fix size left
    y.sizeLeft -= x.sizeLeft + x.piece.length;
    y.lineFeedsLeft -= x.lineFeedsLeft + x.piece.lineFeedCount;

    _replaceChild(y, x);
    x.right = y;
    y.parent = x;
  }

  /// Puts [replacement] in the place that [node] has below its parent.
  void _replaceChild(TreeNode node, TreeNode replacement) {
    final parent = replacement.parent = node.parent;
    if (parent == kSentinel) {
      root = replacement;
    } else if (parent.left == node) {
      parent.left = replacement;
    } else {
      parent.right = replacement;
    }
  }

  /// Deletes the node [z].
  void delete(TreeNode z) {
    // y is the node that leaves its place, x the one that takes it.
    final TreeNode x;
    final TreeNode y;
    if (z.left == kSentinel) {
      y = z;
      x = y.right;
    } else if (z.right == kSentinel) {
      y = z;
      x = y.left;
    } else {
      y = z.right.leftmost;
      x = y.right;
    }

    if (y == root) {
      root = x;
      // if x is the sentinel, we are removing the only node
      x.color = .black;
      z._detach();
      _resetSentinel();
      root.parent = kSentinel;
      return;
    }

    final yWasRed = y.color == .red;

    if (y == y.parent.left) {
      y.parent.left = x;
    } else {
      y.parent.right = x;
    }

    if (y == z) {
      x.parent = y.parent;
      _recomputeMetadata(x);
    } else {
      x.parent = y.parent == z ? y : y.parent;

      // as we make changes to x's hierarchy, update sizeLeft of subtree first
      _recomputeMetadata(x);

      y.left = z.left;
      y.right = z.right;
      y.color = z.color;
      _replaceChild(z, y);

      if (y.left != kSentinel) {
        y.left.parent = y;
      }
      if (y.right != kSentinel) {
        y.right.parent = y;
      }
      // update metadata
      // we replace z with y, so in this sub tree, the length change is the
      // length of z
      y.sizeLeft = z.sizeLeft;
      y.lineFeedsLeft = z.lineFeedsLeft;
      _recomputeMetadata(y);
    }

    z._detach();

    if (x.parent.left == x) {
      final parent = x.parent;
      final (size, lineFeeds) = x._measure();
      final sizeDelta = size - parent.sizeLeft;
      final lineFeedDelta = lineFeeds - parent.lineFeedsLeft;
      if (sizeDelta != 0 || lineFeedDelta != 0) {
        parent.sizeLeft = size;
        parent.lineFeedsLeft = lineFeeds;
        updateMetadata(parent, sizeDelta, lineFeedDelta);
      }
    }

    _recomputeMetadata(x.parent);

    if (!yWasRed) {
      _fixDelete(x);
    }
    _resetSentinel();
  }

  void _fixDelete(TreeNode x) {
    while (x != root && x.color == .black) {
      if (x == x.parent.left) {
        var w = x.parent.right;

        if (w.color == .red) {
          w.color = .black;
          x.parent.color = .red;
          _leftRotate(x.parent);
          w = x.parent.right;
        }

        if (w.left.color == .black && w.right.color == .black) {
          w.color = .red;
          x = x.parent;
        } else {
          if (w.right.color == .black) {
            w.left.color = .black;
            w.color = .red;
            _rightRotate(w);
            w = x.parent.right;
          }

          w.color = x.parent.color;
          x.parent.color = .black;
          w.right.color = .black;
          _leftRotate(x.parent);
          x = root;
        }
      } else {
        var w = x.parent.left;

        if (w.color == .red) {
          w.color = .black;
          x.parent.color = .red;
          _rightRotate(x.parent);
          w = x.parent.left;
        }

        if (w.left.color == .black && w.right.color == .black) {
          w.color = .red;
          x = x.parent;
        } else {
          if (w.left.color == .black) {
            w.right.color = .black;
            w.color = .red;
            _leftRotate(w);
            w = x.parent.left;
          }

          w.color = x.parent.color;
          x.parent.color = .black;
          w.left.color = .black;
          _rightRotate(x.parent);
          x = root;
        }
      }
    }
    x.color = .black;
  }

  static void _resetSentinel() => kSentinel.parent = kSentinel;

  void _fixInsert(TreeNode x) {
    _recomputeMetadata(x);

    while (x != root && x.parent.color == .red) {
      if (x.parent == x.parent.parent.left) {
        final y = x.parent.parent.right;

        if (y.color == .red) {
          x.parent.color = .black;
          y.color = .black;
          x.parent.parent.color = .red;
          x = x.parent.parent;
        } else {
          if (x == x.parent.right) {
            x = x.parent;
            _leftRotate(x);
          }

          x.parent.color = .black;
          x.parent.parent.color = .red;
          _rightRotate(x.parent.parent);
        }
      } else {
        final y = x.parent.parent.left;

        if (y.color == .red) {
          x.parent.color = .black;
          y.color = .black;
          x.parent.parent.color = .red;
          x = x.parent.parent;
        } else {
          if (x == x.parent.left) {
            x = x.parent;
            _rightRotate(x);
          }

          x.parent.color = .black;
          x.parent.parent.color = .red;
          _leftRotate(x.parent.parent);
        }
      }
    }

    root.color = .black;
  }

  /// Tells the nodes above [x] that the length and the number of line feeds in
  /// its subtree changed.
  void updateMetadata(TreeNode x, int sizeDelta, int lineFeedDelta) {
    while (x != root && x != kSentinel) {
      final parent = x.parent;
      if (parent.left == x) {
        parent.sizeLeft += sizeDelta;
        parent.lineFeedsLeft += lineFeedDelta;
      }
      x = parent;
    }
  }

  void _recomputeMetadata(TreeNode x) {
    // go upwards till the node whose left subtree is changed.
    while (x != root && x == x.parent.right) {
      x = x.parent;
    }
    if (x == root) {
      // well, it means we add a node to the end (inorder)
      return;
    }

    // x is the node whose left subtree is changed.
    x = x.parent;

    final (size, lineFeeds) = x.left._measure();
    final sizeDelta = size - x.sizeLeft;
    final lineFeedDelta = lineFeeds - x.lineFeedsLeft;
    x.sizeLeft = size;
    x.lineFeedsLeft = lineFeeds;

    // go upwards till root. O(logN)
    if (sizeDelta != 0 || lineFeedDelta != 0) {
      updateMetadata(x, sizeDelta, lineFeedDelta);
    }
  }
}
