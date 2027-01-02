// Upstream has no tests for this: there the first places of the text count.
import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/word_highlighter/browser/near_places.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';

const _kTop = Position(1, 1);

extension on NearPlaces {
  bool isEnough(List<Range> view, [Position cursor = _kTop]) =>
      isEnoughFor(view, cursor);
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  ITextModel createText(Iterable<String> lines, [String eol = '\n']) {
    final text = createTextModel(lines.join(eol));
    addTearDown(text.dispose);
    return text;
  }

  PlaceSearch searchFor(
    String searched,
    ITextModel text, {
    bool matchCase = true,
    String? wordSeparators,
  }) => PlaceSearch(
    text,
    searched,
    matchCase: matchCase,
    wordSeparators: wordSeparators,
  );

  /// The lines of the first and the last one, which are the only ones in theirs.
  (int, int) linesOf(NearPlaces places) =>
      (places.ranges.first.startLineNumber, places.ranges.last.startLineNumber);

  group('The places that are nearest', () {
    test('are all if there are not too many', () {
      for (final (count, isComplete) in const [
        (0, true),
        (998, true),
        (999, true),
        (1000, false),
      ]) {
        final text = createText([
          for (var i = 0; i < 1200; i++) i < count ? 'foo' : 'bar',
        ]);
        final places = searchFor(
          'foo',
          text,
        ).findNear(const [Range(1150, 1, 1160, 4)], _kTop);
        expect(places.isComplete, isComplete, reason: '$count');
        expect(places.ranges, hasLength(min(count, 999)));
        expect(places.isEnough(const [Range(1, 1, 1200, 4)]), isComplete);
      }
    });

    test('are as many above the lines in view as below', () {
      final text = createText(List.filled(5000, 'a foo'));
      final search = searchFor('foo', text);
      NearPlaces near(int from, int to) =>
          search.findNear([Range(from, 1, to, 6)], _kTop);
      // 499 above and below the one line
      expect(linesOf(near(2000, 2000)), (1501, 2499));
      expect(linesOf(near(2000, 2100)), (1551, 2549));
      // What one side does not have, the other one gets.
      expect(linesOf(near(1, 10)), (1, 999));
      expect(linesOf(near(300, 310)), (1, 999));
      expect(linesOf(near(4990, 5000)), (4002, 5000));
      expect(linesOf(near(1000, 1998)), (1000, 1998));
      for (final (from, to) in const [(2000, 2000), (1, 10), (4990, 5000)]) {
        expect(near(from, to).ranges, hasLength(999));
      }
    });

    test('tell up to where there are no others', () {
      final text = createText(List.filled(5000, 'a foo'));
      final places = searchFor(
        'foo',
        text,
      ).findNear(const [Range(2000, 1, 2000, 6)], _kTop);
      bool isEnough(Range range) => places.isEnough([range], _kTop);
      // From the end of the one before to the start of the one behind
      expect(isEnough(const Range(1500, 6, 2500, 3)), isTrue);
      expect(isEnough(const Range(1500, 5, 1600, 1)), isFalse);
      expect(isEnough(const Range(2400, 1, 2500, 4)), isFalse);
      expect(
        places.isEnough(const [
          Range(1600, 1, 1700, 1),
          Range(3000, 1, 3001, 1),
        ]),
        isFalse,
      );
      // At an end of the text there is nothing more.
      final first = searchFor(
        'foo',
        text,
      ).findNear(const [Range(3, 1, 9, 6)], _kTop);
      expect(first.isEnough(const [Range(1, 1, 999, 6)]), isTrue);
      final last = searchFor(
        'foo',
        text,
      ).findNear(const [Range(4000, 1, 5000, 6)], const Position(5000, 1));
      expect(last.isEnough(const [Range(4500, 1, 5000, 6)]), isTrue);
    });

    test('are those at the cursor if there are too many in view', () {
      final text = createText(['', List.filled(5000, 'foo').join(' '), '']);
      final search = searchFor('foo', text);
      List<int> columns(Position cursor) {
        final places = search.findNear(const [Range(1, 1, 3, 1)], cursor);
        expect(places.ranges, hasLength(999));
        // Another search would find the same as long as the view stays, and the cursor.
        expect(places.isEnough(const [Range(1, 1, 3, 1)], cursor), isTrue);
        expect(places.dependsOnCursor, isTrue);
        expect(places.isComplete, isFalse);
        return [
          places.ranges.first.startColumn,
          places.ranges.last.startColumn,
        ];
      }

      expect(columns(_kTop), [1, 998 * 4 + 1]);
      expect(columns(const Position(2, 8001)), [1501 * 4 + 1, 2499 * 4 + 1]);
      expect(columns(const Position(3, 1)), [4001 * 4 + 1, 4999 * 4 + 1]);
    });

    test('are in a part of a long line', () {
      final text = createText([List.filled(5000, 'foo').join(' ')]);
      final places = searchFor(
        'foo',
        text,
      ).findNear(const [Range(1, 8001, 1, 8101)], _kTop);
      // The 25 in view, and 487 on each side of them
      expect(places.ranges.first.startColumn, 8001 - 487 * 4);
      expect(places.ranges.last.startColumn, 8001 + 511 * 4);
      expect(places.ranges, hasLength(999));
    });

    test('at the cursor are others when it goes past them', () {
      final text = createText(['', List.filled(5000, 'foo').join(' '), '']);
      const view = [Range(1, 1, 3, 1)];
      bool isEnough(Position from, int column) => searchFor(
        'foo',
        text,
      ).findNear(view, from).isEnough(view, Position(2, column));
      const middle = Position(2, 8001);
      expect(isEnough(middle, 1501 * 4 + 1), isTrue);
      expect(isEnough(middle, 1501 * 4), isFalse);
      expect(isEnough(middle, 2499 * 4 + 4), isTrue);
      expect(isEnough(middle, 2499 * 4 + 5), isFalse);
      // There are none before the first and behind the last.
      expect(
        searchFor('foo', text).findNear(view, _kTop).isEnough(view),
        isTrue,
      );
      const end = Position(3, 1);
      expect(
        searchFor('foo', text).findNear(view, end).isEnough(view, end),
        isTrue,
      );
      // A cursor that is not in view has no marks.
      const part = [Range(2, 1, 2, 9001)];
      final places = searchFor('foo', text).findNear(part, _kTop);
      expect(places.isEnough(part, const Position(2, 9002)), isTrue);
      expect(places.isEnough(part, const Position(2, 9001)), isFalse);
    });

    test('at the cursor are no longer enough when the view has moved', () {
      final text = createText(
        List.filled(200, List.filled(25, 'foo').join(' ')),
      );
      const view = [Range(151, 1, 200, 100)];
      const cursor = Position(151, 2);
      final places = searchFor('foo', text).findNear(view, cursor);
      expect(places.ranges, hasLength(999));
      expect(places.isEnough(view, cursor), isTrue);
      expect(places.isEnough(const [Range(192, 1, 200, 100)], cursor), isFalse);
      // All of them are marked there.
      expect(places.isEnough(const [Range(151, 1, 180, 100)], cursor), isTrue);
    });

    test('have one that begins above the view', () {
      final text = createText([List.filled(5000, '0').join(',')]);
      final places = searchFor(
        ',0',
        text,
      ).findNear(const [Range(1, 7957, 1, 9999)], _kTop);
      expect(places.ranges, contains(const Range(1, 7956, 1, 7958)));
      final folded = createText(List.filled(6000, '0,0'));
      const view = [Range(5, 1, 6, 4), Range(5021, 1, 5025, 4)];
      expect(
        searchFor('0\n0', folded).findNear(view, _kTop).ranges.first,
        const Range(4, 3, 5, 2),
      );
    });

    test('with whole words that have a space are those from the top', () {
      for (final count in const [3000, 3001, 3002, 3003]) {
        final text = createText(['${'x' * count} ${'0 ' * 1500}${'x' * 9000}']);
        final places = searchFor(
          '0 0',
          text,
          wordSeparators: kUsualWordSeparators,
        ).findNear(const [Range(1, 5000, 1, 5100)], _kTop);
        expect(places.ranges, hasLength(750));
        for (final (i, range) in places.ranges.indexed) {
          expect(range.startColumn, count + 2 + 4 * i);
        }
      }
    });

    test('that could overlap are those from the top, wherever it begins', () {
      void expectFromTop(
        ITextModel text,
        String searched,
        List<Range> view, {
        bool matchCase = true,
        String? wordSeparators,
      }) {
        final places = searchFor(
          searched,
          text,
          matchCase: matchCase,
          wordSeparators: wordSeparators,
        ).findNear(view, _kTop).ranges;
        final all = {
          for (final it in text.findMatches(
            searched,
            isRegex: false,
            matchCase: matchCase,
            wordSeparators: wordSeparators,
            captureMatches: false,
            limitResultCount: 10000,
          ))
            it.range,
        };
        expect(places, isNotEmpty);
        expect(all.containsAll(places), isTrue, reason: '$searched at $view');
      }

      for (final (searched, letter, matchCase, wordSeparators) in const [
        // The same in more ways than small letters show
        ('sſ', 's', false, null),
        ('Aa', 'a', false, null),
        ('aa', 'a', true, null),
        // No separators are none, and not words.
        ('aa', 'a', true, ''),
        ('--', '-', true, kUsualWordSeparators),
      ]) {
        final text = createText(['x' * 5000 + letter * 9001 + 'x' * 5000]);
        for (var column = 9500; column < 9504; column++) {
          expectFromTop(
            text,
            searched,
            [Range(1, column, 1, column + 100)],
            matchCase: matchCase,
            wordSeparators: wordSeparators,
          );
        }
      }
      final lines = createText(List.filled(6001, 'foo'));
      for (var line = 2000; line < 2004; line++) {
        for (final separators in const [null, kUsualWordSeparators]) {
          for (final view in [
            [Range(line, 1, line + 10, 4)],
            [Range(line, 1, line + 3, 4), const Range(5000, 1, 5003, 4)],
          ]) {
            expectFromTop(lines, 'foo\nfoo', view, wordSeparators: separators);
          }
        }
      }
    });

    test('are not all when just so many are found as can be marked', () {
      // 999 in view, and one far away
      final text = createText([
        for (var i = 0; i < 37; i++) List.filled(27, 'foo').join(' '),
        for (var i = 0; i < 5000; i++) 'some other line',
        'foo',
      ]);
      const view = Range(1, 1, 37, 108);
      final places = searchFor('foo', text).findNear(const [view], _kTop);
      expect(places.ranges, hasLength(999));
      expect(places.isComplete, isFalse);
      // They are all there is for a long way.
      expect(places.dependsOnCursor, isFalse);
      expect(places.isEnough(const [Range(1, 1, 40, 1)]), isTrue);
      expect(places.isEnough(const [Range(5030, 1, 5038, 4)]), isFalse);

      const parts = [Range(1, 1, 37, 108), Range(5000, 1, 5010, 1)];
      final inside = searchFor(
        'o o',
        text,
      ).findNear(const [...parts, Range(5038, 1, 5038, 4)], _kTop);
      expect(inside.isComplete, isTrue);
      final many = createText([
        for (var i = 0; i < 37; i++) List.filled(27, 'foo').join(' '),
        for (var i = 0; i < 2000; i++) 'foo',
        'bar',
      ]);
      final shown = searchFor(
        'foo',
        many,
      ).findNear(const [view, Range(2038, 1, 2038, 4)], _kTop);
      expect(shown.ranges, hasLength(999));
      expect(shown.dependsOnCursor, isFalse);
    });

    test('are all also if some are hidden and there are not too many', () {
      for (final count in const [999, 1000]) {
        final text = createText(List.filled(count, 'foo'));
        final places = searchFor('foo', text).findNear([
          const Range(1, 1, 5, 4),
          Range(count - 4, 1, count, 4),
        ], _kTop);
        expect(places.isComplete, count == 999);
        expect(places.ranges, hasLength(count == 999 ? 999 : 10));
      }
    });

    test('are found far away from a view that has none', () {
      for (final count in const [998, 999, 1000, 3000]) {
        final text = createText([
          for (var i = 0; i < count; i++) 'foo',
          for (var i = 0; i < 20000; i++) 'some other line',
        ]);
        final places = searchFor(
          'foo',
          text,
        ).findNear([Range(count + 15000, 1, count + 15010, 1)], _kTop);
        expect(places.isComplete, count <= 999);
        expect(places.ranges, hasLength(min(count, 999)));
        expect(places.ranges.last.startLineNumber, count);
      }
    });

    test('have a last one that goes on behind what was searched', () {
      // It searches 4096 characters more on each side first.
      final text = createText([
        '${'foo ' * 5000}${'x' * 4104} foo ${'x' * 9000}',
      ]);
      const view = Range(1, 20001, 1, 20011);
      const last = Range(1, 24106, 1, 24109);
      expect(text.getValueInRange(last), 'foo');
      final places = searchFor('foo', text).findNear(const [view], _kTop);
      expect(places.ranges.last, last);
      expect(places.isEnough(const [last]), isTrue);
    });

    test('are in view also if many more are hidden', () {
      final text = createText(List.filled(6000, 'foo'));
      const view = [Range(16, 1, 20, 4), Range(5021, 1, 5025, 4)];
      for (final searched in const ['foo', '\nfoo', 'foo\n']) {
        final places = searchFor(searched, text).findNear(view, _kTop);
        expect(
          places.ranges.where((it) => it.startLineNumber > 5000),
          hasLength(greaterThanOrEqualTo(5)),
        );
        expect(places.ranges.length, lessThan(20));
        expect(places.isEnough(view), isTrue);
      }
    });

    test('do not count what is hidden between the lines in view', () {
      final text = createText([
        for (var i = 0; i < 20; i++) 'foo',
        for (var i = 0; i < 5000; i++) 'foo',
        for (var i = 0; i < 20; i++) 'foo foo',
      ]);
      const view = [Range(11, 1, 20, 4), Range(5021, 1, 5030, 8)];
      final places = searchFor('foo', text).findNear(view, _kTop);
      expect(places.ranges, hasLength(30));
      expect(linesOf(places), (11, 5030));
      expect(places.isEnough(view), isTrue);
      expect(places.isEnough(const [Range(10, 1, 20, 4)]), isFalse);

      // Few hidden ones are marked too, with those around the view.
      final few = searchFor(
        'foo',
        text,
      ).findNear(const [Range(11, 1, 20, 4), Range(101, 1, 110, 4)], _kTop);
      expect(linesOf(few), (1, 999));

      // A text over several lines
      final spanning = searchFor('foo\nfoo foo', text).findNear(view, _kTop);
      expect(spanning.isComplete, isTrue);
      final pairs = searchFor('foo\nfoo', text).findNear(view, _kTop);
      expect(
        [for (final range in pairs.ranges) range.startLineNumber],
        [
          11,
          13,
          15,
          17,
          19,
          5021,
          5022,
          5023,
          5024,
          5025,
          5026,
          5027,
          5028,
          5029,
          5030,
        ],
      );
    });

    test('over several lines are those that a search from the top finds', () {
      final text = createText(List.filled(4001, 'foo'));
      final places = searchFor(
        'foo\nfoo',
        text,
      ).findNear(const [Range(2002, 1, 2002, 4)], _kTop);
      expect(linesOf(places), (1003, 2999));
      expect(places.ranges, hasLength(999));
      expect(places.isEnough(const [Range(1003, 1, 3000, 4)]), isTrue);
      expect(places.isEnough(const [Range(1002, 1, 1002, 4)]), isFalse);
    });

    test('are those of a search of the whole text', () {
      final random = Random(7);
      for (var run = 0; run < 150; run++) {
        // Some parts have many, others none.
        final lines = <String>[];
        final count = 1 + random.nextInt(6000);
        while (lines.length < count) {
          final width = random.nextInt(4);
          for (var i = random.nextInt(900); i >= 0; i--) {
            final isLong = run.isOdd && random.nextInt(1500) == 0;
            final words = isLong ? 20000 : random.nextInt(width + 1);
            lines.add(
              [
                for (var j = 0; j < words; j++)
                  const [
                    'a',
                    'aa',
                    'Aa',
                    'b',
                    '😀',
                    'a-a',
                    'a a',
                    's',
                    'ſ',
                  ][random.nextInt(9)],
              ].join(const [' ', '', '-'][random.nextInt(3)]),
            );
          }
        }
        final text = createText(lines, run % 3 == 0 ? '\r\n' : '\n');
        final searched = const [
          'a',
          'aa',
          'b',
          'a-a',
          '😀',
          'aab',
          'a\na',
          'b\na',
          'a a',
          'sſ',
        ][random.nextInt(10)];
        final matchCase = random.nextBool();
        final separators = random.nextBool() ? kUsualWordSeparators : null;
        final search = searchFor(
          searched,
          text,
          matchCase: matchCase,
          wordSeparators: separators,
        );
        final all = [
          for (final match in text.findMatches(
            searched,
            isRegex: false,
            matchCase: matchCase,
            wordSeparators: separators,
            captureMatches: false,
            limitResultCount: 1 << 30,
          ))
            match.range,
        ];
        Position position() {
          final line = 1 + random.nextInt(text.lineCount);
          return Position(
            line,
            1 + random.nextInt(text.getLineMaxColumn(line)),
          );
        }

        final from = 1 + random.nextInt(text.lineCount);
        final to = min(text.lineCount, from + random.nextInt(60));
        // A long line can be wrapped, so that only a part of it is in view.
        final column = 1 + random.nextInt(text.getLineMaxColumn(from));
        final view = Range(
          from,
          text.getLineMaxColumn(from) > 1000 ? column : 1,
          to,
          min(text.getLineMaxColumn(to), from == to ? column + 2000 : 2000),
        );
        for (var i = 0; i < 2; i++) {
          final places = search.findNear([view], position());
          expect(places.isComplete, all.length <= 999);
          expect(places.ranges, hasLength(min(999, all.length)));
          if (all.isEmpty) continue;
          final first = all.indexOf(places.ranges.first);
          expect(
            places.ranges,
            all.sublist(first, first + places.ranges.length),
          );
          expect(places.isEnough([view]), isTrue);
          final inView = all.where(view.containsRange).toSet();
          if (inView.length > 999) continue;
          // What begins above the view and goes on in it is there too.
          final touching = all.where(view.isIntersecting).toSet();
          if (touching.length <= 999) inView.addAll(touching);
          expect(places.ranges.toSet().containsAll(inView), isTrue);
          expect(
            places.isEnough([
              places.ranges.first.plusRange(places.ranges.last),
            ]),
            isTrue,
          );
          if (first > 0) {
            expect(places.isEnough([all[first - 1]]), isFalse);
          }
          final last = first + places.ranges.length - 1;
          if (last + 1 < all.length) {
            expect(places.isEnough([all[last + 1]]), isFalse);
          }
        }

        // With a part that is hidden
        final hiddenTo = min(text.lineCount, to + 1 + random.nextInt(4000));
        if (hiddenTo < text.lineCount) {
          final parts = [
            Range(from, 1, to, text.getLineMaxColumn(to)),
            Range(
              hiddenTo + 1,
              1,
              hiddenTo + 1,
              text.getLineMaxColumn(hiddenTo + 1),
            ),
          ];
          final places = search.findNear(parts, position());
          final inView = all.where(
            (it) => parts.any((p) => p.containsRange(it)),
          );
          expect(places.isComplete, all.length <= 999);
          expect(places.ranges.length, lessThanOrEqualTo(999));
          expect(
            places.ranges,
            all.where(places.ranges.toSet().contains).toList(),
          );
          if (inView.length <= 900) {
            expect(places.ranges.toSet().containsAll(inView), isTrue);
          }
        }

        // The commands that go from place to place are for words.
        for (var i = searched.contains('\n') ? 10 : 0; i < 10; i++) {
          final at = all.isNotEmpty && random.nextBool()
              ? all[random.nextInt(all.length)].startPosition
              : position();
          final next = all.where((it) => at.isBefore(it.startPosition));
          expect(search.findNext(at), next.firstOrNull ?? all.firstOrNull);
          final own = all.where((it) => it.containsPosition(at)).lastOrNull;
          final start = own?.startPosition ?? at;
          final previous = all.where((it) => it.startPosition.isBefore(start));
          expect(
            search.findPrevious(at),
            previous.lastOrNull ?? all.lastOrNull,
          );
        }
      }
    });
  });

