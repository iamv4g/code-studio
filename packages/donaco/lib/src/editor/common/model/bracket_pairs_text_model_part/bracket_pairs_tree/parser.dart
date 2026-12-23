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

  /// [depth] is the number of brackets around the list.
  AstNode? _parseList(SmallImmutableSet openedBracketIds, int depth) {
    final items = <AstNode>[];
    while (true) {
      var child = _tryReadChildFromCache(openedBracketIds);
      if (child == null) {
        final token = _tokenizer.peek();
        if (token == null ||
            (token is ClosingBracketToken &&
                token.bracketIds.intersects(openedBracketIds))) {
          break;
        }
        child = _parseChild(openedBracketIds, depth);
      }

      if (child is ListAstNode && child.childrenLength == 0) {
        continue;
      }
      items.add(child);
    }

    // When there is no oldNodeReader, all items are created from scratch and
    // must have the same height.
    return _oldNodeReader != null
        ? concat23Trees(items)
        : concat23TreesOfSameHeight(
            items,
            createImmutableLists: _createImmutableLists,
          );
  }

  AstNode? _tryReadChildFromCache(SmallImmutableSet openedBracketIds) {
    final oldNodeReader = _oldNodeReader;
    if (oldNodeReader == null) {
      return null;
    }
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
