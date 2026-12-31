import 'dart:math' as math;

import '../../../base/common/js_number.dart';
import '../core/range.dart';
import '../model.dart';
import 'piece_tree_text_buffer/rb_tree_base.dart' show NodeColor;
import 'text_model.dart';

/// The class names that decorations of the editor itself have.
extension type const ClassName._(String _) implements String {
  static const editorHintDecoration = ClassName._('squiggly-hint');
  static const editorInfoDecoration = ClassName._('squiggly-info');
  static const editorWarningDecoration = ClassName._('squiggly-warning');
  static const editorErrorDecoration = ClassName._('squiggly-error');
  static const editorUnnecessaryDecoration = ClassName._(
    'squiggly-unnecessary',
  );
  static const editorUnnecessaryInlineDecoration = ClassName._(
    'squiggly-inline-unnecessary',
  );
  static const editorDeprecatedInlineDecoration = ClassName._(
    'squiggly-inline-deprecated',
  );
}

/// The limit for [IntervalNode.delta] on both sides of 0.
///
/// Due to how deletion works (in order to avoid always walking the right
/// subtree of the deleted node), the deltas for nodes can grow and shrink
/// dramatically. Upstream has observed that they overflow the 53 bits of a
/// number of JavaScript unless they are corrected.
const _kMaxSafeDelta = 1 << 30;

/// An interval of an [IntervalTree], such as the range of a decoration.
class IntervalNode(final String id, var int start, var int end) {
  this {
    parent = left = right = this;
  }

  /// The place of the interval in the text is [start] and [end] with the
  /// [delta] of each node above that has this one in its right subtree.
  int delta = 0;

  /// The largest [end] in this subtree.
  int maxEnd = end;

  NodeColor color = .red;

  // The constructor sets these three. With an initializer here the web needs a
  // getter for them, and filling a tree takes longer.
  late IntervalNode parent;
  late IntervalNode left;
  late IntervalNode right;

  /// The editor that the interval belongs to, or 0.
  int ownerId = 0;

  /// Whether the node goes or comes with changes that its tree does not have
  /// yet.
  bool isInChanges = false;

  int cachedVersionId = 0;
  int cachedAbsoluteStart = start;
  int cachedAbsoluteEnd = end;

  /// The range of the cached offsets, once someone has asked for it.
  Range? range;

  /// The options of the decoration.
  ///
  /// What the tree asks of them is not copied here, because each field takes
  /// memory in every decoration, see `port/notes/model.md`.
  ModelDecorationOptions options = _noOptions;

  static final _noOptions = ModelDecorationOptions(
    description: 'none',
    stickiness: .neverGrowsWhenTypingAtEdges,
  );

  TrackedRangeStickiness get stickiness => options.stickiness;

  void reset(
    int start,
    int end, {
    required int versionId,
    required Range? range,
  }) {
    this.start = start;
    this.end = end;
    maxEnd = end;
    cachedVersionId = versionId;
    cachedAbsoluteStart = start;
    cachedAbsoluteEnd = end;
    this.range = range;
  }

  void setCachedOffsets(
    int absoluteStart,
    int absoluteEnd,
    int cachedVersionId,
  ) {
    if (this.cachedVersionId != cachedVersionId) {
      range = null;
    }
    this.cachedVersionId = cachedVersionId;
    cachedAbsoluteStart = absoluteStart;
    cachedAbsoluteEnd = absoluteEnd;
  }