  group('The parts in view', () {
    List<Range> partsOf(
      List<String> lines, {
      Position cursor = _kTop,
      bool isWrapped = false,
    }) => getPartsInView(
      createWholeEditor(
        lines.join('\n'),
        services: createTestServices(contributions: const []),
        options: EditorOptions(wordWrap: isWrapped ? .on : .off),
      )..position = cursor,
    );
    final long = 'x' * 100000;

    test('are the lines', () {
      expect(partsOf(const ['a', 'bc']), const [Range(1, 1, 2, 3)]);
      expect(partsOf(List.filled(20, 'foo')).single.endLineNumber, 10);
      expect(partsOf(['x' * 16384]), const [Range(1, 1, 1, 16385)]);
      expect(partsOf(['x' * 16385]), const [Range(1, 1, 1, 8192)]);
      // Also if all lines together are more than that
      expect(partsOf(['x' * 16384, 'y']), const [Range(1, 1, 2, 2)]);
      // Many short lines are no long one.
      final wide = 'x' * 4000;
      expect(partsOf(List.filled(8, wide)), const [Range(1, 1, 8, 4001)]);
    });

    test('have the beginning of a long line', () {
      expect(partsOf(['a', long, 'b', 'c']), const [
        Range(1, 1, 1, 2),
        Range(2, 1, 2, 8192),
        Range(3, 1, 4, 2),
      ]);
      expect(partsOf([long, long]), const [
        Range(1, 1, 1, 8192),
        Range(2, 1, 2, 8192),
      ]);
    });

    test('have what is around the cursor', () {
      for (final column in const [49152, 50000, 53247]) {
        expect(partsOf(['a', long, 'b'], cursor: Position(2, column)), const [
          Range(1, 1, 1, 2),
          Range(2, 45056, 2, 57344),
          Range(3, 1, 3, 2),
        ]);
      }
      expect(partsOf([long], cursor: const Position(1, 100001)), const [
        Range(1, 94208, 1, 100001),
      ]);
      expect(partsOf([long], cursor: const Position(1, 4095)), const [
        Range(1, 1, 1, 8192),
      ]);
      expect(partsOf([long], cursor: const Position(1, 4096)), const [
        Range(1, 1, 1, 12288),
      ]);
    });

    test('are all that is shown of a line that is wrapped', () {
      final [part] = partsOf([long], isWrapped: true);
      expect(part.endColumn, lessThan(1000));
      // Also in two rows, and on a very large screen
      final twoRows = createWholeEditor(
        'x' * 18000,
        services: createTestServices(contributions: const []),
        options: EditorOptions(
          wordWrap: .wordWrapColumn,
          wordWrapColumn: 10000,
        ),
      );
      expect(twoRows.viewModel.lineCount, 2);
      expect(getPartsInView(twoRows), const [Range(1, 1, 1, 18001)]);
      final editor = createWholeEditor(
        'a\n$long',
        services: createTestServices(contributions: const []),
        options: EditorOptions(wordWrap: .on),
        linesInView: 1000,
      );
      final [large] = getPartsInView(editor);
      expect(large, editor.viewModel.partlyVisibleRanges.single);
      expect(large.endColumn, greaterThan(kMaxColumnsInView));
    });
  });

