// Upstream: src/vs/editor/test/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.test.ts

import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_base.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/rb_tree_base.dart';
import 'package:test/test.dart';

const _kAlphabet = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\r\n';

final RegExp _lineEnding = RegExp(r'\r\n|\r|\n');

String _trimLineEnding(String text) =>
    text.replaceFirst(RegExp(r'(\r\n|\r|\n)$'), '');

PieceTreeBase _createPieceTree(
  List<String> chunks, {
  bool normalizeEol = true,
}) {
  final builder = PieceTreeTextBufferBuilder();
  chunks.forEach(builder.acceptChunk);
  return builder.finish(normalizeEol: normalizeEol).create(.lf).pieceTree;
}

/// A piece tree next to the text it should have.
class _Document(List<String> chunks, {bool normalizeEol = true}) {
  final PieceTreeBase tree = _createPieceTree(
    chunks,
    normalizeEol: normalizeEol,
  );

  String text = chunks.join();

  void insert(int offset, String value) {
    tree.insert(offset, value);
    text = text.replaceRange(offset, offset, value);
  }

  void delete(int offset, int count) {
    tree.delete(offset, count);
    text = text.replaceRange(offset, offset + count, '');
  }

  /// Inserts texts with [length] characters and deletes a few in between.
  void change(Random random, {required int length}) {
    if (random.nextDouble() < 0.6) {
      insert(random.nextInt(text.length + 1), _randomText(random, length));
    } else {
      final offset = random.nextInt(text.length);
      delete(offset, min(text.length - offset, random.nextInt(10)));
    }
  }

  void expectContent() => expect(tree.getLinesRawContent(), text);

  void expectLines() {
    final lines = text.split(_lineEnding);
    expect(tree.lineCount, lines.length);
    expectContent();
    for (final (i, line) in lines.indexed) {
      expect(tree.getLineContent(i + 1), line);
      expect(
        _trimLineEnding(
          tree.getValueInRange(
            Range(
              i + 1,
              1,
              i + 1,
              line.length + (i == lines.length - 1 ? 1 : 2),
            ),
          ),
        ),
        line,
      );
    }
  }

  void expectLineStarts() {
    final lineStarts = [
      0,
      for (final match in _lineEnding.allMatches(text)) match.end,
    ];
    for (final (i, start) in lineStarts.indexed) {
      expect(tree.getPositionAt(start), Position(i + 1, 1));
      expect(tree.getOffsetAt(i + 1, 1), start);
    }
    for (final start in lineStarts.skip(1)) {
      final position = tree.getPositionAt(start - 1);
      expect(tree.getOffsetAt(position.lineNumber, position.column), start - 1);
    }
  }

  void expectValidTree() => _expectValidTree(tree.tree);
}

String _randomText(Random random, int length) => [
  // Upstream makes one less than it says.
  for (var i = 1; i < length; i++)
    _kAlphabet[random.nextInt(_kAlphabet.length)],
].join();

void _expectValidTree(RedBlackTree tree) {
  expect(kSentinel.color, NodeColor.black);
  expect(kSentinel.parent, same(kSentinel));
  expect(kSentinel.left, same(kSentinel));
  expect(kSentinel.right, same(kSentinel));
  expect(kSentinel.sizeLeft, 0);
  expect(kSentinel.lineFeedsLeft, 0);
  if (tree.isEmpty) {
    return;
  }
  expect(tree.root.color, NodeColor.black);
  expect(_depth(tree.root.left), _depth(tree.root.right));
  _expectValidNode(tree.root);
}

/// The number of black nodes on each way down from [node].
int _depth(TreeNode node) {
  if (node == kSentinel) {
    // The leafs are black
    return 1;
  }
  expect(_depth(node.left), _depth(node.right));
  return (node.color == .black ? 1 : 0) + _depth(node.left);
}

/// Returns the length and the number of line feeds of the subtree.
(int, int) _expectValidNode(TreeNode node) {
  if (node == kSentinel) {
    return (0, 0);
  }

  if (node.color == .red) {
    expect(node.left.color, NodeColor.black);
    expect(node.right.color, NodeColor.black);
  }

  expect(_expectValidNode(node.left), (node.sizeLeft, node.lineFeedsLeft));
  final (rightSize, rightLineFeeds) = _expectValidNode(node.right);
  return (
    node.sizeLeft + node.piece.length + rightSize,
    node.lineFeedsLeft + node.piece.lineFeedCount + rightLineFeeds,
  );
}

