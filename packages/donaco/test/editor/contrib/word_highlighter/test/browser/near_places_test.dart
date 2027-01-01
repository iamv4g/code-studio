// Upstream has no tests for this: there the first places of the text count.
import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/word_highlighter/browser/near_places.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';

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

  const top = Position(1, 1);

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
        ).findNear(const [Range(1150, 1, 1160, 4)], top);
        expect(places.isComplete, isComplete, reason: '$count');
        expect(places.ranges, hasLength(min(count, 999)));
        expect(places.isEnoughFor(const [Range(1, 1, 1200, 4)]), isComplete);
      }
    });

    test('are as many above the lines in view as below', () {
      final text = createText(List.filled(5000, 'a foo'));
      final search = searchFor('foo', text);
      NearPlaces near(int from, int to) =>
          search.findNear([Range(from, 1, to, 6)], top);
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
      ).findNear(const [Range(2000, 1, 2000, 6)], top);
      bool isEnough(Range range) => places.isEnoughFor([range]);
      // From the end of the one before to the start of the one behind
      expect(isEnough(const Range(1500, 6, 2500, 3)), isTrue);
      expect(isEnough(const Range(1500, 5, 1600, 1)), isFalse);
      expect(isEnough(const Range(2400, 1, 2500, 4)), isFalse);
      expect(
        places.isEnoughFor(const [
          Range(1600, 1, 1700, 1),
          Range(3000, 1, 3001, 1),
        ]),
        isFalse,
      );
      // At an end of the text there is nothing more.
      final first = searchFor(
        'foo',
        text,
      ).findNear(const [Range(3, 1, 9, 6)], top);
      expect(first.isEnoughFor(const [Range(1, 1, 999, 6)]), isTrue);
      final last = searchFor(
        'foo',
        text,
      ).findNear(const [Range(4000, 1, 5000, 6)], const Position(5000, 1));
      expect(last.isEnoughFor(const [Range(4500, 1, 5000, 6)]), isTrue);
    });

    test('are those at the cursor if there are too many in view', () {
      final text = createText(['', List.filled(5000, 'foo').join(' '), '']);
      final search = searchFor('foo', text);
      List<int> columns(Position cursor) {
        final places = search.findNear(const [Range(1, 1, 3, 1)], cursor);
        expect(places.ranges, hasLength(999));
        // Another search would find the same as long as the view stays.
        expect(places.isEnoughFor(const [Range(1, 1, 3, 1)]), isTrue);
        expect(places.isComplete, isFalse);
        return [
          places.ranges.first.startColumn,
          places.ranges.last.startColumn,
        ];
      }

      expect(columns(top), [1, 998 * 4 + 1]);
      expect(columns(const Position(2, 8001)), [1501 * 4 + 1, 2499 * 4 + 1]);
      expect(columns(const Position(3, 1)), [4001 * 4 + 1, 4999 * 4 + 1]);
    });

    test('are in a part of a long line', () {
      final text = createText([List.filled(5000, 'foo').join(' ')]);
      final places = searchFor(
        'foo',
        text,
      ).findNear(const [Range(1, 8001, 1, 8101)], top);
      // The 25 in view, and 487 on each side of them
      expect(places.ranges.first.startColumn, 8001 - 487 * 4);
      expect(places.ranges.last.startColumn, 8001 + 511 * 4);
      expect(places.ranges, hasLength(999));
    });

    test(
      'are those at the cursor in a line that is far longer than a view',
      () {
        final text = createText(['', List.filled(50000, 'foo').join(' '), '']);
        const view = Range(1, 1, 3, 1);
        final search = searchFor('foo', text);
        final places = search.findNear(const [view], const Position(2, 100001));
        expect(places.ranges.first.startColumn, 100001 - 499 * 4);
        expect(places.ranges, hasLength(999));
        expect(places.isEnoughFor(const [view]), isTrue);
        expect(places.isComplete, isFalse);
        // It is not in view.
        expect(
          search
              .findNear(const [Range(2, 1, 3, 1)], const Position(1, 1))
              .ranges
              .first,
          const Range(2, 1, 2, 4),
        );
        expect(
          searchFor('bar', text).findNear(const [view], top).isComplete,
          isTrue,
        );
      },
    );

    test('do not count what is hidden between the lines in view', () {
      final text = createText([
        for (var i = 0; i < 20; i++) 'foo',
        for (var i = 0; i < 5000; i++) 'foo',
        for (var i = 0; i < 20; i++) 'foo foo',
      ]);
      const view = [Range(11, 1, 20, 4), Range(5021, 1, 5030, 8)];
      final places = searchFor('foo', text).findNear(view, top);
      expect(places.ranges, hasLength(30));
      expect(linesOf(places), (11, 5030));
      expect(places.isEnoughFor(view), isTrue);
      expect(places.isEnoughFor(const [Range(10, 1, 20, 4)]), isFalse);

      // Few hidden ones are marked too, with those around the view.
      final few = searchFor(
        'foo',
        text,
      ).findNear(const [Range(11, 1, 20, 4), Range(101, 1, 110, 4)], top);
      expect(linesOf(few), (1, 999));

      // A text over several lines
      final spanning = searchFor('foo\nfoo foo', text).findNear(view, top);
      expect(spanning.isComplete, isTrue);
      final pairs = searchFor('foo\nfoo', text).findNear(view, top);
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
      ).findNear(const [Range(2002, 1, 2002, 4)], top);
      expect(linesOf(places), (1003, 2999));
      expect(places.ranges, hasLength(999));
      expect(places.isEnoughFor(const [Range(1003, 1, 3000, 4)]), isTrue);
      expect(places.isEnoughFor(const [Range(1002, 1, 1002, 4)]), isFalse);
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
                  const ['a', 'aa', 'Aa', 'b', '😀', 'a-a'][random.nextInt(6)],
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
        ][random.nextInt(8)];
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
        for (final hasMore in const [false, true]) {
          final places = search.findNear([view], position(), hasMore: hasMore);
          expect(places.isComplete, all.length <= 999);
          expect(places.ranges, hasLength(min(999, all.length)));
          if (all.isEmpty) continue;
          final first = all.indexOf(places.ranges.first);
          expect(
            places.ranges,
            all.sublist(first, first + places.ranges.length),
          );
          expect(places.isEnoughFor([view]), isTrue);
          final inView = all.where(view.containsRange).toSet();
          if (inView.length > 999) continue;
          expect(places.ranges.toSet().containsAll(inView), isTrue);
          expect(
            places.isEnoughFor([
              places.ranges.first.plusRange(places.ranges.last),
            ]),
            isTrue,
          );
          if (first > 0) {
            expect(places.isEnoughFor([all[first - 1]]), isFalse);
          }
          final last = first + places.ranges.length - 1;
          if (last + 1 < all.length) {
            expect(places.isEnoughFor([all[last + 1]]), isFalse);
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
