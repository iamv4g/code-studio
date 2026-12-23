import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/node_reader.dart';
import 'package:test/test.dart';

void main() {
  TextAstNode text(int length) => TextAstNode(Length(0, length));

  final a = text(2);
  final b = text(3);
  final c = text(1);
  final d = text(4);
  final ab = ListAstNode([a, b]);
  final cd = ListAstNode([c, d]);
  final root = ListAstNode([ab, cd]);

  bool any(AstNode node) => true;
  bool leaf(AstNode node) => node is! ListAstNode;

  test('gives the longest node that passes the test', () {
    expect(NodeReader(root).readLongestNodeAt(.zero, any), same(root));
    expect(
      NodeReader(root)
          .readLongestNodeAt(.zero, (node) => !identical(node, root)),
      same(ab),
    );
    expect(NodeReader(root).readLongestNodeAt(.zero, leaf), same(a));
    expect(NodeReader(root).readLongestNodeAt(.zero, (_) => false), isNull);
  });

  test('goes on after the node it gave', () {
    final reader = NodeReader(root);
    expect(reader.readLongestNodeAt(.zero, leaf), same(a));
    expect(reader.readLongestNodeAt(const Length(0, 2), any), same(b));
    expect(reader.readLongestNodeAt(const Length(0, 5), any), same(cd));
    expect(reader.readLongestNodeAt(const Length(0, 10), any), isNull);
  });

  test('finds nothing inside a leaf, and goes on after it', () {
    final reader = NodeReader(root);
    expect(reader.readLongestNodeAt(const Length(0, 1), any), isNull);
    expect(reader.readLongestNodeAt(const Length(0, 2), any), same(b));
    expect(reader.readLongestNodeAt(const Length(0, 3), any), isNull);
    expect(reader.readLongestNodeAt(const Length(0, 6), any), same(d));
  });

  test('gives each place once', () {
    final reader = NodeReader(root);
    expect(reader.readLongestNodeAt(.zero, (_) => false), isNull);
    // The first leaf is used up.
    expect(reader.readLongestNodeAt(.zero, any), isNull);
    expect(reader.readLongestNodeAt(const Length(0, 2), any), same(b));
  });

  test('skips the places without a child', () {
    final bracketless = ListAstNode([ListAstNode.empty(), a]);
    expect(NodeReader(bracketless).readLongestNodeAt(.zero, leaf), isNull);
    final reader = NodeReader(ListAstNode.create23(a, b, null));
    expect(reader.readLongestNodeAt(const Length(0, 2), any), same(b));
    expect(reader.readLongestNodeAt(const Length(0, 5), any), isNull);
  });

  test('the offsets must not go back', () {
    final reader = NodeReader(root)..readLongestNodeAt(const Length(0, 2), any);
    expect(
      () => reader.readLongestNodeAt(const Length(0, 1), any),
      throwsArgumentError,
    );
  });
}
