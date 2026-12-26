import 'dart:math';

import '../../../../../base/common/errors.dart';
import '../../../../../base/common/js_number.dart';
import '../../../core/cursor_columns.dart';
import '../../../languages/supports/language_brackets_configuration.dart';
import '../../../model.dart';
import 'length.dart';
import 'small_immutable_set.dart';

/// A node of the tree of brackets.
sealed class AstNode(Length length) {
  Length _length = length;

  /// The length of the entire node, which should equal the sum of lengths of
  /// all children.
  Length get length => _length;

  int get childrenLength;

  /// Might return null even if [index] is smaller than [childrenLength].
  AstNode? getChild(int index);

  /// Try to avoid using this property, as implementations might need to
  /// allocate the resulting list.
  List<AstNode> get children;

  /// The set of all (potentially) missing opening bracket ids in this node.
  ///
  /// E.g. in `{ ] ) }` that set is {`[`, `(` }.
  SmallImmutableSet get missingOpeningBracketIds;

  /// In case of a list, the height of the (2,3) tree, and otherwise 0.
  int get listHeight;

  /// Whether a parser that comes to this node again can take it as it is.
  ///
  /// [openBracketIds] are the opening brackets that have not yet been closed.
  bool canBeReused(SmallImmutableSet openBracketIds);

  /// Flattens all lists in this tree. Only for debugging.
  AstNode flattenLists();

  /// Creates a deep clone.
  AstNode deepClone();

  /// The smallest indentation, in visible columns, of the lines that start in a
  /// [TextAstNode] of this node and are not blank, or [kMaxSafeInteger] if there
  /// is none.
  ///
  /// [offset] is the start of this node in [textModel].
  int computeMinIndentation(Length offset, ITextModel textModel);
}

/// A bracket pair including its child (e.g. `{ ... }`).
///
/// Might be unclosed. Immutable, if all children are immutable.
class PairAstNode._(
  super.length,
  final BracketAstNode openingBracket,
  final AstNode? child,
  final BracketAstNode? closingBracket,
  @override final SmallImmutableSet missingOpeningBracketIds,
) extends AstNode {
  new(
    BracketAstNode openingBracket,
    AstNode? child,
    BracketAstNode? closingBracket,
  ) : this._(
        openingBracket.length
            .add(child?.length ?? .zero)
            .add(closingBracket?.length ?? .zero),
        openingBracket,
        child,
        closingBracket,
        child?.missingOpeningBracketIds ?? .empty,
      );

  @override
  int get listHeight => 0;

  @override
  int get childrenLength => 3;

  @override
  AstNode? getChild(int index) => switch (index) {
    0 => openingBracket,
    1 => child,
    2 => closingBracket,
    _ => throw RangeError.index(index, this, null, null, childrenLength),
  };

  @override
  List<AstNode> get children => [openingBracket, ?child, ?closingBracket];

  @override
  bool canBeReused(SmallImmutableSet openBracketIds) =>
      // Unclosed pair nodes only end at the end of the document or when a
      // parent node is closed.
      //
      // This could be improved: only return false if some next token is neither
      // null nor a bracket that closes a parent.
      closingBracket != null &&
      !openBracketIds.intersects(missingOpeningBracketIds);

  @override
  PairAstNode flattenLists() => PairAstNode(
    openingBracket.flattenLists(),
    child?.flattenLists(),
    closingBracket?.flattenLists(),
  );

  @override
  PairAstNode deepClone() => PairAstNode._(
    length,
    openingBracket.deepClone(),
    child?.deepClone(),
    closingBracket?.deepClone(),
    missingOpeningBracketIds,
  );

  @override
  int computeMinIndentation(Length offset, ITextModel textModel) =>
      child?.computeMinIndentation(
        offset.add(openingBracket.length),
        textModel,
      ) ??
      kMaxSafeInteger;
}