  /// Changes [start] and [end] as the replacement of the text from [editStart]
  /// to [editEnd] by [textLength] characters does.
  ///
  /// This is a lot more complicated than strictly necessary to maintain the same
  /// behaviour as when decorations were implemented using two markers.
  void acceptEdit(
    int editStart,
    int editEnd,
    int textLength, {
    required bool forceMoveMarkers,
  }) {
    final ModelDecorationOptions(:stickiness, :collapseOnReplaceEdit) = options;
    final startSticksToPreviousCharacter =
        stickiness == .alwaysGrowsWhenTypingAtEdges ||
        stickiness == .growsOnlyWhenTypingBefore;
    final endSticksToPreviousCharacter =
        stickiness == .neverGrowsWhenTypingAtEdges ||
        stickiness == .growsOnlyWhenTypingBefore;

    final deletingCount = editEnd - editStart;
    final commonLength = math.min(deletingCount, textLength);

    final nodeStart = start;
    var startDone = false;

    final nodeEnd = end;
    var endDone = false;

    if (editStart <= nodeStart && nodeEnd <= editEnd && collapseOnReplaceEdit) {
      // This edit encompasses the entire decoration range
      // and the decoration has asked to become collapsed
      start = editStart;
      startDone = true;
      end = editStart;
      endDone = true;
    }

    {
      final _MarkerMoveSemantics semantics = forceMoveMarkers
          ? .forceMove
          : deletingCount > 0
          ? .forceStay
          : .markerDefined;
      startDone =
          startDone ||
          semantics.isBefore(
            nodeStart,
            editStart,
            sticksToPreviousCharacter: startSticksToPreviousCharacter,
          );
      endDone =
          endDone ||
          semantics.isBefore(
            nodeEnd,
            editStart,
            sticksToPreviousCharacter: endSticksToPreviousCharacter,
          );
    }

    if (commonLength > 0 && !forceMoveMarkers) {
      final _MarkerMoveSemantics semantics = deletingCount > textLength
          ? .forceStay
          : .markerDefined;
      startDone =
          startDone ||
          semantics.isBefore(
            nodeStart,
            editStart + commonLength,
            sticksToPreviousCharacter: startSticksToPreviousCharacter,
          );
      endDone =
          endDone ||
          semantics.isBefore(
            nodeEnd,
            editStart + commonLength,
            sticksToPreviousCharacter: endSticksToPreviousCharacter,
          );
    }

    {
      final _MarkerMoveSemantics semantics = forceMoveMarkers
          ? .forceMove
          : .markerDefined;
      if (!startDone &&
          semantics.isBefore(
            nodeStart,
            editEnd,
            sticksToPreviousCharacter: startSticksToPreviousCharacter,
          )) {
        start = editStart + textLength;
        startDone = true;
      }
      if (!endDone &&
          semantics.isBefore(
            nodeEnd,
            editEnd,
            sticksToPreviousCharacter: endSticksToPreviousCharacter,
          )) {
        end = editStart + textLength;
        endDone = true;
      }
    }

    // Finish
    final deltaColumn = textLength - deletingCount;
    if (!startDone) {
      start = math.max(0, nodeStart + deltaColumn);
    }
    if (!endDone) {
      end = math.max(0, nodeEnd + deltaColumn);
    }

    if (start > end) {
      end = start;
    }
  }

  void recomputeMaxEnd() => maxEnd = _computeMaxEnd();

  int _computeMaxEnd() {
    final sentinel = kSentinel;
    var maxEnd = end;
    if (left != sentinel) {
      maxEnd = math.max(maxEnd, left.maxEnd);
    }
    if (right != sentinel) {
      maxEnd = math.max(maxEnd, right.maxEnd + delta);
    }
    return maxEnd;
  }

  /// Corrects [maxEnd] here and above, up to the first node where it is right.
  void _recomputeMaxEndUpwards() {
    for (var node = this; node != kSentinel; node = node.parent) {
      final maxEnd = node._computeMaxEnd();
      if (node.maxEnd == maxEnd) {
        // no need to go further
        return;
      }
      node.maxEnd = maxEnd;
    }
  }

  /// Moves [start] and [end] by [offset], and [delta] too.
  void _shift(int offset) {
    start += offset;
    end += offset;
    delta += offset;
  }

  IntervalNode get _leftmost {
    var node = this;
    while (node.left != kSentinel) {
      node = node.left;
    }
    return node;
  }

  void _detach() => parent = left = right = kSentinel;
}

/// Where a marker goes that is at the start or the end of an edit.
enum _MarkerMoveSemantics {
  markerDefined,
  forceMove,
  forceStay;

  /// Whether the marker at [markerOffset] stays before [checkOffset].
  bool isBefore(
    int markerOffset,
    int checkOffset, {
    required bool sticksToPreviousCharacter,
  }) => switch (this) {
    _ when markerOffset != checkOffset => markerOffset < checkOffset,
    forceMove => false,
    forceStay => true,
    markerDefined => sticksToPreviousCharacter,
  };
}