  group('An editor with marks', () {
    late CodeEditor editor;
    late NearPlacesWatcher watcher;
    var calls = 0;

    void create() {
      calls = 0;
      editor = createWholeEditor(
        List.filled(5000, 'foo').join('\n'),
        services: createTestServices(contributions: const []),
      );
      watcher = NearPlacesWatcher(editor, () => calls++);
      addTearDown(watcher.dispose);
    }

    void showLine(int line) => editor.scrollTo(
      top: editor.viewModel.viewLayout
          .getVerticalOffsetForLineNumber(line)
          .toDouble(),
    );

    const known = NearPlaces([Range(1, 1, 1, 4)], known: [Range(1, 1, 101, 1)]);

    test('asks for others when it shows lines without', () {
      create();
      watcher.watch(known);
      showLine(50);
      expect(calls, 0);
      showLine(95);
      expect(calls, 1);
      showLine(50);
      expect(calls, 1);

      // The first and the last line count also if only a part of them is in view.
      editor.scrollTo(top: editor.scrollTop + 1);
      expect(calls, 1);
      watcher.watch(const NearPlaces([], known: [Range(1, 1, 59, 4)]));
      editor.scrollTo(top: editor.scrollTop + 1);
      expect(calls, 2);

      watcher.watch(null);
      showLine(3000);
      expect(calls, 2);
      watcher.watch(const NearPlaces([]));
      showLine(1);
      expect(calls, 2);
      watcher.watch(known);
      showLine(3000);
      expect(calls, 3);
      watcher.dispose();
      showLine(2000);
      expect(calls, 3);
    });

    test('asks when it gets larger and when lines are hidden', () {
      create();
      watcher.watch(known);
      showLine(85);
      expect(calls, 0);
      final EditorEnvironment(:width, :height) =
          editor.configuration.environment;
      editor.configuration.environment = EditorEnvironment(
        width: width,
        height: 3 * height,
      );
      expect(calls, greaterThan(0));
      calls = 0;
      editor.updateOptions(EditorOptions(readOnly: true));
      expect(calls, 0);
      editor.configuration.environment = EditorEnvironment(
        width: width,
        height: height,
      );
      calls = 0;
      editor.viewModel.setHiddenAreas(const [Range(87, 1, 4000, 1)]);
      expect(calls, greaterThan(0));
    });

    test('asks after a move only if the places depend on the cursor', () {
      create();
      showLine(3000);
      watcher.watch(known);
      editor.position = const Position(3001, 1);
      expect(calls, 0);
      watcher.watch(
        NearPlaces(
          const [],
          known: const [Range(3001, 1, 3002, 1)],
          dense: (
            view: getPartsInView(editor),
            center: const Range(3001, 1, 3002, 1),
          ),
        ),
      );
      editor.position = const Position(3001, 2);
      expect(calls, 0);
      editor.position = const Position(3003, 1);
      expect(calls, 1);
      editor.position = const Position(1, 1);
      expect(calls, 1);
    });

    test('asks when the cursor comes into a long line and leaves it', () {
      calls = 0;
      final editor = createWholeEditor(
        ['foo', 'x' * 100000].join('\n'),
        services: createTestServices(contributions: const []),
        options: EditorOptions(wordWrap: .off),
      );
      final watcher = NearPlacesWatcher(editor, () => calls++);
      addTearDown(watcher.dispose);
      editor.position = const Position(2, 50000);
      watcher.watch(NearPlaces(const [], known: getPartsInView(editor)));
      editor.position = const Position(2, 50001);
      expect(calls, 0);
      editor.position = const Position(1, 1);
      expect(calls, 1);
      watcher.watch(NearPlaces(const [], known: getPartsInView(editor)));
      editor.position = const Position(1, 2);
      expect(calls, 1);
      editor.position = const Position(2, 50000);
      expect(calls, 2);
    });

    test('does not ask for the places of another text', () {
      create();
      showLine(3000);
      watcher.watch(known);
      final other = createText(List.filled(5000, 'bar'));
      editor.setText(other);
      showLine(2000);
      expect(calls, 0);
    });
  });
}