/// A list of nodes with the same [listHeight], which is one below its own.
sealed class ListAstNode._(
  super.length,
  @override final int listHeight,
  SmallImmutableSet missingOpeningBracketIds,
) extends AstNode {
  /// Whether the children of this node must stay the same.
  bool get _immutable;

  factory(List<AstNode> items, {bool immutable = false}) {
    if (items.isEmpty) {
      return ListAstNode.empty();
    }
    final (length, missingOpeningBracketIds) = _sum(items);
    return _ArrayListAstNode(
      length,
      items.first.listHeight + 1,
      items,
      missingOpeningBracketIds,
      immutable,
    );
  }

  factory empty() => _ArrayListAstNode(.zero, 0, const [], .empty, true);

  /// This one uses more memory-efficient list nodes that can only store 2 or 3
  /// children.
  factory create23(
    AstNode item1,
    AstNode item2,
    AstNode? item3, {
    bool immutable = false,
  }) {
    if (item1.listHeight != item2.listHeight ||
        item3 != null && item1.listHeight != item3.listHeight) {
      throw ArgumentError('Invalid list heights');
    }
    final length = _TwoThreeListAstNode._sumLengths(item1, item2, item3);
    final height = item1.listHeight + 1;
    final missingIds = _TwoThreeListAstNode._mergeMissingIds(
      item1,
      item2,
      item3,
    );
    return immutable
        ? _ImmutableTwoThreeListAstNode(
            length,
            height,
            item1,
            item2,
            item3,
            missingIds,
          )
        : _TwoThreeListAstNode(length, height, item1, item2, item3, missingIds);
  }

  SmallImmutableSet _missingOpeningBracketIds = missingOpeningBracketIds;
  int? _cachedMinIndentation;

  @override
  SmallImmutableSet get missingOpeningBracketIds => _missingOpeningBracketIds;

  static (Length, SmallImmutableSet) _sum(List<AstNode> items) {
    var length = items.first.length;
    var missingOpeningBracketIds = items.first.missingOpeningBracketIds;
    for (var i = 1; i < items.length; i++) {
      length = length.add(items[i].length);
      missingOpeningBracketIds = missingOpeningBracketIds.merge(
        items[i].missingOpeningBracketIds,
      );
    }
    return (length, missingOpeningBracketIds);
  }

  void _throwIfImmutable() {
    if (_immutable) {
      throw UnsupportedError('this instance is immutable');
    }
  }

  void _setChild(int index, AstNode node);

  AstNode? makeLastElementMutable() => _makeMutable(childrenLength - 1);

  AstNode? makeFirstElementMutable() => _makeMutable(0);

  AstNode? _makeMutable(int index) {
    _throwIfImmutable();
    if (childrenLength == 0) {
      return null;
    }
    final child = getChild(index)!;
    if (child is! ListAstNode) {
      return child;
    }
    final mutable = child.toMutable();
    if (!identical(child, mutable)) {
      _setChild(index, mutable);
    }
    return mutable;
  }

  @override
  bool canBeReused(SmallImmutableSet openBracketIds) {
    if (openBracketIds.intersects(missingOpeningBracketIds)) {
      return false;
    }

    if (childrenLength == 0) {
      // Don't reuse empty lists.
      return false;
    }

    AstNode lastChild = this;
    while (lastChild is ListAstNode) {
      final lastLength = lastChild.childrenLength;
      if (lastLength == 0) {
        // Empty lists should never be contained in other lists.
        throw BugIndicatingError();
      }
      lastChild = lastChild.getChild(lastLength - 1)!;
    }

    return lastChild.canBeReused(openBracketIds);
  }

  /// Updates what this node knows of its children.
  void handleChildrenChanged() {
    _throwIfImmutable();
    _updateSums();
    _cachedMinIndentation = null;
  }

  /// Updates [length] and [missingOpeningBracketIds].
  void _updateSums();

  @override
  ListAstNode flattenLists() => ListAstNode([
    for (final child in children)
      ...switch (child.flattenLists()) {
        ListAstNode(:final children) => children,
        final node => [node],
      },
  ]);

  @override
  int computeMinIndentation(Length offset, ITextModel textModel) {
    if (_cachedMinIndentation case final cached?) {
      return cached;
    }

    var minIndentation = kMaxSafeInteger;
    var childOffset = offset;
    for (final child in children) {
      minIndentation = min(
        minIndentation,
        child.computeMinIndentation(childOffset, textModel),
      );
      childOffset = childOffset.add(child.length);
    }
    return _cachedMinIndentation = minIndentation;
  }

  /// Creates a shallow clone that is mutable, or itself if it is already
  /// mutable.
  ListAstNode toMutable();

  void appendChildOfSameHeight(AstNode node);
  AstNode? unappendChild();
  void prependChildOfSameHeight(AstNode node);
  AstNode? unprependChild();
}