/// Stands for every leaf and for the parent of the root. A deletion uses its
/// parent and its offsets for a while.
final IntervalNode kSentinel = IntervalNode('', 0, 0)..color = .black;

/// The intervals of a text, sorted by their start and then their end.
///
/// The red-black tree is based on the "Introduction to Algorithms" by Cormen,
/// Leiserson and Rivest. An edit moves all that is behind it by changing the
/// [IntervalNode.delta] of a few nodes.
///
/// A search passes over the subtrees that cannot overlap with an interval, see
/// https://en.wikipedia.org/wiki/Interval_tree#Augmented_tree. Two intervals A
/// and B overlap only when both A.low <= B.high and A.high >= B.low, so that it
/// can immediately skip:
///
///  a) all nodes to the right of nodes whose low value is past the end of the
///     given interval.
///  b) all nodes that have their maximum 'high' value below the start of the
///     given interval.
class IntervalTree {
  IntervalNode root = kSentinel;

  bool get isEmpty => root == kSentinel;

  bool _needsNormalizedDelta = false;

  /// Returns the nodes that overlap with the interval from [start] to [end] or
  /// touch it, and pass the filters.
  ///
  /// A [filterOwnerId] of 0 passes all nodes, and a node without an owner passes
  /// each filter. It sets the cached offsets of the overlapping nodes, also of
  /// those that do not pass.
  List<IntervalNode> intervalSearch(
    int start,
    int end, {
    required int filterOwnerId,
    required bool filterOutValidation,
    required bool filterFontDecorations,
    required int cachedVersionId,
    required bool onlyMarginDecorations,
  }) {
    final result = <IntervalNode>[];
    final sentinel = kSentinel;
    var node = root;
    if (node == sentinel || node.maxEnd < start) {
      return result;
    }
    // A recursion would take almost twice as long.
    var delta = 0;
    while (true) {
      // Go to the first node of this subtree that is not in case b) of the
      // class.
      while (node.left != sentinel && delta + node.left.maxEnd >= start) {
        node = node.left;
      }
      while (true) {
        final nodeStart = delta + node.start;
        if (nodeStart > end) {
          // Case a) of the class. All nodes that are left come after this one.
          return result;
        }
        final nodeEnd = delta + node.end;
        if (nodeEnd >= start) {
          // There is overlap
          node.setCachedOffsets(nodeStart, nodeEnd, cachedVersionId);
          if (_passes(
            node,
            filterOwnerId: filterOwnerId,
            filterOutValidation: filterOutValidation,
            filterFontDecorations: filterFontDecorations,
            onlyMarginDecorations: onlyMarginDecorations,
          )) {
            result.add(node);
          }
        }

        final right = node.right;
        if (right != sentinel && delta + node.delta + right.maxEnd >= start) {
          delta += node.delta;
          node = right;
          break;
        }
        // Go up to the first node that has this one on its left.
        var parent = node.parent;
        while (parent != sentinel && node == parent.right) {
          delta -= parent.delta;
          node = parent;
          parent = node.parent;
        }
        if (parent == sentinel) {
          return result;
        }
        node = parent;
      }
    }
  }

  /// Returns all nodes that pass the filters, see [intervalSearch], and sets the
  /// cached offsets of every node.
  List<IntervalNode> search({
    required int filterOwnerId,
    required bool filterOutValidation,
    required bool filterFontDecorations,
    required int cachedVersionId,
    required bool onlyMarginDecorations,
  }) => intervalSearch(
    -kMaxSafeInteger,
    kMaxSafeInteger,
    filterOwnerId: filterOwnerId,
    filterOutValidation: filterOutValidation,
    filterFontDecorations: filterFontDecorations,
    cachedVersionId: cachedVersionId,
    onlyMarginDecorations: onlyMarginDecorations,
  );

  static bool _passes(
    IntervalNode node, {
    required int filterOwnerId,
    required bool filterOutValidation,
    required bool filterFontDecorations,
    required bool onlyMarginDecorations,
  }) =>
      (filterOwnerId == 0 ||
          node.ownerId == 0 ||
          node.ownerId == filterOwnerId) &&
      !(filterOutValidation && node.options.isForValidation) &&
      !(filterFontDecorations && node.options.affectsFont) &&
      !(onlyMarginDecorations && node.options.glyphMarginClassName == null);

