import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/strings.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_base.dart';
import 'package:test/test.dart';

/// The longest text that goes into the change buffer.
const _kLimit = 65535;

PieceTreeBase _tree(
  List<String> chunks, {
  String eol = '\n',
  bool eolNormalized = false,
}) => PieceTreeBase(
  [for (final chunk in chunks) TextChunk.of(chunk)],
  eol,
  eolNormalized: eolNormalized,
);

List<int> _pieceLengths(PieceTreeBase tree) => [
  for (final node in tree.tree.nodes) node.piece.length,
];

List<String> _parts(ITextSnapshot snapshot) {
  final parts = <String>[];
  for (var part = snapshot.read(); part != null; part = snapshot.read()) {
    parts.add(part);
  }
  return parts;
}

void main() {
  group('createLineStarts', () {
    test('finds every line ending', () {
      const text = 'a\nb\r\nc\rd';
      expect(createLineStartsFast(text), [0, 2, 5, 7]);
      final lineStarts = createLineStarts(text);
      expect(lineStarts.lineStarts, [0, 2, 5, 7]);
      expect((lineStarts.cr, lineStarts.lf, lineStarts.crlf), (1, 1, 1));
    });

    test('knows basic ASCII', () {
      for (final text in ['', 'a\t\r\n~ ']) {
        expect(createLineStarts(text).isBasicAscii, isTrue);
      }
      for (final text in ['\x1f', '\x7f', 'é']) {
        expect(createLineStarts(text).isBasicAscii, isFalse);
      }
    });

    test(r'takes \r at the end as a line ending', () {
      expect(createLineStartsFast('a\r'), [0, 2]);
      expect(createLineStarts('a\r').cr, 1);
    });
  });

  group('TextChunk, not in upstream:', () {
    test('has no code unit outside of its text', () {
      final chunk = TextChunk.of('ab');
      expect(
        [for (var i = -1; i <= 2; i++) chunk.codeUnitAt(i)],
        [-1, ...'ab'.codeUnits, -1],
      );
    });
  });

  group('PieceTreeBase, not in upstream:', () {
    test('leaves out empty chunks', () {
      final tree = _tree(['', 'a', '', 'b']);
      expect(tree.getLinesRawContent(), 'ab');
      expect(_pieceLengths(tree), [1, 1]);
    });

    test('reads what was typed, however long it is', () {
      // Typed text is kept in blocks of 256 characters.
      const lengths = [1, 255, 256, 257, 100, 156, 600, 1, 1];
      for (final readsBetween in [false, true]) {
        final tree = _tree([]);
        var text = '';
        for (final length in lengths) {
          final typed = String.fromCharCodes([
            for (var i = 0; i < length; i++) 0x4e00 + text.length + i,
          ]);
          tree.insert(text.length, typed);
          text += typed;
          if (readsBetween) {
            expect(tree.getLineContent(1), text);
          }
        }
        expect(_pieceLengths(tree), [text.length]);
        const places = [0, 1, 255, 256, 257, 511, 512, 513, 1024, 1626, 1627];
        for (final start in places) {
          for (final end in places.where((end) => end >= start)) {
            expect(
              tree.getValueInRange(Range(1, start + 1, 1, end + 1)),
              text.substring(start, end),
            );
          }
        }
        expect([
          for (var i = 0; i < text.length; i++) tree.getCharCode(i),
        ], text.codeUnits);
      }
    });

    test('knows the lines of what was typed, however many they are', () {
      final tree = _tree([]);
      final lines = [for (var i = 0; i < 100; i++) '$i'];
      for (final line in lines) {
        tree.insert(tree.length, '$line\n');
      }
      expect(tree.getLinesContent(), [...lines, '']);
      for (final (i, line) in lines.indexed) {
        expect(tree.getLineContent(i + 1), line);
        expect(
          tree.getOffsetAt(i + 1, 1),
          lines.take(i).join(' ').length + (i == 0 ? 0 : 1),
        );
      }
    });

    test('splits a long text', () {
      final tree = _tree(['ab'])..insert(1, 'x' * _kLimit);
      expect(_pieceLengths(tree), [1, _kLimit, 1]);
      tree.insert(1, 'y' * (_kLimit + 1));
      expect(_pieceLengths(tree), [1, _kLimit, 1, _kLimit, 1]);
      expect(
        tree.getLinesRawContent(),
        'a${'y' * (_kLimit + 1)}${'x' * _kLimit}b',
      );
    });

    test('splits a long text in an empty tree', () {
      final tree = _tree([])..insert(0, 'x' * (2 * _kLimit + 1));
      expect(_pieceLengths(tree), [_kLimit, _kLimit, 1]);
      expect(tree.length, 2 * _kLimit + 1);
    });

    test('splits a long text at the start and at the end', () {
      final long = 'x' * (_kLimit + 2);
      final tree = _tree(['ab'])
        ..insert(0, long)
        ..insert(_kLimit + 4, long);
      expect(_pieceLengths(tree), [_kLimit, 2, 2, _kLimit, 2]);
      expect(tree.getLinesRawContent(), '${long}ab$long');
    });

    test('does not split a line ending or a surrogate pair', () {
      for (final pair in ['\r\n', '😀']) {
        final text = '${'x' * (_kLimit - 1)}${pair}y';
        final tree = _tree([])..insert(0, text);
        expect(_pieceLengths(tree), [_kLimit - 1, 3]);
        expect(tree.getLinesRawContent(), text);
      }
    });

    test('does not split at the end of the text', () {
      final text = '${'x' * (2 * _kLimit - 1)}\r';
      final tree = _tree([])..insert(0, text);
      expect(_pieceLengths(tree), [_kLimit, _kLimit]);
    });

    test('adds a long text not to the last piece', () {
      final tree = _tree([])
        ..insert(0, 'a')
        ..insert(1, 'b' * (_kLimit - 1));
      expect(_pieceLengths(tree), [_kLimit]);
      tree.insert(_kLimit, 'c' * _kLimit);
      expect(_pieceLengths(tree), [_kLimit, _kLimit]);
    });

    test('changes the line endings', () {
      final tree = _tree(['a\nb\r', '\nc\r'])..setEol('\r\n');
      expect(tree.eol, '\r\n');
      expect(tree.getLinesRawContent(), 'a\r\nb\r\nc\r\n');
      expect(tree.getLinesContent(), ['a', 'b', 'c', '']);
      expect(tree.lineCount, 4);
      tree.setEol('\n');
      expect(tree.getLinesRawContent(), 'a\nb\nc\n');
    });

    test('changes the line endings of an empty text', () {
      final tree = _tree([])..setEol('\r\n');
      expect((tree.eol, tree.length, tree.lineCount), ('\r\n', 0, 1));
    });

    test('joins the pieces when it changes the line endings', () {
      final tree = _tree([for (var i = 0; i < 10; i++) '${'x' * 9999}\n'])
        ..setEol('\n');
      // A piece ends when it has more than 43690 and the next one would bring it
      // to 87380.
      expect(_pieceLengths(tree), [80000, 20000]);
    });

    test('joins pieces up to about 87380 characters', () {
      // One with at most 43690 always takes the next one.
      for (final (first, second, expected) in [
        (43690, 43690, [87380]),
        (43691, 43688, [87379]),
        (43691, 43689, [43691, 43689]),
      ]) {
        final tree = _tree(['x' * first, 'y' * second])..setEol('\n');
        expect(_pieceLengths(tree), expected);
      }
    });

    test('gives the last position for an offset after the end', () {
      final tree = _tree(['a\nb', 'cd\ne', 'f']);
      expect(tree.length, 8);
      for (final offset in [8, 9, 100]) {
        expect(tree.getPositionAt(offset), const Position(3, 3));
      }
    });

    test('has the same text as another tree', () {
      final tree = _tree(['ab', 'c\nd']);
      expect(tree.hasSameTextAs(_tree(['a', 'bc', '\nd'])), isTrue);
      expect(tree.hasSameTextAs(_tree(['abc\ne'])), isFalse);
      expect(tree.hasSameTextAs(_tree(['ab\ncd'])), isFalse);
      expect(tree.hasSameTextAs(_tree(['abc d'])), isFalse);
      expect(tree.hasSameTextAs(_tree(['abc\nde'])), isFalse);
      expect(_tree([]).hasSameTextAs(_tree([])), isTrue);
    });

    test('gives the length of a line', () {
      final tree = _tree(['ab\r\n', '\r\nc'], eol: '\r\n', eolNormalized: true);
      expect(
        [for (var line = 1; line <= 3; line++) tree.getLineLength(line)],
        [2, 0, 1],
      );
    });

    test('gives the length of a line in one piece or in several', () {
      // Each piece begins or ends at another place of a line.
      const pieces = ['a', 'bc\n', '\n', 'def\ngh', '', 'i\n\n', 'jklm', '\nn'];
      for (var from = 0; from < pieces.length; from++) {
        for (var to = from + 1; to <= pieces.length; to++) {
          final chunks = pieces.sublist(from, to);
          final tree = _tree(chunks);
          // The same text in many small pieces, so that the tree is deeper
          final typed = _tree([]);
          final text = chunks.join();
          for (var i = text.length - 1; i >= 0; i--) {
            typed.insert(0, text[i]);
          }
          final lengths = [for (final line in text.split('\n')) line.length];
          for (final it in [tree, typed]) {
            expect(
              [
                for (var line = 1; line <= it.lineCount; line++)
                  it.getLineLength(line),
              ],
              lengths,
              reason: '$chunks',
            );
          }
        }
      }
    });

    test('gives characters', () {
      final tree = _tree(['ab', '\nc']);
      expect([
        for (var i = 0; i < 4; i++) tree.getCharCode(i),
      ], 'ab\nc'.codeUnits);
      expect(tree.getLineCharCode(2, 0), 'c'.codeUnitAt(0));
      expect(() => tree.getCharCode(4), throwsRangeError);
    });

    test('gives the text up to the end of a piece', () {
      final tree = _tree(['abc', 'def']);
      expect(tree.getNearestChunk(0), 'abc');
      expect(tree.getNearestChunk(2), 'c');
      expect(tree.getNearestChunk(3), 'def');
      expect(tree.getNearestChunk(6), '');
    });

    test('gives a range with other line endings', () {
      final tree = _tree(['a\r\nb\nc']);
      const range = Range(1, 1, 3, 2);
      expect(tree.getValueInRange(range), 'a\r\nb\nc');
      expect(tree.getValueInRange(range, '\n'), 'a\nb\nc');
      expect(tree.getValueInRange(range, '\r\n'), 'a\r\nb\r\nc');
      expect(tree.getValueInRange(const Range(2, 1, 2, 1)), '');
    });

    test('knows after an insertion whether the line endings are alike', () {
      final tree = _tree(['a\n'], eolNormalized: true)
        ..insert(2, 'b\n', eolNormalized: true);
      expect(tree.getValueInRange(const Range(1, 1, 3, 1), '\n'), 'a\nb\n');
      tree.insert(4, 'c\r\nd');
      expect(tree.getLinesContent(), ['a', 'b', 'c', 'd']);
      expect(tree.getLineContent(3), 'c');
      expect(tree.getValueInRange(const Range(1, 1, 4, 2), '\n'), 'a\nb\nc\nd');
    });

    test('ends a range at the end of the line', () {
      final tree = _tree(['ab\nc']);
      expect(tree.getValueInRange(const Range(1, 1, 1, 9)), 'ab\n');
      for (final next in ['b\ncdefghijk', 'b\nc\ndefghijk']) {
        expect(
          _tree(['a', next]).getValueInRange(const Range(1, 1, 1, 9)),
          'ab\n',
          reason: 'the line ends in the next piece',
        );
      }
    });

    test('gives the lines when a piece starts inside of a line ending', () {
      final tree = _tree(['a\r\nb\r\n'], eol: '\r\n', eolNormalized: true)
        ..delete(0, 2);
      expect(tree.getLinesRawContent(), '\nb\r\n');
      expect(tree.getLinesContent(), ['', 'b', '']);
    });

    test('does nothing when nothing is deleted', () {
      final tree = _tree(['ab'])
        ..delete(1, 0)
        ..delete(1, -1);
      expect(tree.getLinesRawContent(), 'ab');
      expect(_pieceLengths(tree), [2]);
    });

    test('counts the lines when a piece takes the place of a deleted one', () {
      // Both have one character, but only the next one is a line feed, so that
      // the length above them stays the same and the number of lines does not.
      final tree = _tree([for (var i = 0; i < 38; i++) i == 4 ? '\n' : 'a'])
        ..delete(3, 1);
      expect(tree.getLinesRawContent(), 'aaa\n${'a' * 33}');
      expect(tree.lineCount, 2);
      expect(tree.getOffsetAt(2, 1), 4);
    });

    test('leaves no empty piece', () {
      // The \n moves to the new text, which leaves nothing of the old piece.
      final tree = _tree(['a', '\n'])..insert(1, 'b\r');
      expect(tree.getLinesRawContent(), 'ab\r\n');
      expect(tree.lineCount, 2);
      expect(_pieceLengths(tree), everyElement(isPositive));
    });
  });

  group('PieceTreeBase.getLineContent of a long line, not in upstream:', () {
    // Each character is another one than those near it, so that a block at a
    // wrong place is noticed.
    String longText(int length, {int seed = 0}) => String.fromCharCodes([
      for (var i = 0; i < length; i++) 0x21 + (i * 7 + i ~/ 90 + seed) % 90,
    ]);

    test('is right after each of many edits', () {
      for (var seed = 0; seed < 12; seed++) {
        final random = Random(seed);
        final wide = seed.isOdd ? '\u1ed5' : '';
        var eol = seed % 3 == 0 ? '\r\n' : '\n';
        var text =
            'a$eol${longText(9000, seed: seed)}$wide${longText(6000)}$eol'
            '${longText(12000, seed: seed + 1)}${eol}b';
        final cut = 7000 + random.nextInt(3000);
        final tree = _tree([
          text.substring(0, cut),
          text.substring(cut),
        ], eol: eol);

        void check(String reason) {
          final lines = text.split(eol);
          expect(tree.lineCount, lines.length, reason: reason);
          // Not always in the same order, and sometimes only one of them
          final numbers = [for (var i = 1; i <= lines.length; i++) i];
          for (final line in numbers..shuffle(random)) {
            if (random.nextInt(4) > 0) {
              expect(
                tree.getLineContent(line) == lines[line - 1],
                isTrue,
                reason: '$reason, line $line',
              );
            }
          }
        }

        check('at first');
        var place = 5000;
        for (var step = 0; step < 120; step++) {
          // Most edits are near the last one, as those of a user.
          place = random.nextInt(5) == 0
              ? random.nextInt(text.length + 1)
              : (place + random.nextInt(7) - 3).clamp(0, text.length);
          final inserted = switch (random.nextInt(12)) {
            0 => eol,
            1 => longText(5000, seed: step),
            2 => '',
            _ => 'x$step',
          };
          var end = (place + random.nextInt(3)).clamp(0, text.length);
          if (random.nextInt(20) == 0) {
            end = (place + 3000).clamp(0, text.length);
          }
          if (eol == '\r\n') {
            // The text model never divides a line ending.
            bool isInside(int offset) => text.startsWith(eol, offset - 1);
            if (place > 0 && isInside(place)) place--;
            if (end > 0 && isInside(end)) end++;
          }
          tree
            ..delete(place, end - place)
            ..insert(place, inserted, eolNormalized: true);
          text = text.replaceRange(place, end, inserted);
          check('$seed, step $step');
          if (step == 60) {
            final other = eol == '\n' ? '\r\n' : '\n';
            tree.setEol(other);
            text = text.replaceAll(eol, other);
            eol = other;
            check('$seed, other line endings');
            place = place.clamp(0, text.length);
          }
        }
      }
    });

    test('keeps the blocks of long lines', testOn: 'vm', () {
      final line = longText(9000);
      PieceTreeBase edited(int length, int place) {
        final tree = _tree(['a\n${longText(length)}\n$line\nb']);
        expect(tree.getLineContent(2), hasLength(length));
        expect(tree.keptBlockCount, 0, reason: 'a line in one piece');
        // The line starts at 2, so that a part before the place starts there.
        tree
          ..insert(place + 2, 'x')
          ..getLineContent(2);
        return tree;
      }

      final tree = edited(9000, 4500);
      // 1024 to 4096 and 5120 to 8192
      expect(tree.keptBlockCount, 3 + 3);
      tree
        ..insert(4503, 'y')
        ..getLineContent(2);
      expect(tree.keptBlockCount, 3 + 3);
      tree.getLineContent(1);
      expect(tree.keptBlockCount, 3 + 3, reason: 'a short line');
      tree
        ..insert(9000 + 5 + 2000, 'z')
        ..getLineContent(3);
      // 11264 to 17408, only from the part after the place
      expect(tree.keptBlockCount, 6 + 6, reason: 'another line too');
      tree.setEol('\r\n');
      expect(tree.keptBlockCount, 0, reason: 'another text');

      // A line in two chunks: one that is used as a whole needs no blocks, and
      // those of both are kept.
      final inTwo = _tree([line, line])
        ..insert(4096, 'x')
        ..getLineContent(1);
      expect(inTwo.keptBlockCount, 4 + 4);
      inTwo
        ..insert(9000 + 1 + 4096, 'y')
        ..getLineContent(1);
      expect(inTwo.keptBlockCount, 2 * (4 + 4));

      expect(edited(4096 + 10, 4096).keptBlockCount, 3);
      expect(edited(4096 + 10, 4095).keptBlockCount, 0, reason: 'short part');
    });

    test('keeps no more blocks than the limit', testOn: 'vm', () {
      const longest = 512 * 1024;
      PieceTreeBase edited(int first, int second) =>
          _tree(['a\n', longText(first + second), '\nb'])
            ..insert(first + 2, 'x')
            ..getLineContent(2);
      final tree = edited(longest, longest);
      expect(tree.keptBlockCount, 1024);
      tree
        ..insert(longest + 3, 'y')
        ..getLineContent(2);
      expect(tree.keptBlockCount, 1024, reason: 'the same blocks');

      expect(edited(longest + 1, longest).keptBlockCount, 511);
      expect(edited(longest, longest + 1).keptBlockCount, 512);

      // Two long lines need some blocks more than the limit.
      final two = _tree([
        '${longText(longest)}\n${longText(longest)}\n${longText(20000)}',
        '\nb',
      ]);
      for (final line in [3, 2, 1]) {
        two
          ..insert(two.getOffsetAt(line, 5000), 'x')
          ..getLineContent(line);
      }
      expect(two.keptBlockCount, inInclusiveRange(1, 30));
    });

    test('is right with more text than the blocks may have', () {
      const length = 2500000;
      var line = longText(length);
      final tree = _tree(['a\n$line\nb']);
      // Parts below and above the limit of 1024 blocks, together above it
      for (final place in [1000000, 1000001, 1700000, 500, length - 500]) {
        tree.insert(place + 2, 'x');
        line = line.replaceRange(place, place, 'x');
        expect(tree.getLineContent(2) == line, isTrue, reason: '$place');
      }
    });
  });

  test('PieceTreeBase.delete of line feeds in two pieces, not in upstream', () {
    final tree = _tree(['\na'])
      ..insert(0, '\r\n')
      ..delete(0, 1)
      ..delete(0, 2);
    expect(tree.getLinesRawContent(), 'a');
    expect(tree.lineCount, 1);
    expect(tree.getPositionAt(1), const Position(1, 2));
  });

  group('PieceTreeBase.createSnapshot, not in upstream:', () {
    test('starts with the byte order mark', () {
      final tree = _tree(['ab', 'c']);
      expect(_parts(tree.createSnapshot('')), ['ab', 'c']);
      expect(_parts(tree.createSnapshot('\ufeff')), ['\ufeffab', 'c']);
      expect(_parts(_tree([]).createSnapshot('\ufeff')), ['\ufeff']);
      expect(_parts(_tree([]).createSnapshot('')), ['']);
    });

    test('does not change with the tree', () {
      final tree = _tree(['abc\ndef'])..insert(3, 'x');
      final snapshot = tree.createSnapshot('');
      final other = tree.createSnapshot('');
      tree
        ..insert(4, 'y')
        ..delete(0, 3)
        ..insert(0, 'z\n');
      expect(_parts(snapshot).join(), 'abcx\ndef');
      tree.setEol('\r\n');
      expect(_parts(other).join(), 'abcx\ndef');
      expect(tree.getLinesRawContent(), 'z\r\nxy\r\ndef');
    });
  });

  group('PieceTreeBase.createSnapshot with half a line ending:', () {
    test(r'takes a \n that is typed after its \r, as upstream', () {
      final tree = _tree([])..insert(0, 'a\r');
      final snapshot = tree.createSnapshot('');
      tree.insert(2, '\n');
      expect(_parts(snapshot), ['a\r\n']);
    });
  });

  test('PieceTreeBase.validateColumn, not in upstream', () {
    final random = Random(1);
    const parts = ['a', 'xyz', '📚', '\ud83d', '\udcda'];
    for (final eol in ['\n', '\r\n']) {
      String text(int length) => [
        for (var i = 0; i < length; i++)
          random.nextInt(4) == 0 ? eol : parts[random.nextInt(parts.length)],
      ].join();

      for (var round = 0; round < 20; round++) {
        final tree = _tree([text(20), text(20)], eol: eol, eolNormalized: true);
        for (var edit = 0; edit < 10; edit++) {
          for (var number = 1; number <= tree.lineCount; number++) {
            final line = tree.getLineContent(number);
            for (var column = -1; column <= line.length + 3; column++) {
              final inLine = column.clamp(1, line.length + 1);
              final isInPair =
                  inLine > 1 &&
                  inLine <= line.length &&
                  isHighSurrogate(line.codeUnitAt(inLine - 2));
              expect(
                tree.validateColumn(number, column),
                isInPair ? inLine - 1 : inLine,
                reason: 'line $number, column $column in "$line"',
              );
            }
          }
          expect(tree.validateColumn(tree.lineCount + 1, 5), 1);
          final number = 1 + random.nextInt(tree.lineCount);
          final length = tree.getLineLength(number);
          final column = 1 + random.nextInt(length + 1);
          final offset = tree.getOffsetAt(number, column);
          tree
            ..insert(offset, text(3))
            // The first piece then starts behind the first half of a pair.
            ..insert(0, '\ud83da$eol')
            ..delete(0, 1);
        }
      }
    }
  });

  group('PieceTreeBase.findMatchesLineByLine, not in upstream:', () {
    List<(int, int, int)> find(
      PieceTreeBase tree,
      RegExp regExp, {
      Range? range,
      String? simple,
      bool wholeWords = false,
      int limit = 1000,
    }) => [
      for (final FindMatch(:range, :matches) in tree.findMatchesLineByLine(
        range ??
            Range.fromPositions(
              tree.getPositionAt(0),
              tree.getPositionAt(tree.length),
            ),
        SearchData(
          regExp,
          wholeWords
              ? WordCharacterClassifier(kUsualWordSeparators, const [])
              : null,
          simple,
        ),
        captureMatches: false,
        limitResultCount: limit,
      ))
        if (matches == null && range.startLineNumber == range.endLineNumber)
          (range.startLineNumber, range.startColumn, range.endColumn),
    ];

    test('finds a match that goes over the border of two pieces', () {
      final tree = _tree(['a foo', 'bar b\nfoob', 'ar\n']);
      for (final simple in [null, 'foobar']) {
        expect(find(tree, RegExp('foobar'), simple: simple), [
          (1, 3, 9),
          (2, 1, 7),
        ]);
      }
    });

    test('stops at the limit', () {
      final tree = _tree(['a a\na a\n', 'a a', ' a a\na a']);
      for (final simple in [null, 'a']) {
        final all = find(tree, RegExp('a'), simple: simple);
        expect(all, hasLength(10));
        for (var limit = 1; limit <= 10; limit++) {
          expect(
            find(tree, RegExp('a'), simple: simple, limit: limit),
            all.take(limit),
          );
        }
      }
    });

    test('finds a text in many lines as an expression does', () {
      const count = 100;
      for (final eol in ['\n', '\r\n', '\r']) {
        for (final distance in [1, 15, 16, 17, 47, 48, 49, 200]) {
          final text = [
            for (var i = 0; i < count; i++)
              (i + 1) % distance == 0 ? 'foo food foo$eol' : 'x$eol',
          ].join();
          final tree = _tree([text], eol: eol)..insert(text.length ~/ 2, 'foo');
          for (final wholeWords in [false, true]) {
            for (final limit in [1, 3, 1000]) {
              for (final start in [0, 1, 40]) {
                List<(int, int, int)> matches(String pattern) => find(
                  tree,
                  RegExp(pattern),
                  range: Range.fromPositions(
                    tree.getPositionAt(start),
                    tree.getPositionAt(tree.length - start),
                  ),
                  wholeWords: wholeWords,
                  limit: limit,
                );
                // A group is the same for the search, but not a plain text.
                expect(matches('foo'), matches('(?:foo)'));
                if (!wholeWords) {
                  expect(matches('foo'), isNotEmpty);
                }
              }
            }
          }
        }
      }
    });

    test('finds a text in a long line as an expression does', () {
      // The parts end after 512, 1536 and 3584 characters from the start.
      for (final (pattern, unit) in [
        ('foo', 'foo food foo.xx-'),
        ('foo', '${'x' * 507} foo '),
        ('foo', '${'x' * 508} foo '),
        ('foo', '${'x' * 509} foo '),
        ('foo', '${'x' * 510} foo '),
        ('foo', '${'x' * 511} foo '),
        ('foo', '${'x' * 512} foo '),
        ('foo', '${'x' * 513} foo '),
        ('aa', 'a'),
        // One that is no whole word hides the next one.
        ('a-a', 'xa-a-a  '),
        ('a-a', 'xa-a-a '),
        ('f', ' f ff'),
        ('\u{1f600}', '\u{1f600}'),
        ('\u{1f600}', '\u{1f600}\u{1f600}x'),
        ('\ud83d', '\u{1f600}\ud83dx'),
        ('\ude00', '\u{1f600}\ude00x'),
      ]) {
        final text = (unit * 5000).substring(0, 5000);
        final trees = [
          _tree(['x', text, 'y']),
          _tree(['x'])..insert(1, text),
          _tree([text, text])..insert(2500, 'foo'),
        ];
        for (final (i, tree) in trees.indexed) {
          for (final wholeWords in [false, true]) {
            for (final start in [2, 3, 4, 1500]) {
              for (final end in [tree.length, tree.length - 100]) {
                for (final limit in [1, 100000]) {
                  List<(int, int, int)> matches(String pattern) => find(
                    tree,
                    RegExp(pattern, unicode: true),
                    range: Range(1, start, 1, end),
                    wholeWords: wholeWords,
                    limit: limit,
                  );
                  // A group is the same for the search, but not a plain text.
                  expect(
                    matches(pattern),
                    matches('(?:$pattern)'),
                    reason: '$pattern in $unit, $i, $wholeWords, $start, $end',
                  );
                }
              }
            }
          }
        }
      }
    });

    test('sees no half of a pair at the border of two parts', () {
      // The search starts behind the first character of its piece, so that it
      // stays in the piece, and its parts end after 512 and 1536 characters.
      for (final shift in [-1, 0, 1]) {
        final text =
            '${'x' * (512 + shift)}\u{1f600}${'x' * 1022}\u{1f600}${'x' * 1000}';
        final trees = [
          _tree(['x', text, 'y']),
          _tree(['x'])..insert(1, text),
        ];
        for (final tree in trees) {
          for (final (pattern, columns) in [
            ('\ud83d', <int>[]),
            ('\ude00', <int>[]),
            ('\u{1f600}', [514 + shift, 1538 + shift]),
          ]) {
            final matches = find(
              tree,
              RegExp(pattern, unicode: true),
              range: Range(1, 3, 1, tree.length),
            );
            expect(matches, [
              for (final column in columns) (1, column, column + 2),
            ], reason: '${pattern.codeUnits}, $shift');
          }
        }
      }
    });

    test('finds the other forms of a letter in a long line', () {
      for (final (pattern, form) in [
        ('\u{10400}\u{10428}', '\u{10428}\u{10400}'),
        ('stra\u00dfe', 'STRA\u1e9eE'),
        ('sk', '\u017f\u212a'),
        ('\u03c3\u03c2', '\u03a3\u03c3'),
      ]) {
        for (var length = 503; length < 518; length++) {
          final tree = _tree(['x', '${'-' * length}$form--', 'y']);
          expect(
            find(
              tree,
              RegExp(pattern, unicode: true, caseSensitive: false),
              range: Range(1, 3, 1, tree.length),
            ),
            [(1, length + 2, length + 2 + pattern.length)],
            reason: '$pattern, $length',
          );
        }
      }
    });

    test('has only forms of a letter that are as long as the letter', () {
      // The parts of a search overlap by the length of the pattern.
      final letters = [
        for (final match
            in RegExp(r'\p{Changes_When_Casemapped}', unicode: true).allMatches(
              String.fromCharCodes([
                for (var char = 0; char < 0x110000; char++)
                  if (char < 0xd800 || char > 0xdfff) char,
              ]),
            ))
          match[0]!,
      ];
      expect(letters, hasLength(greaterThan(2500)));
      final text = letters.join();
      for (final letter in letters) {
        for (final match in RegExp(
          letter,
          unicode: true,
          caseSensitive: false,
        ).allMatches(text)) {
          if (match.end - match.start != letter.length) {
            fail('$letter also finds ${match[0]}');
          }
        }
      }
    });

    test('finds a text with a line ending in it', () {
      // After each line, so that one is wherever the search takes the text
      // apart. The first line keeps it from being a whole chunk.
      final tree = _tree(['${'ba\r' * 100}b'], eol: '\r');
      final matches = tree.findMatchesLineByLine(
        const Range(1, 2, 101, 2),
        SearchData(RegExp('a\rb'), null, null),
        captureMatches: false,
        limitResultCount: 1000,
      );
      expect(matches.map((match) => match.range), [
        for (var line = 1; line <= 100; line++) Range(line, 2, line, 5),
      ]);
    });

    test('finds only whole words', () {
      final tree = _tree(['foo food\nfo', 'o\nfoo', 'd foo']);
      for (final simple in [null, 'foo']) {
        expect(find(tree, RegExp('foo'), simple: simple, wholeWords: true), [
          (1, 1, 4),
          (2, 1, 4),
          (3, 6, 9),
        ]);
      }
    });

    test('sees the text before the range in the same piece', () {
      final tree = _tree(['xab\nab']);
      const range = Range(1, 2, 2, 3);
      expect(find(tree, RegExp('(?<=x)a'), range: range), [(1, 2, 3)]);
      expect(find(tree, RegExp('(?<!x)a'), range: range), [(2, 1, 2)]);
      expect(find(tree, RegExp(r'\ba'), range: range), [(2, 1, 2)]);
      expect(find(tree, RegExp('^a'), range: range), isEmpty);
      expect(find(tree, RegExp('^a', multiLine: true), range: range), [
        (2, 1, 2),
      ]);
    });

    test('sees all of the text before the range that a lookbehind needs', () {
      expect(
        find(
          _tree(['xyzab']),
          RegExp('(?<=xyz)a'),
          range: const Range(1, 4, 1, 6),
        ),
        [(1, 4, 5)],
      );
    });

    test('sees a whole surrogate pair before the range', () {
      expect(
        find(
          _tree(['a😀b']),
          RegExp(r'\b.', unicode: true),
          range: const Range(1, 3, 1, 5),
        ),
        [(1, 2, 4), (1, 4, 5)],
        reason: 'as upstream: the match starts before the range',
      );
    });

    test('sees nothing before the range with word separators', () {
      final tree = _tree(['xab']);
      const range = Range(1, 2, 1, 4);
      expect(find(tree, RegExp('(?<!x)ab'), range: range, wholeWords: true), [
        (1, 2, 4),
      ]);
    });

    test('ends at the end of the range in a line of several pieces', () {
      final tree = _tree(['aa', 'aa\na', 'aaa']);
      for (final simple in [null, 'a']) {
        expect(
          find(
            tree,
            RegExp('a'),
            simple: simple,
            range: const Range(1, 2, 2, 3),
          ),
          [(1, 2, 3), (1, 3, 4), (1, 4, 5), (2, 1, 2), (2, 2, 3)],
        );
      }
    });

    test('knows the line of a match in a later piece', () {
      final tree = _tree(['x\nx', 'x\nx\na\nx', 'x\na\nx']);
      expect(find(tree, RegExp('a')), [(4, 1, 2), (6, 1, 2)]);
    });

    test('finds only what is in the range', () {
      final tree = _tree(['aaa\naaa\naaa']);
      expect(find(tree, RegExp('a'), range: const Range(1, 3, 3, 2)), [
        (1, 3, 4),
        (2, 1, 2),
        (2, 2, 3),
        (2, 3, 4),
        (3, 1, 2),
      ]);
    });

    test('takes the start of the range as the start of the text', () {
      // In two pieces, so that the line is searched as a whole
      final tree = _tree(['xfo', 'o foo']);
      List<(int, int, int)> matches(
        String pattern, {
        String? simple,
        bool wholeWords = false,
      }) => find(
        tree,
        RegExp(pattern),
        range: const Range(1, 2, 1, 9),
        simple: simple,
        wholeWords: wholeWords,
      );
      for (final simple in [null, 'foo']) {
        for (final wholeWords in [false, true]) {
          expect(matches('foo', simple: simple, wholeWords: wholeWords), [
            (1, 2, 5),
            (1, 6, 9),
          ]);
        }
      }
      expect(matches('^foo'), [(1, 2, 5)]);

      // Half a character
      final pairs = _tree(['a\u{1f600}b', 'c\u{1f600}']);
      List<(int, int, int)> inPairs(String pattern) => find(
        pairs,
        RegExp(pattern, unicode: true),
        range: const Range(1, 3, 1, 8),
      );
      expect(inPairs('\u{1f600}'), [(1, 6, 8)]);
      expect(inPairs('\ude00'), [(1, 3, 4)]);
    });

    test('finds no empty match at the end of the range', () {
      final whole = _tree(['abo']);
      final lines = _tree(['abo\nb', 'ob\nab']);
      for (final wholeWords in [false, true]) {
        expect(find(whole, RegExp('o*'), wholeWords: wholeWords), [
          if (!wholeWords) (1, 1, 1),
          if (!wholeWords) (1, 2, 2),
          if (!wholeWords) (1, 3, 4),
        ]);
      }
      expect(find(whole, RegExp('o*'), range: const Range(1, 1, 1, 3)), [
        (1, 1, 1),
        (1, 2, 2),
      ]);
      expect(find(lines, RegExp('x*'), range: const Range(1, 1, 1, 3)), [
        (1, 1, 1),
        (1, 2, 2),
      ]);
      expect(find(lines, RegExp('x*'), range: const Range(3, 1, 3, 3)), [
        (3, 1, 1),
        (3, 2, 2),
      ]);
    });

    test('finds nothing in an empty text', () {
      expect(find(_tree([]), RegExp('a')), isEmpty);
    });
  });
}
