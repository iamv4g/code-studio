import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/find/browser/find_state.dart';
import 'package:test/test.dart';

/// Upstream tests it only with the find model.
void main() {
  late FindReplaceState state;
  late List<FindReplaceStateChangedEvent> events;
  setUp(() {
    state = FindReplaceState();
    addTearDown(state.dispose);
    events = [];
    state.onDidChange.listen(events.add);
  });

  /// The parts of the only event since the last call, or null if there was none.
  Set<FindStatePart>? told() {
    if (events.isEmpty) return null;
    final event = events.single;
    events.clear();
    return event.parts;
  }

  test('counts as many matches as upstream', () {
    // MATCHES_LIMIT in findModel.ts
    expect(kMatchesLimit, 19999);
  });

  test('begins with nothing', () {
    expect(
      [
        ...[state.searchString, state.replaceString, state.isRevealed],
        ...[state.isReplaceRevealed, state.isRegex, state.wholeWord],
        ...[state.matchCase, state.preserveCase, state.searchScope],
        ...[state.matchesPosition, state.matchesCount, state.currentMatch],
      ],
      ['', '', false, false, false, false, false, false, <Range>[], 0, 0, null],
    );
  });

  test('tells once of all that changed', () {
    state.change(
      searchString: 'a',
      replaceString: 'b',
      isRevealed: true,
      isReplaceRevealed: true,
      isRegex: true,
      wholeWord: true,
      matchCase: true,
      preserveCase: true,
      searchScope: const [Range(1, 1, 2, 1)],
      loop: false,
      moveCursor: true,
    );
    final event = events.single;
    expect((event.moveCursor, event.updateHistory), (true, true));
    expect(told(), {
      ...[FindStatePart.searchString, FindStatePart.replaceString],
      ...[FindStatePart.isRevealed, FindStatePart.isReplaceRevealed],
      ...[FindStatePart.isRegex, FindStatePart.wholeWord],
      ...[FindStatePart.matchCase, FindStatePart.preserveCase],
      ...[FindStatePart.searchScope, FindStatePart.loop],
    });
    expect(
      [
        ...[state.searchString, state.replaceString, state.isRevealed],
        ...[state.isReplaceRevealed, state.isRegex, state.wholeWord],
        ...[state.matchCase, state.preserveCase, state.searchScope],
        ...[state.actualIsRegex, state.actualWholeWord],
        ...[state.actualMatchCase, state.actualPreserveCase],
      ],
      [
        ...['a', 'b', true, true, true, true, true, true],
        const [Range(1, 1, 2, 1)],
        ...[true, true, true, true],
      ],
    );

    state.change(
      searchString: 'a',
      replaceString: 'b',
      isRevealed: true,
      isReplaceRevealed: true,
      isRegex: true,
      wholeWord: true,
      matchCase: true,
      preserveCase: true,
      loop: false,
      moveCursor: false,
    );
    expect(told(), isNull);
  });

  test('each part changes alone and leaves the others', () {
    state.change(
      searchString: 'a',
      replaceString: 'b',
      isRegex: true,
      matchCase: true,
      moveCursor: false,
    );
    told();
    state.change(replaceString: '', moveCursor: false, updateHistory: false);
    expect(
      (events.single.moveCursor, events.single.updateHistory),
      (false, false),
    );
    expect(events.single.has(.replaceString), true);
    expect(events.single.has(.searchString), false);
    expect(told(), {FindStatePart.replaceString});
    state.change(isRegex: false, moveCursor: false);
    expect(told(), {FindStatePart.isRegex});
    expect(
      (state.searchString, state.replaceString, state.matchCase),
      ('a', '', true),
    );
  });

  test('an override counts until the next change', () {
    state.change(wholeWord: true, moveCursor: false);
    told();
    state.change(
      isRegexOverride: true,
      wholeWordOverride: false,
      matchCaseOverride: true,
      preserveCaseOverride: false,
      moveCursor: false,
    );
    expect(told(), {
      ...[FindStatePart.isRegex, FindStatePart.wholeWord],
      FindStatePart.matchCase,
    });
    expect(
      (state.isRegex, state.wholeWord, state.matchCase, state.preserveCase),
      (true, false, true, false),
    );
    expect(
      (state.actualIsRegex, state.actualWholeWord, state.actualMatchCase),
      (false, true, false),
    );
    state.change(preserveCaseOverride: true, moveCursor: false);
    expect((state.preserveCase, state.actualPreserveCase), (true, false));
    expect(told(), {
      ...[FindStatePart.isRegex, FindStatePart.wholeWord],
      ...[FindStatePart.matchCase, FindStatePart.preserveCase],
    });
    state.change(moveCursor: false);
    expect(told(), {FindStatePart.preserveCase});
  });

  test('a scope takes the place of another', () {
    const first = [Range(1, 1, 2, 1)];
    const second = [Range(3, 1, 4, 1)];
    state.change(searchScope: const [], moveCursor: false);
    expect(told(), isNull);
    // The last one also after the text has moved.
    for (final scope in [first, second, second, const <Range>[]]) {
      state.change(searchScope: scope, moveCursor: false);
      expect(told(), {FindStatePart.searchScope});
      expect(state.searchScope, scope);
    }
  });

  test('what came of a search', () {
    const match = Range(1, 1, 1, 2);
    state.changeMatchInfo(
      matchesPosition: 2,
      matchesCount: 3,
      currentMatch: match,
    );
    expect(
      (events.single.moveCursor, events.single.updateHistory),
      (false, false),
    );
    expect(told(), {
      ...[FindStatePart.matchesPosition, FindStatePart.matchesCount],
      FindStatePart.currentMatch,
    });
    state.changeMatchInfo(matchesPosition: 2, matchesCount: 3);
    expect(told(), isNull);
    expect(state.currentMatch, match);
    state.changeMatchInfo(
      matchesPosition: 2,
      matchesCount: 3,
      currentMatch: match,
    );
    expect(told(), isNull);
    state.changeMatchInfo(matchesPosition: 5, matchesCount: 3);
    expect(told(), {FindStatePart.matchesPosition});
    expect((state.matchesPosition, state.matchesCount), (3, 3));
    state.changeMatchInfo(matchesPosition: 3, matchesCount: 0);
    expect((state.matchesPosition, state.matchesCount), (0, 0));
  });

  test('knows where one can go', () {
    (bool, bool) ways(int position, int count) {
      state.changeMatchInfo(matchesPosition: position, matchesCount: count);
      return (state.canNavigateBack, state.canNavigateForward);
    }

    expect(ways(1, 1), (true, true));
    state.change(loop: false, moveCursor: false);
    expect(ways(1, 1), (false, false));
    expect(ways(1, 3), (false, true));
    expect(ways(2, 3), (true, true));
    expect(ways(3, 3), (true, false));
    expect(ways(0, 3), (true, true));
    expect(ways(1, kMatchesLimit - 1), (false, true));
    expect(ways(1, kMatchesLimit), (true, true));
    expect(ways(kMatchesLimit, kMatchesLimit), (true, true));
  });
}