class _TwoThreeListAstNode(
  super.length,
  super.listHeight,
  var AstNode _item1,
  var AstNode _item2,
  var AstNode? _item3,
  super.missingOpeningBracketIds,
) extends ListAstNode {
  this : super._();

  @override
  bool get _immutable => false;

  static Length _sumLengths(AstNode item1, AstNode item2, AstNode? item3) {
    final length = item1.length.add(item2.length);
    return item3 == null ? length : length.add(item3.length);
  }

  static SmallImmutableSet _mergeMissingIds(
    AstNode item1,
    AstNode item2,
    AstNode? item3,
  ) {
    final ids = item1.missingOpeningBracketIds.merge(
      item2.missingOpeningBracketIds,
    );
    return item3 == null ? ids : ids.merge(item3.missingOpeningBracketIds);
  }

  @override
  void _updateSums() {
    _length = _sumLengths(_item1, _item2, _item3);
    _missingOpeningBracketIds = _mergeMissingIds(_item1, _item2, _item3);
  }

  @override
  int get childrenLength => _item3 == null ? 2 : 3;

  @override
  AstNode? getChild(int index) => switch (index) {
    0 => _item1,
    1 => _item2,
    2 => _item3,
    _ => throw RangeError.index(index, this, null, null, childrenLength),
  };

  @override
  void _setChild(int index, AstNode node) {
    switch (index) {
      case 0:
        _item1 = node;
      case 1:
        _item2 = node;
      default:
        _item3 = node;
    }
  }

  @override
  List<AstNode> get children => [_item1, _item2, ?_item3];

  @override
  ListAstNode deepClone() => _TwoThreeListAstNode(
    length,
    listHeight,
    _item1.deepClone(),
    _item2.deepClone(),
    _item3?.deepClone(),
    missingOpeningBracketIds,
  );

  @override
  void appendChildOfSameHeight(AstNode node) {
    _throwIfFull();
    _throwIfImmutable();
    _item3 = node;
    handleChildrenChanged();
  }

  @override
  AstNode unappendChild() {
    final result = _getItem3();
    _throwIfImmutable();
    _item3 = null;
    handleChildrenChanged();
    return result;
  }

  @override
  void prependChildOfSameHeight(AstNode node) {
    _throwIfFull();
    _throwIfImmutable();
    _item3 = _item2;
    _item2 = _item1;
    _item1 = node;
    handleChildrenChanged();
  }

  @override
  AstNode unprependChild() {
    final item3 = _getItem3();
    _throwIfImmutable();
    final result = _item1;
    _item1 = _item2;
    _item2 = item3;
    _item3 = null;
    handleChildrenChanged();
    return result;
  }

  void _throwIfFull() {
    if (_item3 != null) {
      throw StateError('Cannot add to a full (2,3) tree node');
    }
  }

  AstNode _getItem3() =>
      _item3 ??
      (throw StateError('Cannot remove from a non-full (2,3) tree node'));

  @override
  ListAstNode toMutable() => this;
}

/// A list whose children must stay the same.
///
/// It is a class and not a field, because there are so many of these nodes that
/// a field in each would show in the memory.
class _ImmutableTwoThreeListAstNode(
  super.length,
  super.listHeight,
  super._item1,
  super._item2,
  super._item3,
  super.missingOpeningBracketIds,
) extends _TwoThreeListAstNode {
  @override
  bool get _immutable => true;

  @override
  ListAstNode toMutable() => _TwoThreeListAstNode(
    length,
    listHeight,
    _item1,
    _item2,
    _item3,
    missingOpeningBracketIds,
  );
}