  /// Will not set `cachedAbsoluteStart` nor `cachedAbsoluteEnd` on the returned
  /// nodes!
  List<IntervalNode> collectNodesFromOwner(int ownerId) {
    final result = <IntervalNode>[];
    void visit(IntervalNode node) {
      if (node == kSentinel) {
        return;
      }
      visit(node.left);
      if (node.ownerId == ownerId) {
        result.add(node);
      }
      visit(node.right);
    }

    visit(root);
    return result;
  }

  /// Will not set `cachedAbsoluteStart` nor `cachedAbsoluteEnd` on the returned
  /// nodes!
  List<IntervalNode> collectNodesPostOrder() {
    final result = <IntervalNode>[];
    void visit(IntervalNode node) {
      if (node == kSentinel) {
        return;
      }
      visit(node.left);
      visit(node.right);
      result.add(node);
    }

    visit(root);
    return result;
  }

  void insert(IntervalNode node) {
    _insert(node);
    _normalizeDeltaIfNecessary();
  }

  void delete(IntervalNode node) {
    // For the check that the node is in this tree
    _deltaAbove(node);
    _delete(node);
    _normalizeDeltaIfNecessary();
  }

  /// Whether no node comes before the one on its left.
  bool get isInOrder {
    final sentinel = kSentinel;
    var lastStart = -kMaxSafeInteger;
    var lastEnd = -kMaxSafeInteger;
    bool visit(IntervalNode node, int delta) {
      if (node == sentinel) {
        return true;
      }
      if (!visit(node.left, delta)) {
        return false;
      }
      final start = node.start + delta;
      final end = node.end + delta;
      if (intervalCompare(lastStart, lastEnd, start, end) > 0) {
        return false;
      }
      lastStart = start;
      lastEnd = end;
      return visit(node.right, delta + node.delta);
    }

    return visit(root, 0);
  }

  /// Takes the nodes out for which [leaves] is true, and returns the others in
  /// their order, with their offsets from the start of the text. The tree must
  /// be made again from them with [build] before anything else.
  List<IntervalNode> takeApart(bool Function(IntervalNode node) leaves) {
    final sentinel = kSentinel;
    final result = <IntervalNode>[];
    void visit(IntervalNode node, int delta) {
      if (node.left != sentinel) {
        visit(node.left, delta);
      }
      if (!leaves(node)) {
        node
          ..start += delta
          ..end += delta;
        result.add(node);
      }
      if (node.right != sentinel) {
        visit(node.right, delta + node.delta);
      }
    }

    if (root != sentinel) {
      visit(root, 0);
    }
    root = sentinel;
    return result;
  }

  /// Makes the tree from [nodes], which are in order and have their offsets from
  /// the start of the text.
  void build(List<IntervalNode> nodes) {
    final sentinel = kSentinel;
    // All levels but the last one are full, and black.
    final lastLevel = nodes.length.bitLength - 1;
    IntervalNode buildPart(int from, int to, IntervalNode parent, int level) {
      if (from == to) {
        return sentinel;
      }
      final middle = (from + to) >> 1;
      final node = nodes[middle];
      final left = buildPart(from, middle, node, level + 1);
      final right = buildPart(middle + 1, to, node, level + 1);
      return node
        ..parent = parent
        ..left = left
        ..right = right
        ..delta = 0
        ..color = level == lastLevel && level > 0 ? .red : .black
        ..recomputeMaxEnd();
    }

    root = buildPart(0, nodes.length, sentinel, 0);
  }

  /// Sets the cached offsets of [node].
  void resolveNode(IntervalNode node, int cachedVersionId) {
    final delta = _deltaAbove(node);
    node.setCachedOffsets(
      node.start + delta,
      node.end + delta,
      cachedVersionId,
    );
  }

  /// Returns what the nodes above add to the offsets of [node].
  int _deltaAbove(IntervalNode node) {
    final sentinel = kSentinel;
    var delta = 0;
    var child = node;
    var parent = node.parent;
    // A node that is in no tree may be its own parent.
    while (parent != sentinel && parent != child) {
      if (child == parent.right) {
        delta += parent.delta;
      }
      child = parent;
      parent = child.parent;
    }
    if (child != root) {
      throw StateError('The node is not in the tree');
    }
    return delta;
  }

