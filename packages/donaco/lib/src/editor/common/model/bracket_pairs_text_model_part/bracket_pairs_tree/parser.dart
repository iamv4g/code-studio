import 'ast.dart';
import 'before_edit_position_mapper.dart';
import 'concat23_trees.dart';
import 'node_reader.dart';
import 'small_immutable_set.dart';
import 'tokenizer.dart';

/// Reads a tree of brackets.
///
/// With [oldNode], the tree before [edits], it reuses the nodes that they did
/// not touch. A tree without one can be made immutable.
AstNode parseDocument(
  ITokenizer tokenizer,
  List<TextEditInfo> edits, {
  AstNode? oldNode,
  bool createImmutableLists = false,
}) {
  if (oldNode != null && createImmutableLists) {
    throw UnsupportedError('Cannot reuse nodes in an immutable tree');
  }
  return _Parser(
        tokenizer,
        edits,
        oldNode,
        createImmutableLists,
      )._parseList(.empty, 0) ??
      ListAstNode.empty();
}

/// Brackets inside this many others are text, to prevent stack overflows.
///
/// Upstream counts two levels for each and stops after 300.
const _kMaxDepth = 150;

class _Parser(
  final ITokenizer _tokenizer,
  List<TextEditInfo> edits,
  AstNode? oldNode,
  final bool _createImmutableLists,
) {
  final NodeReader? _oldNodeReader = oldNode == null
      ? null
      : NodeReader(oldNode);
  final _positionMapper = BeforeEditPositionMapper(edits);

  /// The nodes of all lists around the current place, if there is no old tree.
  ///
  /// Those from [_itemCount] on are left from lists that have ended.
  final _items = <AstNode>[];
  int _itemCount = 0;

  /// [depth] is the number of brackets around the list.
  AstNode? _parseList(SmallImmutableSet openedBracketIds, int depth) =>
      switch (_oldNodeReader) {
        final reader? => _parseListWithCache(reader, openedBracketIds, depth),
        null => _parseNewList(openedBracketIds, depth),
      };

  /// All items are created from scratch, so that they have the same height.
  AstNode? _parseNewList(SmallImmutableSet openedBracketIds, int depth) {
    final start = _itemCount;
    while (!_isAtEndOfList(openedBracketIds)) {
      final child = _parseChild(openedBracketIds, depth);
      if (_itemCount == _items.length) {
        _items.add(child);
      } else {
        _items[_itemCount] = child;
      }
      _itemCount++;
    }
    final result = concat23TreesOfSameHeight(
      _items,
      start: start,
      end: _itemCount,
      createImmutableLists: _createImmutableLists,
    );
    _itemCount = start;
    return result;
  }

  bool _isAtEndOfList(SmallImmutableSet openedBracketIds) =>
      switch (_tokenizer.peek()) {
        null => true,
        ClosingBracketToken(:final bracketIds) => bracketIds.intersects(
          openedBracketIds,
        ),
        _ => false,
      };

  AstNode? _parseListWithCache(
    NodeReader oldNodeReader,
    SmallImmutableSet openedBracketIds,
    int depth,
  ) {
    final items = <AstNode>[];
    while (true) {
      var child = _tryReadChildFromCache(oldNodeReader, openedBracketIds);
      if (child == null) {
        if (_isAtEndOfList(openedBracketIds)) {
          break;
        }
        child = _parseChild(openedBracketIds, depth);
      }

      if (child is ListAstNode && child.childrenLength == 0) {
        continue;
      }
      items.add(child);
    }
    return concat23Trees(items);
  }

  AstNode? _tryReadChildFromCache(
    NodeReader oldNodeReader,
    SmallImmutableSet openedBracketIds,
  ) {
    final maxCacheableLength = _positionMapper.getDistanceToNextChange(
      _tokenizer.offset,
    );
    if (maxCacheableLength != null && maxCacheableLength.isZero) {
      return null;
    }
    final cachedNode = oldNodeReader.readLongestNodeAt(
      _positionMapper.getOffsetBeforeChange(_tokenizer.offset),
      // The edit could extend the ending token, thus we cannot re-use nodes
      // that touch the edit. If there is no edit anymore, we can re-use the
      // node in any case.
      // In a node that touches the edit, brackets might have been extended
      // (`end` -> `ending`).
      (node) =>
          (maxCacheableLength == null ||
              node.length.isLessThan(maxCacheableLength)) &&
          node.canBeReused(openedBracketIds),
    );
    if (cachedNode != null) {
      _tokenizer.skip(cachedNode.length);
    }
    return cachedNode;
  }

  AstNode _parseChild(SmallImmutableSet openedBracketIds, int depth) {
    final token = _tokenizer.read()!;
    switch (token) {
      case ClosingBracketToken():
        return InvalidBracketAstNode(token.bracketIds, token.length);

      case TextToken():
        return token.astNode;

      case OpeningBracketToken():
        if (depth >= _kMaxDepth) {
          return TextAstNode(token.length);
        }

        final child = _parseList(
          openedBracketIds.merge(token.bracketIds),
          depth + 1,
        );
        final nextToken = _tokenizer.peek();
        if (nextToken is ClosingBracketToken &&
            nextToken.bracketIds.intersects(token.bracketIds)) {
          _tokenizer.read();
          return PairAstNode(token.astNode, child, nextToken.astNode);
        }
        return PairAstNode(token.astNode, child, null);
    }
  }
}
