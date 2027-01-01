import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/find/browser/find_decorations.dart';
import 'package:test/test.dart';

import '../../../../test/browser/whole_editor.dart';

/// Upstream tests most of it only with the find model.
void main() {
  late CodeEditor editor;
  late FindDecorations decorations;

  void create(String text, {int linesInView = 10}) {
    editor = createWholeEditor(text, linesInView: linesInView);
    decorations = FindDecorations(editor);
    addTearDown(decorations.dispose);
  }

  void mark(List<Range> ranges, [List<Range> scopes = const []]) =>
      decorations.set([for (final it in ranges) .new(it, null)], scopes);

  /// The marks of the text by what they are.
  Map<String, List<Range>> marks() {
    final result = <String, List<Range>>{};
    for (final it in editor.text.getAllDecorations()) {
      final name = it.options.description;
      if (name.contains('find')) (result[name] ??= []).add(it.range);
    }
    return result;
  }

  test('marks the match of the cursor and its lines', () {
    create('ab ab\nab\n');
    const matches = [
      Range(1, 1, 1, 3),
      Range(1, 4, 1, 6),
      // With its line break.
      Range(2, 1, 3, 1),
    ];
    mark(matches, const [Range(1, 1, 2, 3)]);
    expect(decorations.count, 3);
    expect(marks(), {
      'find-match': matches,
      'find-scope': const [Range(1, 1, 2, 3)],
    });

    expect(decorations.setCurrentFindMatch(matches[1]), 2);
    expect(marks(), {
      'find-match': [matches[0], matches[2]],
      'current-find-match': [matches[1]],
      'find-range-highlight': [matches[1]],
      'find-scope': const [Range(1, 1, 2, 3)],
    });
    expect(decorations.setCurrentFindMatch(matches[2]), 3);
    expect(marks()['find-range-highlight'], const [Range(2, 1, 2, 3)]);
    expect(marks()['find-match'], matches.sublist(0, 2));

    expect(decorations.setCurrentFindMatch(const Range(1, 1, 1, 2)), 0);
    expect(marks()['find-match'], matches);
    expect(marks()['find-range-highlight'], isNull);
    expect(decorations.setCurrentFindMatch(null), 0);

    decorations.setCurrentFindMatch(matches[0]);
    mark([matches[1]]);
    expect(marks(), {
      'find-match': [matches[1]],
    });
    decorations.setCurrentFindMatch(matches[1]);
    decorations.dispose();
    expect(marks(), isEmpty);
    expect(decorations.count, 0);
  });

  test('knows where the cursor was', () {
    create('ab ab');
    expect(decorations.startPosition, const Position(1, 1));
    mark(const [Range(1, 4, 1, 6)]);
    decorations.setCurrentFindMatch(const Range(1, 4, 1, 6));
    decorations.setStartPosition(const Position(1, 3));
    expect(decorations.startPosition, const Position(1, 3));
    expect(marks()['current-find-match'], isNull);
  });

  test('finds the match before and after a place', () {
    create('ab ab\nab');
    expect(decorations.matchBeforePosition(const Position(1, 1)), isNull);
    expect(decorations.matchAfterPosition(const Position(1, 1)), isNull);
    const first = Range(1, 1, 1, 3);
    const second = Range(1, 4, 1, 6);
    const third = Range(2, 1, 2, 3);
    mark(const [first, second, third]);
    for (final (line, column, before, after) in const [
      ...[(1, 1, third, first), (1, 2, third, second), (1, 3, first, second)],
      ...[(1, 4, first, second), (1, 5, first, third), (1, 6, second, third)],
      ...[(2, 1, second, third), (2, 2, second, first), (2, 3, third, first)],
    ]) {
      final position = Position(line, column);
      expect(decorations.matchBeforePosition(position), before);
      expect(decorations.matchAfterPosition(position), after);
    }
    expect(decorations.getDecorationRangeAt(0), first);
    expect(decorations.getDecorationRangeAt(2), third);
    expect(decorations.getDecorationRangeAt(3), isNull);
    expect(decorations.getDecorationRangeAt(-1), isNull);
  });

  test('knows which match a selection is or touches', () {
    create('aaa a');
    mark(const [
      ...[Range(1, 1, 1, 2), Range(1, 2, 1, 3), Range(1, 3, 1, 4)],
      Range(1, 5, 1, 6),
    ]);
    for (final (start, end, position) in const [
      ...[(1, 1, 1), (1, 2, 1), (2, 2, 1), (2, 3, 2), (3, 4, 3), (4, 4, 3)],
      ...[(4, 5, 3), (5, 5, 4), (5, 6, 4), (1, 6, 1), (6, 6, 4)],
    ]) {
      expect(
        decorations.getCurrentMatchesPosition(Range(1, start, 1, end)),
        position,
        reason: '$start to $end',
      );
    }
    mark(const [Range(1, 3, 1, 4)]);
    expect(decorations.getCurrentMatchesPosition(const Range(1, 1, 1, 2)), 0);
    expect(decorations.getCurrentMatchesPosition(const Range(1, 5, 1, 6)), 0);
    mark(const []);
    expect(decorations.getCurrentMatchesPosition(const Range(1, 1, 1, 2)), 0);
  });

  test('the matches of another editor on the same text do not count', () {
    create('ab ab ab');
    final other = CodeEditor(editor.services, text: editor.text);
    addTearDown(other.dispose);
    final others = FindDecorations(other)
      ..set(const [.new(Range(1, 1, 1, 3), null)], const []);
    addTearDown(others.dispose);
    mark(const [Range(1, 4, 1, 6), Range(1, 7, 1, 9)]);
    expect(decorations.getCurrentMatchesPosition(const Range(1, 7, 1, 9)), 2);
    expect(decorations.getCurrentMatchesPosition(const Range(1, 1, 1, 3)), 0);
  });

  test('still finds them after an edit', () {
    create('ab ab ab');
    mark(const [Range(1, 1, 1, 3), Range(1, 4, 1, 6), Range(1, 7, 1, 9)]);
    // Two of them are at one place now.
    editor.edit([const .new(range: Range(1, 1, 1, 6), text: '')]);
    expect(decorations.getDecorationRangeAt(1), const Range(1, 1, 1, 1));
    expect(decorations.setCurrentFindMatch(const Range(1, 2, 1, 4)), 3);
    expect(decorations.setCurrentFindMatch(const Range(1, 1, 1, 1)), 1);
    expect(
      decorations.matchAfterPosition(const Position(1, 1)),
      const Range(1, 1, 1, 1),
    );
    mark(const [], const [Range(1, 1, 1, 4)]);
    expect(decorations.findScopes, const [Range(1, 1, 1, 4)]);
    editor.edit([const .new(range: Range(1, 1, 1, 1), text: 'x\n')]);
    expect(decorations.findScopes, const [Range(1, 1, 2, 4)]);
  });

  test('forgets what went away with the text', () {
    create('ab');
    mark(const [Range(1, 1, 1, 3)], const [Range(1, 1, 1, 3)]);
    decorations.setCurrentFindMatch(const Range(1, 1, 1, 3));
    decorations.reset();
    expect(decorations.count, 0);
    expect(decorations.findScopes, isEmpty);
    expect(decorations.setCurrentFindMatch(null), 0);
  });

  test('knows a match that begins where another one was deleted', () {
    create('ab ab');
    mark(const [Range(1, 1, 1, 3), Range(1, 4, 1, 6)]);
    editor.executeEdits('test', const [
      .new(range: Range(1, 1, 1, 4), text: null),
    ]);
    expect(decorations.getCurrentMatchesPosition(const Range(1, 1, 1, 1)), 1);
    expect(decorations.getCurrentMatchesPosition(const Range(1, 1, 1, 3)), 2);
  });

  test('shows a match that is empty, and all of the lines', () {
    create('a\nb');
    mark(
      const [Range(1, 1, 1, 1), Range(2, 1, 2, 1)],
      const [Range(2, 1, 2, 2)],
    );
    decorations.setCurrentFindMatch(const Range(1, 1, 1, 1));
    final options = {
      for (final it in editor.text.getAllDecorations())
        it.options.description: it.options,
    };
    expect(options['find-match']!.showIfCollapsed, isTrue);
    expect(options['current-find-match']!.showIfCollapsed, isTrue);
    expect(
      options['current-find-match']!.zIndex,
      greaterThan(options['find-match']!.zIndex),
    );
    expect(options['find-range-highlight']!.isWholeLine, isTrue);
    expect(options['find-scope']!.isWholeLine, isTrue);
  });

  group('the marks at the scrollbar', () {
    /// One match in each of [lines].
    void markLines(Iterable<int> lines) =>
        mark([for (final line in lines) Range(line, 1, line, 2)]);

    test('are one for each of a thousand matches', () {
      create('a\n' * 1001);
      markLines([for (var i = 1; i <= 1000; i++) i]);
      expect(marks().keys, ['find-match']);
      expect(FindDecorations.findMatch.overviewRuler, isNotNull);
      markLines([for (var i = 1; i <= 1001; i++) i]);
      expect(marks().keys, contains('find-match-only-overview'));
      for (final it in editor.text.getAllDecorations()) {
        if (it.options.description == 'find-match-no-overview') {
          expect(it.options.showIfCollapsed, isTrue);
        }
      }
    });

    test('are joined where there is no room between them', () {
      // 190 pixels for 1901 lines, so that 3 pixels have 31 of them.
      create('${'a\n' * 1900}a');
      markLines([
        for (var i = 1; i <= 1000; i++) i,
        1031,
        1062,
        // One line too far.
        1094,
        1900,
      ]);
      expect(marks()['find-match-only-overview'], const [
        Range(1, 1, 1062, 1),
        Range(1094, 1, 1094, 1),
        Range(1900, 1, 1900, 1),
      ]);
      expect(marks()['find-match-no-overview'], hasLength(1004));

      // The match of the cursor is like the others again when it goes on.
      decorations.setCurrentFindMatch(const Range(1, 1, 1, 2));
      expect(marks()['find-match-no-overview'], hasLength(1003));
      decorations.setCurrentFindMatch(null);
      expect(marks()['find-match-no-overview'], hasLength(1004));
      decorations.dispose();
      expect(marks(), isEmpty);
    });

    test('have two lines between them at least', () {
      create('a\n' * 1010, linesInView: 1000);
      markLines([for (var i = 1; i <= 1001; i++) i, 1003, 1006]);
      expect(marks()['find-match-only-overview'], const [
        Range(1, 1, 1003, 1),
        Range(1006, 1, 1006, 1),
      ]);
    });

    test('are one with a long match', () {
      create('a\n' * 1100, linesInView: 1000);
      mark([
        for (var i = 1; i <= 1000; i++) Range(i, 1, i, 2),
        const Range(1001, 1, 1050, 2),
        const Range(1052, 1, 1052, 2),
      ]);
      expect(marks()['find-match-only-overview'], const [Range(1, 1, 1052, 1)]);
    });

    test('are one without a height', () {
      create('a\n' * 1100, linesInView: 0);
      editor.configuration.reservedHeight = 5;
      expect(editor.getOption(.layoutInfo).height, 0);
      markLines([for (var i = 1; i <= 1001; i++) i, 1099]);
      expect(marks()['find-match-only-overview'], const [Range(1, 1, 1099, 1)]);
    });
  });
}