  /// Moves the intervals as the replacement of [length] characters at [offset]
  /// by [textLength] others does.
  ///
  /// Returns whether the nodes are in another order than before.
  bool acceptReplace(
    int offset,
    int length,
    int textLength, {
    required bool forceMoveMarkers,
  }) {
    if (root == kSentinel) {
      return false;
    }
    // Our strategy is to remove all directly impacted nodes, and then add them
    // back to the tree.
    final end = offset + length;

    // (1) collect all nodes that are intersecting this edit as nodes of interest
    final nodesOfInterest = _searchForEditing(offset, end);

    // (2) remove all nodes that are intersecting this edit
    nodesOfInterest.forEach(_delete);
    _normalizeDeltaIfNecessary();

    // (3) edit all tree nodes except the nodes of interest
    _noOverlapReplace(offset, end, textLength);
    _normalizeDeltaIfNecessary();

    // (4) edit the nodes of interest and insert them back in the tree
    var hasOtherOrder = false;
    var lastStart = 0, lastEnd = 0;
    for (final node in nodesOfInterest) {
      node
        ..start = node.cachedAbsoluteStart
        ..end = node.cachedAbsoluteEnd
        ..acceptEdit(
          offset,
          end,
          textLength,
          forceMoveMarkers: forceMoveMarkers,
        )
        ..maxEnd = node.end;
      // Each one is put behind those with an equal range, so that only one that comes
      // before the one in front of it changes the order. Of the other nodes none can
      // have the range of one of these.
      hasOtherOrder =
          hasOtherOrder ||
          intervalCompare(lastStart, lastEnd, node.start, node.end) > 0;
      lastStart = node.start;
      lastEnd = node.end;
      _insert(node);
    }
    _normalizeDeltaIfNecessary();
    return hasOtherOrder;
  }

  List<IntervalNode> getAllInOrder() => search(
    filterOwnerId: 0,
    filterOutValidation: false,
    filterFontDecorations: false,
    cachedVersionId: 0,
    onlyMarginDecorations: false,
  );

  // #region Delta Normalization

  void _checkDelta(IntervalNode node) {
    if (node.delta.abs() > _kMaxSafeDelta) {
      _needsNormalizedDelta = true;
    }
  }

  void _normalizeDeltaIfNecessary() {
    if (!_needsNormalizedDelta) {
      return;
    }
    _needsNormalizedDelta = false;

    void visit(IntervalNode node, int delta) {
      if (node == kSentinel) {
        return;
      }
      visit(node.left, delta);
      visit(node.right, delta + node.delta);
      node
        ..start += delta
        ..end += delta
        ..delta = 0
        ..recomputeMaxEnd();
    }

    visit(root, 0);
  }

  // #endregion

  // #region Editing

  List<IntervalNode> _searchForEditing(int start, int end) => intervalSearch(
    start,
    end,
    filterOwnerId: 0,
    filterOutValidation: false,
    filterFontDecorations: false,
    cachedVersionId: 0,
    onlyMarginDecorations: false,
  );

  void _noOverlapReplace(int start, int end, int textLength) {
    final editDelta = textLength - (end - start);
    void visit(IntervalNode node, int delta) {
      if (node == kSentinel || delta + node.maxEnd < start) {
        // cover case b) of the class
        return;
      }
      visit(node.left, delta);
      if (delta + node.start > end) {
        // cover case a) of the class: the delta moves the right subtree
        node._shift(editDelta);
        _checkDelta(node);
      } else {
        visit(node.right, delta + node.delta);
      }
      node.recomputeMaxEnd();
    }

    visit(root, 0);
  }

  // #endregion

  // #region Insertion

