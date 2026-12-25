// Upstream: src/vs/editor/test/common/model/bracketPairColorizer/concat23Trees.test.ts

import 'package:donaco/src/editor/common/core/misc/text_model_defaults.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/concat23_trees.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../core/random.dart';

void main() {
  group('Bracket Pair Colorizer - mergeItems', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    bool equals(AstNode node1, AstNode node2) {
      if (node1.length != node2.length ||
          node1.children.length != node2.children.length) {
        return false;
      }
      for (var i = 0; i < node1.children.length; i++) {
        if (!equals(node1.children[i], node2.children[i])) {
          return false;
        }
      }
      return node1.missingOpeningBracketIds == node2.missingOpeningBracketIds &&
          node1.runtimeType == node2.runtimeType;
    }

    void testMerge(List<AstNode> lists) {
      final node =
          (concat23Trees([for (final list in lists) list.deepClone()]) ??
                  ListAstNode([]))
              .flattenLists();
      // This trivial merge does not maintain the (2,3) tree invariant.
      final referenceNode = ListAstNode(lists).flattenLists();

      expect(
        equals(node, referenceNode),
        isTrue,
        reason: 'merge23Trees failed',
      );
    }

    test('Clone', () {
      final tree = ListAstNode([
        TextAstNode(const Length(1, 1)),
        TextAstNode(const Length(1, 1)),
      ]);

      expect(equals(tree, tree.deepClone()), isTrue);
    });

    test('Empty List', () {
      testMerge([]);
    });

    test('Same Height Lists', () {
      final textNode = TextAstNode(const Length(1, 1));
      final tree = ListAstNode([textNode.deepClone(), textNode.deepClone()]);
      testMerge([
        tree.deepClone(),
        tree.deepClone(),
        tree.deepClone(),
        tree.deepClone(),
        tree.deepClone(),
      ]);
    });

    test('Different Height Lists 1', () {
      final textNode = TextAstNode(const Length(1, 1));
      final tree1 = ListAstNode([textNode.deepClone(), textNode.deepClone()]);
      final tree2 = ListAstNode([tree1.deepClone(), tree1.deepClone()]);

      testMerge([tree1, tree2]);
    });

    test('Different Height Lists 2', () {
      final textNode = TextAstNode(const Length(1, 1));
      final tree1 = ListAstNode([textNode.deepClone(), textNode.deepClone()]);
      final tree2 = ListAstNode([tree1.deepClone(), tree1.deepClone()]);

      testMerge([tree2, tree1]);
    });

    test('Different Height Lists 3', () {
      final textNode = TextAstNode(const Length(1, 1));
      final tree1 = ListAstNode([textNode.deepClone(), textNode.deepClone()]);
      final tree2 = ListAstNode([tree1.deepClone(), tree1.deepClone()]);

      testMerge([tree2, tree1, tree1, tree2, tree2]);
    });
  });

  group('concat23Trees', () {
    /// Checks the heights, the sums and the missing brackets of all lists, and
    /// returns the lengths of the texts.
    List<Length> check(AstNode node) {
      if (node is! ListAstNode) {
        return [node.length];
      }
      final children = node.children;
      expect(children.length, node.childrenLength);
      expect(children.length, anyOf(2, 3));
      expect(
        children.map((child) => child.listHeight),
        everyElement(node.listHeight - 1),
      );
      final leaves = [for (final child in children) ...check(child)];
      expect(node.length, Length.sum(leaves, (length) => length));
      expect(
        node.missingOpeningBracketIds,
        children
            .map((child) => child.missingOpeningBracketIds)
            .reduce((a, b) => a.merge(b)),
      );
      return leaves;
    }

    test('keeps the order and balances trees of any height', () {
      final random = Random(3);
      var next = 0;
      AstNode leaf() => random.nextIntRange(0, 2) == 0
          ? TextAstNode(Length(0, ++next))
          : InvalidBracketAstNode(
              .empty.add(random.nextIntRange(0, 40)),
              Length(0, ++next),
            );
      AstNode tree(int count, {required bool immutable}) =>
          concat23TreesOfSameHeight([
            for (var i = 0; i < count; i++) leaf(),
          ], createImmutableLists: immutable)!;

      for (var i = 0; i < 300; i++) {
        final trees = [
          for (var j = random.nextIntRange(1, 8); j > 0; j--)
            tree(
              random.nextIntRange(1, 30),
              immutable: random.nextIntRange(0, 2) == 0,
            ),
        ];
        final expected = [for (final tree in trees) ...check(tree)];
        expect(check(concat23Trees(trees)!), expected);
      }
    });

    test('gives a single tree as it is', () {
      final node = TextAstNode(const Length(1, 1));
      expect(concat23Trees([node]), same(node));
      expect(concat23TreesOfSameHeight([node]), same(node));
      expect(concat23TreesOfSameHeight([]), isNull);
    });

    test('takes only the part of a list that it is given', () {
      for (var count = 0; count <= 9; count++) {
        final items = <AstNode>[
          for (var i = 0; i < count + 4; i++) TextAstNode(Length(0, i + 1)),
        ];
        final result = concat23TreesOfSameHeight(
          [...items],
          start: 3,
          end: 3 + count,
        );
        expect(result == null ? <int>[] : check(result), [
          for (var i = 0; i < count; i++) i + 4,
        ]);

        final changed = [...items];
        concat23TreesOfSameHeight(changed, start: 3, end: 3 + count);
        expect(changed.take(3), items.take(3));
        expect(changed.last, same(items.last));
      }
    });

    test('does not change immutable lists', () {
      TextAstNode text() => TextAstNode(const Length(0, 1));
      final tree =
          concat23TreesOfSameHeight([
                for (var i = 0; i < 4; i++) text(),
              ], createImmutableLists: true)!
              as ListAstNode;
      final lists = tree.children;

      for (final result in [
        concat23Trees([tree, text()])!,
        concat23Trees([text(), tree])!,
      ]) {
        expect(check(result), hasLength(5));
        expect(result, isNot(same(tree)));
      }
      expect(tree.children, lists);
      expect(check(tree), hasLength(4));
      expect(() => tree.handleChildrenChanged(), throwsUnsupportedError);
    });

    test('forgets the indentation of a list beside the new node', () {
      ListAstNode create(int count, {required bool immutable}) =>
          concat23TreesOfSameHeight([
                for (var i = 0; i < count; i++) TextAstNode(const Length(1, 0)),
              ], createImmutableLists: immutable)!
              as ListAstNode;

      for (final prepend in [true, false]) {
        final tree = create(4, immutable: true);
        final other = create(2, immutable: false);
        // The line is only in the list of the tree beside the new node. As
        // upstream, the other one keeps its indentation.
        final model = _TextModel(lessIndentedLine: prepend ? 1 : 5);
        expect(tree.computeMinIndentation(.zero, model), 1);

        final result = concat23Trees(prepend ? [other, tree] : [tree, other])!;
        expect(result.computeMinIndentation(const Length(5, 0), model), 3);
      }
    });
  });
}

/// A text in which all lines but one are indented by 3 columns.
class _TextModel({required final int lessIndentedLine}) implements ITextModel {
  @override
  TextModelResolvedOptions get options => TextModelResolvedOptions(
    tabSize: 4,
    indentSize: .tabSize,
    insertSpaces: true,
    defaultEol: .lf,
    trimAutoWhitespace: true,
    bracketPairColorizationOptions:
        kEditorModelDefaults.bracketPairColorizationOptions,
  );

  @override
  String getLineContent(int lineNumber) =>
      lineNumber == lessIndentedLine ? ' a' : '   b';

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      lineNumber == lessIndentedLine ? 2 : 4;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