void main() {
  group('inserts and deletes', () {
    test('basic insert/delete', () {
      final doc = _Document(['This is a document with some text.']);

      doc.insert(34, 'This is some more text to insert at offset 34.');
      expect(
        doc.tree.getLinesRawContent(),
        'This is a document with some text.This is some more text to insert at offset 34.',
      );
      doc.delete(42, 5);
      expect(
        doc.tree.getLinesRawContent(),
        'This is a document with some text.This is more text to insert at offset 34.',
      );
      doc.expectValidTree();
    });

    test('more inserts', () {
      final doc = _Document(['']);
      doc.insert(0, 'AAA');
      expect(doc.tree.getLinesRawContent(), 'AAA');
      doc.insert(0, 'BBB');
      expect(doc.tree.getLinesRawContent(), 'BBBAAA');
      doc.insert(6, 'CCC');
      expect(doc.tree.getLinesRawContent(), 'BBBAAACCC');
      doc.insert(5, 'DDD');
      expect(doc.tree.getLinesRawContent(), 'BBBAADDDACCC');
      doc.expectValidTree();
    });

    test('more deletes', () {
      final doc = _Document(['012345678']);

      doc.delete(8, 1);
      expect(doc.tree.getLinesRawContent(), '01234567');
      doc.delete(0, 1);
      expect(doc.tree.getLinesRawContent(), '1234567');
      doc.delete(5, 1);
      expect(doc.tree.getLinesRawContent(), '123457');
      doc.delete(5, 1);
      expect(doc.tree.getLinesRawContent(), '12345');
      doc.delete(0, 5);
      expect(doc.tree.getLinesRawContent(), '');
      doc.expectValidTree();
    });

    test('random test 1', () {
      final doc = _Document(['']);

      doc.insert(0, 'ceLPHmFzvCtFeHkCBej ');
      doc.expectContent();
      doc.insert(8, 'gDCEfNYiBUNkSwtvB K ');
      doc.expectContent();
      doc.insert(38, 'cyNcHxjNPPoehBJldLS ');
      doc.expectContent();
      doc.insert(59, 'ejMx\nOTgWlbpeDExjOk ');

      doc.expectContent();
      doc.expectValidTree();
    });

    test('random test 2', () {
      final doc = _Document(['']);
      doc.insert(0, 'VgPG ');
      doc.insert(2, 'DdWF ');
      doc.insert(0, 'hUJc ');
      doc.insert(8, 'lQEq ');
      doc.insert(10, 'Gbtp ');

      doc.expectContent();
      doc.expectValidTree();
    });

    test('random test 3', () {
      final doc = _Document(['']);
      doc.insert(0, 'gYSz');
      doc.insert(1, 'mDQe');
      doc.insert(1, 'DTMQ');
      doc.insert(2, 'GGZB');
      doc.insert(12, 'wXpq');
      doc.expectContent();
    });

    test('random delete 1', () {
      final doc = _Document(['']);

      doc.insert(0, 'vfb');
      doc.expectContent();
      doc.insert(0, 'zRq');
      doc.expectContent();

      doc.delete(5, 1);
      doc.expectContent();

      doc.insert(1, 'UNw');
      doc.expectContent();

      doc.delete(4, 3);
      doc.expectContent();

      doc.delete(1, 4);
      doc.expectContent();

      doc.delete(0, 1);
      doc.expectContent();
      doc.expectValidTree();
    });

    test('random delete 2', () {
      final doc = _Document(['']);

      doc.insert(0, 'IDT');
      doc.insert(3, 'wwA');
      doc.insert(3, 'Gnr');
      doc.delete(6, 3);
      doc.insert(4, 'eHp');
      doc.insert(1, 'UAi');
      doc.insert(2, 'FrR');
      doc.delete(6, 7);
      doc.delete(3, 5);
      doc.expectContent();
      doc.expectValidTree();
    });

    test('random delete 3', () {
      final doc = _Document(['']);
      doc.insert(0, 'PqM');
      doc.delete(1, 2);
      doc.insert(1, 'zLc');
      doc.insert(0, 'MEX');
      doc.insert(0, 'jZh');
      doc.insert(8, 'GwQ');
      doc.delete(5, 6);
      doc.insert(4, 'ktw');
      doc.insert(5, 'GVu');
      doc.insert(9, 'jdm');
      doc.insert(15, 'na\n');
      doc.delete(5, 8);
      doc.delete(3, 4);
      doc.expectContent();
      doc.expectValidTree();
    });

    test('random insert/delete \\r bug 1', () {
      final doc = _Document(['a']);
      doc.delete(0, 1);
      doc.insert(0, '\r\r\n\n');
      doc.delete(3, 1);
      doc.insert(2, '\n\n\ra');
      doc.delete(4, 3);
      doc.insert(2, '\na\r\r');
      doc.insert(6, '\ra\n\n');
      doc.insert(0, 'aa\n\n');
      doc.insert(5, '\n\na\r');

      doc.expectContent();
      doc.expectValidTree();
    });

    test('random insert/delete \\r bug 2', () {
      final doc = _Document(['a']);
      doc.insert(1, '\naa\r');
      doc.delete(0, 4);
      doc.insert(1, '\r\r\na');
      doc.insert(2, '\n\r\ra');
      doc.delete(4, 1);
      doc.insert(8, '\r\n\r\r');
      doc.insert(7, '\n\n\na');
      doc.insert(13, 'a\n\na');
      doc.delete(17, 3);
      doc.insert(2, 'a\ra\n');

      doc.expectContent();
      doc.expectValidTree();
    });

    test('random insert/delete \\r bug 3', () {
      final doc = _Document(['a']);
      doc.insert(0, '\r\na\r');
      doc.delete(2, 3);
      doc.insert(2, 'a\r\n\r');
      doc.delete(4, 2);
      doc.insert(4, 'a\n\r\n');
      doc.insert(1, 'aa\n\r');
      doc.insert(7, '\na\r\n');
      doc.insert(5, '\n\na\r');
      doc.insert(10, '\r\r\n\r');
      doc.expectContent();
      doc.delete(21, 3);

      doc.expectContent();
      doc.expectValidTree();
    });

    test('random insert/delete \\r bug 4s', () {
      final doc = _Document(['a']);
      doc.delete(0, 1);
      doc.insert(0, '\naaa');
      doc.insert(2, '\n\naa');
      doc.delete(1, 4);
      doc.delete(3, 1);
      doc.delete(1, 2);
      doc.delete(0, 1);
      doc.insert(0, 'a\n\n\r');
      doc.insert(2, 'aa\r\n');
      doc.insert(3, 'a\naa');

      doc.expectContent();
      doc.expectValidTree();
    });
    test('random insert/delete \\r bug 5', () {
      final doc = _Document(['']);
      doc.insert(0, '\n\n\n\r');
      doc.insert(1, '\n\n\n\r');
      doc.insert(2, '\n\r\r\r');
      doc.insert(8, '\n\r\n\r');
      doc.delete(5, 2);
      doc.insert(4, '\n\r\r\r');
      doc.insert(8, '\n\n\n\r');
      doc.delete(0, 7);
      doc.insert(1, '\r\n\r\r');
      doc.insert(15, '\n\r\r\r');

      doc.expectContent();
      doc.expectValidTree();
    });
  });

  group('prefix sum for line feed', () {
    test('basic', () {
      final doc = _Document(['1\n2\n3\n4']);

      expect(doc.tree.lineCount, 4);
      expect(doc.tree.getPositionAt(0), const Position(1, 1));
      expect(doc.tree.getPositionAt(1), const Position(1, 2));
      expect(doc.tree.getPositionAt(2), const Position(2, 1));
      expect(doc.tree.getPositionAt(3), const Position(2, 2));
      expect(doc.tree.getPositionAt(4), const Position(3, 1));
      expect(doc.tree.getPositionAt(5), const Position(3, 2));
      expect(doc.tree.getPositionAt(6), const Position(4, 1));

      expect(doc.tree.getOffsetAt(1, 1), 0);
      expect(doc.tree.getOffsetAt(1, 2), 1);
      expect(doc.tree.getOffsetAt(2, 1), 2);
      expect(doc.tree.getOffsetAt(2, 2), 3);
      expect(doc.tree.getOffsetAt(3, 1), 4);
      expect(doc.tree.getOffsetAt(3, 2), 5);
      expect(doc.tree.getOffsetAt(4, 1), 6);
      doc.expectValidTree();
    });

    test('append', () {
      final doc = _Document(['a\nb\nc\nde']);
      doc.insert(8, 'fh\ni\njk');

      expect(doc.tree.lineCount, 6);
      expect(doc.tree.getPositionAt(9), const Position(4, 4));
      expect(doc.tree.getOffsetAt(1, 1), 0);
      doc.expectValidTree();
    });

    test('insert', () {
      final doc = _Document(['a\nb\nc\nde']);
      doc.insert(7, 'fh\ni\njk');

      expect(doc.tree.lineCount, 6);
      expect(doc.tree.getPositionAt(6), const Position(4, 1));
      expect(doc.tree.getPositionAt(7), const Position(4, 2));
      expect(doc.tree.getPositionAt(8), const Position(4, 3));
      expect(doc.tree.getPositionAt(9), const Position(4, 4));
      expect(doc.tree.getPositionAt(12), const Position(6, 1));
      expect(doc.tree.getPositionAt(13), const Position(6, 2));
      expect(doc.tree.getPositionAt(14), const Position(6, 3));

      expect(doc.tree.getOffsetAt(4, 1), 6);
      expect(doc.tree.getOffsetAt(4, 2), 7);
      expect(doc.tree.getOffsetAt(4, 3), 8);
      expect(doc.tree.getOffsetAt(4, 4), 9);
      expect(doc.tree.getOffsetAt(6, 1), 12);
      expect(doc.tree.getOffsetAt(6, 2), 13);
      expect(doc.tree.getOffsetAt(6, 3), 14);
      doc.expectValidTree();
    });

    test('delete', () {
      final doc = _Document(['a\nb\nc\ndefh\ni\njk']);

      doc.delete(7, 2);

      expect(doc.tree.getLinesRawContent(), 'a\nb\nc\ndh\ni\njk');
      expect(doc.tree.lineCount, 6);
      expect(doc.tree.getPositionAt(6), const Position(4, 1));
      expect(doc.tree.getPositionAt(7), const Position(4, 2));
      expect(doc.tree.getPositionAt(8), const Position(4, 3));
      expect(doc.tree.getPositionAt(9), const Position(5, 1));
      expect(doc.tree.getPositionAt(11), const Position(6, 1));
      expect(doc.tree.getPositionAt(12), const Position(6, 2));
      expect(doc.tree.getPositionAt(13), const Position(6, 3));

      expect(doc.tree.getOffsetAt(4, 1), 6);
      expect(doc.tree.getOffsetAt(4, 2), 7);
      expect(doc.tree.getOffsetAt(4, 3), 8);
      expect(doc.tree.getOffsetAt(5, 1), 9);
      expect(doc.tree.getOffsetAt(6, 1), 11);
      expect(doc.tree.getOffsetAt(6, 2), 12);
      expect(doc.tree.getOffsetAt(6, 3), 13);
      doc.expectValidTree();
    });

    test('add+delete 1', () {
      final doc = _Document(['a\nb\nc\nde']);
      doc.insert(8, 'fh\ni\njk');
      doc.delete(7, 2);

      expect(doc.tree.getLinesRawContent(), 'a\nb\nc\ndh\ni\njk');
      expect(doc.tree.lineCount, 6);
      expect(doc.tree.getPositionAt(6), const Position(4, 1));
      expect(doc.tree.getPositionAt(7), const Position(4, 2));
      expect(doc.tree.getPositionAt(8), const Position(4, 3));
      expect(doc.tree.getPositionAt(9), const Position(5, 1));
      expect(doc.tree.getPositionAt(11), const Position(6, 1));
      expect(doc.tree.getPositionAt(12), const Position(6, 2));
      expect(doc.tree.getPositionAt(13), const Position(6, 3));

      expect(doc.tree.getOffsetAt(4, 1), 6);
      expect(doc.tree.getOffsetAt(4, 2), 7);
      expect(doc.tree.getOffsetAt(4, 3), 8);
      expect(doc.tree.getOffsetAt(5, 1), 9);
      expect(doc.tree.getOffsetAt(6, 1), 11);
      expect(doc.tree.getOffsetAt(6, 2), 12);
      expect(doc.tree.getOffsetAt(6, 3), 13);
      doc.expectValidTree();
    });

    test('insert random bug 1: prefixSumComputer.removeValues(start, cnt) cnt is 1 based.', () {
      final doc = _Document(['']);
      doc.insert(0, ' ZX \n Z\nZ\n YZ\nY\nZXX ');
      doc.insert(14, 'X ZZ\nYZZYZXXY Y XY\n ');

      doc.expectContent();
      doc.expectLineStarts();
      doc.expectValidTree();
    });

    test('insert random bug 2: prefixSumComputer initialize does not do deep copy of UInt32Array.', () {
      final doc = _Document(['']);
      doc.insert(0, 'ZYZ\nYY XY\nX \nZ Y \nZ ');
      doc.insert(3, 'XXY \n\nY Y YYY  ZYXY ');

      doc.expectContent();
      doc.expectLineStarts();
      doc.expectValidTree();
    });

    test('delete random bug 1: I forgot to update the lineFeedCnt when deletion is on one single piece.', () {
      final doc = _Document(['']);
      doc.insert(0, 'ba\na\nca\nba\ncbab\ncaa ');
      doc.insert(13, 'cca\naabb\ncac\nccc\nab ');
      doc.delete(5, 8);
      doc.delete(30, 2);
      doc.insert(24, 'cbbacccbac\nbaaab\n\nc ');
      doc.delete(29, 3);
      doc.delete(23, 9);
      doc.delete(21, 5);
      doc.delete(30, 3);
      doc.insert(3, 'cb\nac\nc\n\nacc\nbb\nb\nc ');
      doc.delete(19, 5);
      doc.insert(18, '\nbb\n\nacbc\ncbb\nc\nbb\n ');
      doc.insert(65, 'cbccbac\nbc\n\nccabba\n ');
      doc.insert(77, 'a\ncacb\n\nac\n\n\n\n\nabab ');
      doc.delete(30, 9);
      doc.insert(45, 'b\n\nc\nba\n\nbbbba\n\naa\n ');
      doc.insert(82, 'ab\nbb\ncabacab\ncbc\na ');
      doc.delete(123, 9);
      doc.delete(71, 2);
      doc.insert(33, 'acaa\nacb\n\naa\n\nc\n\n\n\n ');

      doc.expectContent();
      doc.expectLineStarts();
      doc.expectValidTree();
    });

    test('delete random bug rb tree 1', () {
      final doc = _Document(['']);
      doc.insert(0, 'YXXZ\n\nYY\n');
      doc.delete(0, 5);
      doc.insert(0, 'ZXYY\nX\nZ\n');
      doc.insert(10, '\nXY\nYXYXY');
      doc.expectLineStarts();
      doc.expectValidTree();
    });

    test('delete random bug rb tree 2', () {
      final doc = _Document(['']);
      doc.insert(0, 'YXXZ\n\nYY\n');
      doc.insert(0, 'ZXYY\nX\nZ\n');
      doc.insert(10, '\nXY\nYXYXY');
      doc.insert(8, 'YZXY\nZ\nYX');
      doc.insert(12, 'XX\nXXYXYZ');
      doc.delete(0, 4);

      doc.expectLineStarts();
      doc.expectValidTree();
    });

    test('delete random bug rb tree 3', () {
      final doc = _Document(['']);
      doc.insert(0, 'YXXZ\n\nYY\n');
      doc.delete(7, 2);
      doc.delete(6, 1);
      doc.delete(0, 5);
      doc.insert(0, 'ZXYY\nX\nZ\n');
      doc.insert(10, '\nXY\nYXYXY');
      doc.insert(8, 'YZXY\nZ\nYX');
      doc.insert(12, 'XX\nXXYXYZ');
      doc.delete(0, 4);
      doc.delete(30, 3);

      doc.expectLineStarts();
      doc.expectValidTree();
    });
  });

  group('offset 2 position', () {
    test('random tests bug 1', () {
      final doc = _Document(['']);
      doc.insert(0, 'huuyYzUfKOENwGgZLqn ');
      doc.delete(18, 2);
      doc.delete(3, 1);
      doc.delete(12, 4);
      doc.insert(3, 'hMbnVEdTSdhLlPevXKF ');
      doc.delete(22, 8);
      doc.insert(4, 'S umSnYrqOmOAV\nEbZJ ');

      doc.expectLineStarts();
      doc.expectValidTree();
    });
  });

  group('get text in range', () {
    test('getContentInRange', () {
      final doc = _Document(['a\nb\nc\nde']);
      doc.insert(8, 'fh\ni\njk');
      doc.delete(7, 2);

      expect(doc.tree.getValueInRange(const Range(1, 1, 1, 3)), 'a\n');
      expect(doc.tree.getValueInRange(const Range(2, 1, 2, 3)), 'b\n');
      expect(doc.tree.getValueInRange(const Range(3, 1, 3, 3)), 'c\n');
      expect(doc.tree.getValueInRange(const Range(4, 1, 4, 4)), 'dh\n');
      expect(doc.tree.getValueInRange(const Range(5, 1, 5, 3)), 'i\n');
      expect(doc.tree.getValueInRange(const Range(6, 1, 6, 3)), 'jk');
      doc.expectValidTree();
    });

    test('random test value in range', () {
      final doc = _Document(['']);

      doc.insert(0, 'ZXXY');
      doc.insert(1, 'XZZY');
      doc.insert(5, '\nX\n\n');
      doc.insert(3, '\nXX\n');
      doc.insert(12, 'YYYX');

      doc.expectLines();
      doc.expectValidTree();
    });
    test('random test value in range exception', () {
      final doc = _Document(['']);

      doc.insert(0, 'XZ\nZ');
      doc.delete(0, 3);
      doc.delete(0, 1);
      doc.insert(0, 'ZYX\n');
      doc.delete(0, 4);

      doc.tree.getValueInRange(const Range(1, 1, 1, 1));
      doc.expectValidTree();
    });

    test('random tests bug 1', () {
      final doc = _Document(['']);
      doc.insert(0, 'huuyYzUfKOENwGgZLqn ');
      doc.delete(18, 2);
      doc.delete(3, 1);
      doc.delete(12, 4);
      doc.insert(3, 'hMbnVEdTSdhLlPevXKF ');
      doc.delete(22, 8);
      doc.insert(4, 'S umSnYrqOmOAV\nEbZJ ');
      doc.expectLines();
      doc.expectValidTree();
    });

    test('random tests bug 2', () {
      final doc = _Document(['']);
      doc.insert(0, 'xfouRDZwdAHjVXJAMV\n ');
      doc.insert(16, 'dBGndxpFZBEAIKykYYx ');
      doc.delete(7, 6);
      doc.delete(9, 7);
      doc.delete(17, 6);
      doc.delete(0, 4);
      doc.insert(9, 'qvEFXCNvVkWgvykahYt ');
      doc.delete(4, 6);
      doc.insert(11, 'OcSChUYT\nzPEBOpsGmR ');
      doc.insert(15, 'KJCozaXTvkE\nxnqAeTz ');

      doc.expectLines();
      doc.expectValidTree();
    });

    test('get line content', () {
      final doc = _Document(['1']);

      expect(doc.tree.getLineRawContent(1), '1');
      doc.insert(1, '2');
      expect(doc.tree.getLineRawContent(1), '12');
      doc.expectValidTree();
    });

    test('get line content basic', () {
      final doc = _Document(['1\n2\n3\n4']);

      expect(doc.tree.getLineRawContent(1), '1\n');
      expect(doc.tree.getLineRawContent(2), '2\n');
      expect(doc.tree.getLineRawContent(3), '3\n');
      expect(doc.tree.getLineRawContent(4), '4');
      doc.expectValidTree();
    });

    test('get line content after inserts/deletes', () {
      final doc = _Document(['a\nb\nc\nde']);
      doc.insert(8, 'fh\ni\njk');
      doc.delete(7, 2);

      expect(doc.tree.getLineRawContent(1), 'a\n');
      expect(doc.tree.getLineRawContent(2), 'b\n');
      expect(doc.tree.getLineRawContent(3), 'c\n');
      expect(doc.tree.getLineRawContent(4), 'dh\n');
      expect(doc.tree.getLineRawContent(5), 'i\n');
      expect(doc.tree.getLineRawContent(6), 'jk');
      doc.expectValidTree();
    });

    test('random 1', () {
      final doc = _Document(['']);

      doc.insert(0, 'J eNnDzQpnlWyjmUu\ny ');
      doc.insert(0, 'QPEeRAQmRwlJqtZSWhQ ');
      doc.delete(5, 1);

      doc.expectLines();
      doc.expectValidTree();
    });

    test('random 2', () {
      final doc = _Document(['']);
      doc.insert(0, 'DZoQ tglPCRHMltejRI ');
      doc.insert(10, 'JRXiyYqJ qqdcmbfkKX ');
      doc.delete(16, 3);
      doc.delete(25, 1);
      doc.insert(18, 'vH\nNlvfqQJPm\nSFkhMc ');

      doc.expectLines();
      doc.expectValidTree();
    });
  });

  group('CRLF', () {
    test('delete CR in CRLF 1', () {
      final doc = _Document([''], normalizeEol: false);
      doc.insert(0, 'a\r\nb');
      doc.delete(0, 2);

      expect(doc.tree.lineCount, 2);
      doc.expectValidTree();
    });

    test('delete CR in CRLF 2', () {
      final doc = _Document([''], normalizeEol: false);
      doc.insert(0, 'a\r\nb');
      doc.delete(2, 2);

      expect(doc.tree.lineCount, 2);
      doc.expectValidTree();
    });

    test('random bug 1', () {
      final doc = _Document([''], normalizeEol: false);
      doc.insert(0, '\n\n\r\r');
      doc.insert(1, '\r\n\r\n');
      doc.delete(5, 3);
      doc.delete(2, 3);

      final lines = doc.text.split(_lineEnding);
      expect(doc.tree.lineCount, lines.length);
      doc.expectValidTree();
    });
    test('random bug 2', () {
      final doc = _Document([''], normalizeEol: false);

      doc.insert(0, '\n\r\n\r');
      doc.insert(2, '\n\r\r\r');
      doc.delete(4, 1);

      final lines = doc.text.split(_lineEnding);
      expect(doc.tree.lineCount, lines.length);
      doc.expectValidTree();
    });
    test('random bug 3', () {
      final doc = _Document([''], normalizeEol: false);

      doc.insert(0, '\n\n\n\r');
      doc.delete(2, 2);
      doc.delete(0, 2);
      doc.insert(0, '\r\r\r\r');
      doc.insert(2, '\r\n\r\r');
      doc.insert(3, '\r\r\r\n');

      final lines = doc.text.split(_lineEnding);
      expect(doc.tree.lineCount, lines.length);
      doc.expectValidTree();
    });
    test('random bug 4', () {
      final doc = _Document([''], normalizeEol: false);

      doc.insert(0, '\n\n\n\n');
      doc.delete(3, 1);
      doc.insert(1, '\r\r\r\r');
      doc.insert(6, '\r\n\n\r');
      doc.delete(5, 3);

      doc.expectLines();
      doc.expectValidTree();
    });
    test('random bug 5', () {
      final doc = _Document([''], normalizeEol: false);

      doc.insert(0, '\n\n\n\n');
      doc.delete(3, 1);
      doc.insert(0, '\n\r\r\n');
      doc.insert(4, '\n\r\r\n');
      doc.delete(4, 3);
      doc.insert(5, '\r\r\n\r');
      doc.insert(12, '\n\n\n\r');
      doc.insert(5, '\r\r\r\n');
      doc.insert(20, '\n\n\r\n');

      doc.expectLines();
      doc.expectValidTree();
    });
    test('random bug 6', () {
      final doc = _Document([''], normalizeEol: false);

      doc.insert(0, '\n\r\r\n');
      doc.insert(4, '\r\n\n\r');
      doc.insert(3, '\r\n\n\n');
      doc.delete(4, 8);
      doc.insert(4, '\r\n\n\r');
      doc.insert(0, '\r\n\n\r');
      doc.delete(4, 0);
      doc.delete(8, 4);

      doc.expectLines();
      doc.expectValidTree();
    });
    test('random bug 8', () {
      final doc = _Document([''], normalizeEol: false);

      doc.insert(0, '\r\n\n\r');
      doc.delete(1, 0);
      doc.insert(3, '\n\n\n\r');
      doc.insert(7, '\n\n\r\n');

      doc.expectLines();
      doc.expectValidTree();
    });
    test('random bug 7', () {
      final doc = _Document([''], normalizeEol: false);

      doc.insert(0, '\r\r\n\n');
      doc.insert(4, '\r\n\n\r');
      doc.insert(7, '\n\r\r\r');
      doc.insert(11, '\n\n\r\n');
      doc.expectLines();
      doc.expectValidTree();
    });

    test('random bug 10', () {
      final doc = _Document([''], normalizeEol: false);

      doc.insert(0, 'qneW');
      doc.insert(0, 'YhIl');
      doc.insert(0, 'qdsm');
      doc.delete(7, 0);
      doc.insert(12, 'iiPv');
      doc.insert(9, 'V\rSA');

      doc.expectLines();
      doc.expectValidTree();
    });

    test('random bug 9', () {
      final doc = _Document([''], normalizeEol: false);

      doc.insert(0, '\n\n\n\n');
      doc.insert(3, '\n\r\n\r');
      doc.insert(2, '\n\r\n\n');
      doc.insert(0, '\n\n\r\r');
      doc.insert(3, '\r\r\r\r');
      doc.insert(3, '\n\n\r\r');

      doc.expectLines();
      doc.expectValidTree();
    });
  });

  group('centralized lineStarts with CRLF', () {
    test('delete CR in CRLF 1', () {
      final doc = _Document(['a\r\nb'], normalizeEol: false);
      doc.delete(2, 2);
      expect(doc.tree.lineCount, 2);
      doc.expectValidTree();
    });
    test('delete CR in CRLF 2', () {
      final doc = _Document(['a\r\nb']);
      doc.delete(0, 2);

      expect(doc.tree.lineCount, 2);
      doc.expectValidTree();
    });

    test('random bug 1', () {
      final doc = _Document(['\n\n\r\r'], normalizeEol: false);

      doc.insert(1, '\r\n\r\n');
      doc.delete(5, 3);
      doc.delete(2, 3);

      final lines = doc.text.split(_lineEnding);
      expect(doc.tree.lineCount, lines.length);
      doc.expectValidTree();
    });
    test('random bug 2', () {
      final doc = _Document(['\n\r\n\r'], normalizeEol: false);

      doc.insert(2, '\n\r\r\r');
      doc.delete(4, 1);

      final lines = doc.text.split(_lineEnding);
      expect(doc.tree.lineCount, lines.length);
      doc.expectValidTree();
    });

    test('random bug 3', () {
      final doc = _Document(['\n\n\n\r'], normalizeEol: false);

      doc.delete(2, 2);
      doc.delete(0, 2);
      doc.insert(0, '\r\r\r\r');
      doc.insert(2, '\r\n\r\r');
      doc.insert(3, '\r\r\r\n');

      final lines = doc.text.split(_lineEnding);
      expect(doc.tree.lineCount, lines.length);
      doc.expectValidTree();
    });

    test('random bug 4', () {
      final doc = _Document(['\n\n\n\n'], normalizeEol: false);

      doc.delete(3, 1);
      doc.insert(1, '\r\r\r\r');
      doc.insert(6, '\r\n\n\r');
      doc.delete(5, 3);

      doc.expectLines();
      doc.expectValidTree();
    });

    test('random bug 5', () {
      final doc = _Document(['\n\n\n\n'], normalizeEol: false);

      doc.delete(3, 1);
      doc.insert(0, '\n\r\r\n');
      doc.insert(4, '\n\r\r\n');
      doc.delete(4, 3);
      doc.insert(5, '\r\r\n\r');
      doc.insert(12, '\n\n\n\r');
      doc.insert(5, '\r\r\r\n');
      doc.insert(20, '\n\n\r\n');

      doc.expectLines();
      doc.expectValidTree();
    });

    test('random bug 6', () {
      final doc = _Document(['\n\r\r\n'], normalizeEol: false);

      doc.insert(4, '\r\n\n\r');
      doc.insert(3, '\r\n\n\n');
      doc.delete(4, 8);
      doc.insert(4, '\r\n\n\r');
      doc.insert(0, '\r\n\n\r');
      doc.delete(4, 0);
      doc.delete(8, 4);

      doc.expectLines();
      doc.expectValidTree();
    });

    test('random bug 7', () {
      final doc = _Document(['\r\n\n\r'], normalizeEol: false);

      doc.delete(1, 0);
      doc.insert(3, '\n\n\n\r');
      doc.insert(7, '\n\n\r\n');

      doc.expectLines();
      doc.expectValidTree();
    });

    test('random bug 8', () {
      final doc = _Document(['\r\r\n\n'], normalizeEol: false);

      doc.insert(4, '\r\n\n\r');
      doc.insert(7, '\n\r\r\r');
      doc.insert(11, '\n\n\r\n');
      doc.expectLines();
      doc.expectValidTree();
    });

    test('random bug 9', () {
      final doc = _Document(['qneW'], normalizeEol: false);

      doc.insert(0, 'YhIl');
      doc.insert(0, 'qdsm');
      doc.delete(7, 0);
      doc.insert(12, 'iiPv');
      doc.insert(9, 'V\rSA');

      doc.expectLines();
      doc.expectValidTree();
    });

    test('random bug 10', () {
      final doc = _Document(['\n\n\n\n'], normalizeEol: false);

      doc.insert(3, '\n\r\n\r');
      doc.insert(2, '\n\r\n\n');
      doc.insert(0, '\n\n\r\r');
      doc.insert(3, '\r\r\r\r');
      doc.insert(3, '\n\n\r\r');

      doc.expectLines();
      doc.expectValidTree();
    });

    test('random chunk bug 1', () {
      final doc = _Document(['\n\r\r\n\n\n\r\n\r'], normalizeEol: false);
      doc.delete(0, 2);
      doc.insert(1, '\r\r\n\n');
      doc.insert(7, '\r\r\r\r');

      doc.expectContent();
      doc.expectLineStarts();
      doc.expectValidTree();
    });

    test('random chunk bug 2', () {
      final doc = _Document([
        '\n\r\n\n\n\r\n\r\n\r\r\n\n\n\r\r\n\r\n',
      ], normalizeEol: false);
      doc.insert(16, '\r\n\r\r');
      doc.insert(13, '\n\n\r\r');
      doc.insert(19, '\n\n\r\n');
      doc.delete(5, 0);
      doc.delete(11, 2);

      doc.expectContent();
      doc.expectLineStarts();
      doc.expectValidTree();
    });

    test('random chunk bug 3', () {
      final doc = _Document(['\r\n\n\n\n\n\n\r\n'], normalizeEol: false);
      doc.insert(4, '\n\n\r\n\r\r\n\n\r');
      doc.delete(4, 4);
      doc.insert(11, '\r\n\r\n\n\r\r\n\n');
      doc.delete(1, 2);

      doc.expectContent();
      doc.expectLineStarts();
      doc.expectValidTree();
    });

    test('random chunk bug 4', () {
      final doc = _Document(['\n\r\n\r'], normalizeEol: false);
      doc.insert(4, '\n\n\r\n');
      doc.insert(3, '\r\n\n\n');

      doc.expectContent();
      doc.expectLineStarts();
      doc.expectValidTree();
    });
  });

  group('random is unsupervised', () {
    test('splitting large change buffer', () {
      final doc = _Document([''], normalizeEol: false);

      doc.insert(0, 'WUZ\nXVZY\n');
      doc.insert(8, '\r\r\nZXUWVW');
      doc.delete(10, 7);
      doc.delete(10, 1);
      doc.insert(4, 'VX\r\r\nWZVZ');
      doc.delete(11, 3);
      doc.delete(12, 4);
      doc.delete(8, 0);
      doc.delete(10, 2);
      doc.insert(0, 'VZXXZYZX\r');

      doc.expectContent();

      doc.expectLineStarts();
      doc.expectLines();
      doc.expectValidTree();
    });

    test('random insert delete', () {
      final random = Random(1);
      final doc = _Document([''], normalizeEol: false);
      // The first change must insert something.
      doc.insert(0, _randomText(random, 100));
      for (var i = 1; i < 1000; i++) {
        doc.change(random, length: 100);
      }

      doc.expectContent();
      doc.expectLineStarts();
      doc.expectLines();
      doc.expectValidTree();
    });

    test('random chunks', () {
      final random = Random(2);
      final doc = _Document([
        for (var i = 0; i < 5; i++) _randomText(random, 1000),
      ], normalizeEol: false);
      for (var i = 0; i < 1000; i++) {
        doc.change(random, length: 100);
      }

      doc.expectContent();
      doc.expectLineStarts();
      doc.expectLines();
      doc.expectValidTree();
    });

    test('random chunks 2', () {
      final random = Random(3);
      final doc = _Document([_randomText(random, 1000)], normalizeEol: false);
      for (var i = 0; i < 50; i++) {
        doc.change(random, length: 30);
        doc.expectLines();
      }

      doc.expectContent();
      doc.expectLineStarts();
      doc.expectLines();
      doc.expectValidTree();
    });
  });

  group('buffer api', () {
    test('equal', () {
      final a = _createPieceTree(['abc']);
      final b = _createPieceTree(['ab', 'c']);
      final c = _createPieceTree(['abd']);
      final d = _createPieceTree(['abcd']);

      expect(a.hasSameTextAs(b), isTrue);
      expect(a.hasSameTextAs(c), isFalse);
      expect(a.hasSameTextAs(d), isFalse);
    });

    test('equal with more chunks', () {
      final a = _createPieceTree(['ab', 'cd', 'e']);
      final b = _createPieceTree(['ab', 'c', 'de']);
      expect(a.hasSameTextAs(b), isTrue);
    });

    test('equal 2, empty buffer', () {
      final a = _createPieceTree(['']);
      final b = _createPieceTree(['']);

      expect(a.hasSameTextAs(b), isTrue);
    });

    test('equal 3, empty buffer', () {
      final a = _createPieceTree(['a']);
      final b = _createPieceTree(['']);

      expect(a.hasSameTextAs(b), isFalse);
    });

    test('getLineCharCode - issue #45735', () {
      final doc = _Document(['LINE1\nline2']);
      expect(doc.tree.getLineCharCode(1, 0), 'L'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(1, 1), 'I'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(1, 2), 'N'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(1, 3), 'E'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(1, 4), '1'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(1, 5), '\n'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(2, 0), 'l'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(2, 1), 'i'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(2, 2), 'n'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(2, 3), 'e'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(2, 4), '2'.codeUnitAt(0));
    });

    test('getLineCharCode - issue #47733', () {
      final doc = _Document(['', 'LINE1\n', 'line2']);
      expect(doc.tree.getLineCharCode(1, 0), 'L'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(1, 1), 'I'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(1, 2), 'N'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(1, 3), 'E'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(1, 4), '1'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(1, 5), '\n'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(2, 0), 'l'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(2, 1), 'i'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(2, 2), 'n'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(2, 3), 'e'.codeUnitAt(0));
      expect(doc.tree.getLineCharCode(2, 4), '2'.codeUnitAt(0));
    });

    test('getNearestChunk', () {
      final doc = _Document(['012345678']);

      doc.insert(3, 'ABC');
      expect(doc.tree.getLineContent(1), '012ABC345678');
      expect(doc.tree.getNearestChunk(3), 'ABC');
      expect(doc.tree.getNearestChunk(6), '345678');

      doc.delete(9, 1);
      expect(doc.tree.getLineContent(1), '012ABC34578');
      expect(doc.tree.getNearestChunk(6), '345');
      expect(doc.tree.getNearestChunk(9), '78');
    });
  });

  group('search offset cache', () {
    test('render white space exception', () {
      final doc = _Document([
        'class Name{\n\t\n\t\t\tget() {\n\n\t\t\t}\n\t\t}',
      ]);

      doc.insert(12, 's');

      doc.insert(13, 'e');

      doc.insert(14, 't');

      doc.insert(15, '()');

      doc.delete(16, 1);

      doc.insert(17, '()');

      doc.delete(18, 1);

      doc.insert(18, '}');

      doc.insert(12, '\n');

      doc.delete(12, 1);

      doc.delete(18, 1);

      doc.insert(18, '}');

      doc.delete(17, 2);

      doc.delete(16, 1);

      doc.insert(16, ')');

      doc.delete(15, 2);
      doc.expectContent();
    });

    test('Line breaks replacement is not necessary when EOL is normalized', () {
      final doc = _Document(['abc']);

      doc.insert(3, 'def\nabc');

      doc.expectLineStarts();
      doc.expectLines();
      doc.expectValidTree();
    });

    test(
      'Line breaks replacement is not necessary when EOL is normalized 2',
      () {
        final doc = _Document(['abc\n']);

        doc.insert(4, 'def\nabc');

        doc.expectLineStarts();
        doc.expectLines();
        doc.expectValidTree();
      },
    );

    test(
      'Line breaks replacement is not necessary when EOL is normalized 3',
      () {
        final doc = _Document(['abc\n']);

        doc.insert(2, 'def\nabc');

        doc.expectLineStarts();
        doc.expectLines();
        doc.expectValidTree();
      },
    );

    test(
      'Line breaks replacement is not necessary when EOL is normalized 4',
      () {
        final doc = _Document(['abc\n']);

        doc.insert(3, 'def\nabc');

        doc.expectLineStarts();
        doc.expectLines();
        doc.expectValidTree();
      },
    );
  });

  // Upstream edits a text model, which passes each edit on as a deletion and an
  // insertion, and reads the snapshot of the tree through its own.
  group('snapshot', () {
    void edit(PieceTreeBase tree, Range range, String text) {
      final start = tree.getOffsetAt(range.startLineNumber, range.startColumn);
      final end = tree.getOffsetAt(range.endLineNumber, range.endColumn);
      tree.delete(start, end - start);
      if (text.isNotEmpty) {
        tree.insert(start, text);
      }
    }

    String valueOf(ITextSnapshot snapshot) {
      final result = StringBuffer();
      for (var part = snapshot.read(); part != null; part = snapshot.read()) {
        result.write(part);
      }
      return result.toString();
    }

    test('bug #45564, piece tree pieces should be immutable', () {
      final tree = _createPieceTree(['\n']);
      edit(tree, const Range(2, 1, 2, 1), '!');
      final snapshot = tree.createSnapshot('');
      final snapshot1 = tree.createSnapshot('');
      expect(tree.getLinesContent().join('\n'), valueOf(snapshot));

      edit(tree, const Range(2, 1, 2, 2), '');
      edit(tree, const Range(2, 1, 2, 1), '!');

      expect(tree.getLinesContent().join('\n'), valueOf(snapshot1));
    });

    test('immutable snapshot 1', () {
      final tree = _createPieceTree(['abc\ndef']);
      final snapshot = tree.createSnapshot('');
      edit(tree, const Range(2, 1, 2, 4), '');
      edit(tree, const Range(1, 1, 2, 1), 'abc\ndef');

      expect(tree.getLinesContent().join('\n'), valueOf(snapshot));
    });

    test('immutable snapshot 2', () {
      final tree = _createPieceTree(['abc\ndef']);
      final snapshot = tree.createSnapshot('');
      edit(tree, const Range(2, 1, 2, 1), '!');
      edit(tree, const Range(2, 1, 2, 2), '');

      expect(tree.getLinesContent().join('\n'), valueOf(snapshot));
    });

    test('immutable snapshot 3', () {
      final tree = _createPieceTree(['abc\ndef']);
      edit(tree, const Range(2, 4, 2, 4), '!');
      final snapshot = tree.createSnapshot('');
      edit(tree, const Range(2, 5, 2, 5), '!');

      expect(tree.getLinesContent().join('\n'), isNot(valueOf(snapshot)));
    });
  });

  group('chunk based search', () {
    List<FindMatch> find(
      _Document doc,
      Range range,
      SearchData data, {
      bool captureMatches = true,
    }) => doc.tree.findMatchesLineByLine(
      range,
      data,
      captureMatches: captureMatches,
      limitResultCount: 1000,
    );

    test(
      '#45892. For some cases, the buffer is empty but we still try to search',
      () {
        final doc = _Document(['']);
        doc.tree.delete(0, 1);
        final ret = find(
          doc,
          const Range(1, 1, 1, 1),
          SearchData(RegExp('abc'), WordCharacterClassifier(',./', []), 'abc'),
        );
        expect(ret.length, 0);
      },
    );

    test('#45770. FindInNode should not cross node boundary.', () {
      final doc = _Document([
        [
          'balabalababalabalababalabalaba',
          'balabalababalabalababalabalaba',
          '',
          '* [ ] task1',
          '* [x] task2 balabalaba',
          '* [ ] task 3',
        ].join('\n'),
      ]);

      doc.delete(0, 62);
      doc.delete(16, 1);

      doc.insert(16, ' ');
      final ret = find(
        doc,
        const Range(1, 1, 4, 13),
        SearchData(
          RegExp(r'\[', caseSensitive: false),
          WordCharacterClassifier(',./', []),
          '[',
        ),
      );
      expect(ret.length, 3);

      expect(ret[0].range, const Range(2, 3, 2, 4));
      expect(ret[1].range, const Range(3, 3, 3, 4));
      expect(ret[2].range, const Range(4, 3, 4, 4));
    });

    test('search searching from the middle', () {
      final doc = _Document([
        ['def', 'dbcabc'].join('\n'),
      ]);
      final searchData = SearchData(
        RegExp('a', caseSensitive: false),
        null,
        'a',
      );

      doc.delete(4, 1);
      var ret = find(doc, const Range(2, 3, 2, 6), searchData);
      expect(ret.length, 1);
      expect(ret[0].range, const Range(2, 3, 2, 4));

      doc.delete(4, 1);
      ret = find(doc, const Range(2, 2, 2, 5), searchData);
      expect(ret.length, 1);
      expect(ret[0].range, const Range(2, 2, 2, 3));
    });

    test('#348942. Search should not read buffer text past the end of the search range', () {
      final doc = _Document(['']);
      final searchData = SearchData(RegExp('foo'), null, 'foo');

      doc.insert(0, 'abc foo');
      final beforeRangeEnd = find(
        doc,
        const Range(1, 1, 1, 7),
        searchData,
        captureMatches: false,
      );

      // The deleted 'o' stays in the change buffer right after the remaining text
      doc.delete(6, 1);
      final afterDeletion = find(
        doc,
        const Range(1, 1, 1, 7),
        searchData,
        captureMatches: false,
      );

      expect([beforeRangeEnd, afterDeletion], [<FindMatch>[], <FindMatch>[]]);
    });
  });
}