  void _insert(IntervalNode node) {
    if (root == kSentinel) {
      node
        ..parent = kSentinel
        ..left = kSentinel
        ..right = kSentinel
        ..color = .black;
      root = node;
      return;
    }

    _insertLeaf(node);
    node.parent._recomputeMaxEndUpwards();

    // repair tree
    var x = node;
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

  void _insertLeaf(IntervalNode z) {
    final sentinel = kSentinel;
    var delta = 0;
    var x = root;
    final IntervalNode(start: absoluteStart, end: absoluteEnd) = z;
    while (true) {
      final order = intervalCompare(
        absoluteStart,
        absoluteEnd,
        x.start + delta,
        x.end + delta,
      );
      if (order < 0) {
        // this node should be inserted to the left
        // => it is not affected by the node's delta
        if (x.left == sentinel) {
          x.left = z;
          break;
        }
        x = x.left;
      } else {
        // this node should be inserted to the right
        // => it is affected by the node's delta
        delta += x.delta;
        if (x.right == sentinel) {
          x.right = z;
          break;
        }
        x = x.right;
      }
    }

    z
      ..start -= delta
      ..end -= delta
      ..maxEnd -= delta
      ..parent = x
      ..left = kSentinel
      ..right = kSentinel
      ..color = .red;
  }

  // #endregion

  // #region Deletion

  void _delete(IntervalNode z) {
    final IntervalNode x;
    final IntervalNode y;

    // RB-DELETE except we don't swap z and y in case c)
    // i.e. we always delete what's pointed at by z.

    if (z.left == kSentinel) {
      x = z.right;
      y = z;

      // x's delta is no longer influenced by z's delta
      x._shift(z.delta);
      _checkDelta(x);
    } else if (z.right == kSentinel) {
      x = z.left;
      y = z;
    } else {
      y = z.right._leftmost;
      x = y.right;

      // y's delta is no longer influenced by z's delta,
      // but we don't want to walk the entire right-hand-side subtree of x.
      // we therefore maintain z's delta in y, and adjust only x
      x._shift(y.delta);
      _checkDelta(x);

      y
        ..start += z.delta
        ..end += z.delta
        ..delta = z.delta;
      _checkDelta(y);
    }

    if (y == root) {
      root = x;
      x.color = .black;

      z._detach();
      _resetSentinel();
      x.recomputeMaxEnd();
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
    } else {
      x.parent = y.parent == z ? y : y.parent;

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
    }

    z._detach();

    if (!yWasRed) {
      x._recomputeMaxEndUpwards();
    }
    x.parent._recomputeMaxEndUpwards();
    if (y != z) {
      y._recomputeMaxEndUpwards();
      y.parent._recomputeMaxEndUpwards();
    }

    if (!yWasRed) {
      _fixDelete(x);
    }
    _resetSentinel();
  }

  void _fixDelete(IntervalNode x) {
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

  static void _resetSentinel() => kSentinel
    ..parent = kSentinel
    ..delta =
        0 // optional
    ..start =
        0 // optional
    ..end = 0; // optional

  // #endregion

  // #region Rotations

  void _leftRotate(IntervalNode x) {
    final y = x.right; // set y.

    // y's delta is no longer influenced by x's delta
    y._shift(x.delta);
    _checkDelta(y);

    x.right = y.left; // turn y's left subtree into x's right subtree.
    if (y.left != kSentinel) {
      y.left.parent = x;
    }
    _replaceChild(x, y);

    y.left = x; // put x on y's left.
    x.parent = y;

    x.recomputeMaxEnd();
    y.recomputeMaxEnd();
  }

  void _rightRotate(IntervalNode y) {
    final x = y.left;

    // Not -x.delta: on the web that is -0 for 0, with which V8 keeps the offsets
    // of all nodes as floating-point numbers. To fill a large tree then takes
    // almost twice as long.
    y._shift(0 - x.delta);
    _checkDelta(y);

    y.left = x.right;
    if (x.right != kSentinel) {
      x.right.parent = y;
    }
    _replaceChild(y, x);

    x.right = y;
    y.parent = x;

    y.recomputeMaxEnd();
    x.recomputeMaxEnd();
  }

  /// Puts [replacement] in the place that [node] has below its parent.
  void _replaceChild(IntervalNode node, IntervalNode replacement) {
    final parent = replacement.parent = node.parent;
    if (parent == kSentinel) {
      root = replacement;
    } else if (parent.left == node) {
      parent.left = replacement;
    } else {
      parent.right = replacement;
    }
  }

  // #endregion
}

/// Orders intervals by their start and then by their end.
int intervalCompare(int aStart, int aEnd, int bStart, int bEnd) =>
    aStart == bStart ? aEnd - bEnd : aStart - bStart;