/// For debugging, and for the empty list.
class _ArrayListAstNode(
  super.length,
  super.listHeight,
  @override final List<AstNode> children,
  super.missingOpeningBracketIds,
  @override final bool _immutable,
) extends ListAstNode {
  this : super._();

  @override
  void _updateSums() {
    final (length, missingOpeningBracketIds) = ListAstNode._sum(children);
    _length = length;
    _missingOpeningBracketIds = missingOpeningBracketIds;
  }

  @override
  int get childrenLength => children.length;

  @override
  AstNode getChild(int index) => children[index];

  @override
  void _setChild(int index, AstNode node) => children[index] = node;

  @override
  ListAstNode deepClone() => _ArrayListAstNode(
    length,
    listHeight,
    [for (final child in children) child.deepClone()],
    missingOpeningBracketIds,
    false,
  );

  @override
  void appendChildOfSameHeight(AstNode node) {
    _throwIfImmutable();
    children.add(node);
    handleChildrenChanged();
  }

  @override
  AstNode? unappendChild() {
    _throwIfImmutable();
    final item = children.removeLast();
    handleChildrenChanged();
    return item;
  }

  @override
  void prependChildOfSameHeight(AstNode node) {
    _throwIfImmutable();
    children.insert(0, node);
    handleChildrenChanged();
  }

  @override
  AstNode? unprependChild() {
    _throwIfImmutable();
    final item = children.removeAt(0);
    handleChildrenChanged();
    return item;
  }

  @override
  ListAstNode toMutable() => _immutable
      ? _ArrayListAstNode(
          length,
          listHeight,
          [...children],
          missingOpeningBracketIds,
          false,
        )
      : this;
}

/// A node without children, which never changes.
sealed class ImmutableLeafAstNode(super.length) extends AstNode {
  @override
  int get listHeight => 0;

  @override
  int get childrenLength => 0;

  @override
  AstNode? getChild(int index) => null;

  @override
  List<AstNode> get children => const [];

  @override
  ImmutableLeafAstNode flattenLists() => this;

  @override
  ImmutableLeafAstNode deepClone() => this;

  @override
  SmallImmutableSet get missingOpeningBracketIds => .empty;

  @override
  int computeMinIndentation(Length offset, ITextModel textModel) =>
      kMaxSafeInteger;
}

class TextAstNode(super.length) extends ImmutableLeafAstNode {
  @override
  bool canBeReused(SmallImmutableSet openBracketIds) => true;

  @override
  int computeMinIndentation(Length offset, ITextModel textModel) {
    // Text nodes don't have partial indentation (ensured by the tokenizer).
    // Thus, if this text node does not start at column 0, the first line cannot
    // have any indentation at all.
    final startLineNumber =
        offset.lineCount + (offset.columnCount == 0 ? 1 : 2);
    final endLineNumber = offset.add(length).lineCount + 1;

    var result = kMaxSafeInteger;
    for (
      var lineNumber = startLineNumber;
      lineNumber <= endLineNumber;
      lineNumber++
    ) {
      final firstNonWhitespaceColumn = textModel
          .getLineFirstNonWhitespaceColumn(lineNumber);
      if (firstNonWhitespaceColumn == 0) {
        continue;
      }

      result = min(
        result,
        visibleColumnFromColumn(
          textModel.getLineContent(lineNumber),
          firstNonWhitespaceColumn,
          textModel.options.tabSize,
        ),
      );
    }
    return result;
  }
}

class BracketAstNode(
  super.length,
  final BracketKind bracketInfo,

  /// In case of an opening bracket, this is the id of the opening bracket. In
  /// case of a closing bracket, this contains the ids of all opening brackets
  /// it can close.
  final SmallImmutableSet bracketIds,
) extends ImmutableLeafAstNode {
  String get text => bracketInfo.bracketText;

  String get languageId => bracketInfo.languageId;

  @override
  BracketAstNode flattenLists() => this;

  @override
  BracketAstNode deepClone() => this;

  /// These nodes could be reused, but not in a general way. Their parent may be
  /// reused.
  @override
  bool canBeReused(SmallImmutableSet openBracketIds) => false;
}

/// A closing bracket that closes nothing.
class InvalidBracketAstNode(
  @override final SmallImmutableSet missingOpeningBracketIds,
  super.length,
) extends ImmutableLeafAstNode {
  @override
  bool canBeReused(SmallImmutableSet openBracketIds) =>
      !openBracketIds.intersects(missingOpeningBracketIds);
}
