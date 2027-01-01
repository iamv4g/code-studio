import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/find/browser/find_model.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/timers.dart';
import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';

/// What upstream does not test, and what it does in another way.
class _Notifications() implements INotificationService {
  int warnings = 0;

  @override
  void warnWithChoices(Object message, Object choices) => warnings++;

  @override
  void warn(String message) => fail(message);

  @override
  void error(Object error) => fail('$error');
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  (CodeEditor, FindReplaceState, FindModel) create(
    String text,
    String searchString, {
    String replaceString = '',
    bool isRegex = false,
    List<Range> scope = const [],
    int linesInView = 10,
    EditorServices? services,
  }) {
    final editor = createWholeEditor(
      text,
      linesInView: linesInView,
      services: services,
    );
    final state = FindReplaceState()
      ..change(
        searchString: searchString,
        replaceString: replaceString,
        isRegex: isRegex,
        searchScope: scope,
        moveCursor: false,
      );
    addTearDown(state.dispose);
    final model = FindModel(editor, state);
    addTearDown(model.dispose);
    return (editor, state, model);
  }

  List<Range> marked(CodeEditor editor, [String part = 'find-match']) => [
    for (final it in editor.text.getAllDecorations())
      if (it.options.description == part) it.range,
  ];

  test('marks nothing any more when it ends while it replaces', () {
    final (editor, _, model) = create('a a', 'a', replaceString: 'aa');
    expect(marked(editor), hasLength(2));
    editor.onDidChangeContent.listen((_) => model.dispose());
    model.replaceAll();
    expect(editor.text.getValue(), 'aa aa');
    expect(marked(editor), isEmpty);
  });

  test('goes to a match and shows it', () {
    final (editor, state, model) = create('a\n' * 100, 'a');
    final revealed = RevealedRanges(editor);
    model.moveToMatch(80);
    expect(editor.selection, const Selection(81, 1, 81, 2));
    expect(state.matchesPosition, 81);
    expect(state.currentMatch, const Range(81, 1, 81, 2));
    expect(revealed.ranges, [
      (
        const Range(81, 1, 81, 2),
        VerticalRevealType.centerIfOutsideViewport,
        ScrollType.smooth,
        horizontally: true,
      ),
    ]);
    model.moveToMatch(100);
    model.moveToMatch(-1);
    expect(state.matchesPosition, 81);
  });

  test('does not move the cursor if the option says so', () {
    final (editor, state, model) = create('b a', 'x');
    editor.updateOptions(
      EditorOptions(find: const EditorFindOptions(cursorMoveOnType: false)),
    );
    state.change(searchString: 'a', moveCursor: true);
    expect(editor.selection, const Selection(1, 1, 1, 1));
    expect(state.matchesCount, 1);
    model.moveToNextMatch();
    expect(editor.selection, const Selection(1, 3, 1, 4));
  });

  test('searches again a moment after an edit', () {
    withTime((elapse) {
      final (editor, state, model) = create('a b', 'a');
      editor.type('a');
      elapse(60);
      editor.type('a');
      elapse(60);
      expect(state.matchesCount, 1);
      elapse(40);
      expect(state.matchesCount, 3);
      // Nothing waits any more.
      state.onDidChange.listen((_) => fail('It searched again'));
      elapse(1000);
      model.dispose();
    });
  });

  test('a move right after an edit goes to a match', () {
    withTime((elapse) {
      final (editor, state, model) = create('ab ab ab', 'ab');
      editor
        ..position = const Position(1, 3)
        ..edit([const .new(range: Range(1, 4, 1, 5), text: 'x')]);
      model.moveToNextMatch();
      expect(editor.selection, const Selection(1, 7, 1, 9));
      expect(state.matchesPosition, 2);
      editor.edit([const .new(range: Range(1, 1, 1, 1), text: 'ab ')]);
      model.moveToPrevMatch();
      expect(state.matchesCount, 3);
      model.dispose();
    });
  });

  test('replaces and selects what is there after an edit', () {
    withTime((elapse) {
      final (editor, _, model) = create('b', 'a', replaceString: 'x');
      editor.type('a');
      model.replaceAll();
      expect(editor.text.getValue(), 'xb');
      editor.text.setValue('a a');
      model.selectAllMatches();
      expect(editor.selections, const [
        Selection(1, 1, 1, 2),
        Selection(1, 3, 1, 4),
      ]);
      editor.text.setValue('a');
      model
        ..replace()
        ..replace();
      expect(editor.text.getValue(), 'x');
      model.dispose();
    });
  });

  test('goes on behind a replacement of more lines', () {
    final (editor, _, model) = create(
      'a a',
      'a',
      replaceString: r'\na',
      isRegex: true,
    );
    model
      ..moveToNextMatch()
      ..replace();
    expect(editor.text.getValue(), '\na a');
    expect(editor.selection, const Selection(2, 3, 2, 4));
  });

  test('a replacement is one step to undo and stays with one cursor', () {
    final (editor, state, model) = create('a a', 'a', replaceString: 'bb');
    editor.selections = const [Selection(1, 3, 1, 4), Selection(1, 2, 1, 2)];
    model.replaceAll();
    expect(editor.text.getValue(), 'bb bb');
    expect(editor.selections, hasLength(1));
    expect(state.matchesCount, 0);
    editor.text.undo();
    expect(editor.text.getValue(), 'a a');
    editor
      ..selection = const Selection(1, 1, 1, 2)
      ..type('a');
    model.replaceAll();
    editor.text.undo();
    expect(editor.text.getValue(), 'a a');
  });

  test('replaces in each scope', () {
    final (editor, _, model) = create(
      'a a a\na\na',
      'a',
      replaceString: 'x',
      scope: const [Range(3, 1, 3, 2), Range(1, 2, 1, 4)],
    );
    model
      ..moveToNextMatch()
      ..replace();
    expect(editor.text.getValue(), 'a x a\na\na');
    expect(editor.selection, const Selection(3, 1, 3, 2));
    model.replace();
    expect(editor.text.getValue(), 'a x a\na\nx');
  });

  test('replaces what is marked at the start of a scope', () {
    // In the whole line the word does not begin there.
    final (editor, state, model) = create(
      'xfoo',
      '^foo',
      replaceString: 'y',
      isRegex: true,
      scope: const [Range(1, 2, 1, 5)],
    );
    expect(state.matchesCount, 1);
    model
      ..moveToNextMatch()
      ..replace();
    expect(editor.text.getValue(), 'xy');
  });

  test('a scope takes the place of another', () {
    final (editor, state, _) = create(
      'a\na\na',
      'a',
      scope: const [Range(1, 1, 1, 2)],
    );
    expect(marked(editor), const [Range(1, 1, 1, 2)]);
    state.change(searchScope: const [Range(2, 1, 3, 2)], moveCursor: false);
    expect(marked(editor), const [Range(2, 1, 2, 2), Range(3, 1, 3, 2)]);
  });

  test('a scope of lines keeps an empty last line', () {
    final (editor, state, _) = create(
      'a\na\n\na',
      'a',
      // It ends with line 3.
      scope: const [Range(1, 1, 4, 1)],
    );
    expect(marked(editor, 'find-scope'), const [Range(1, 1, 3, 1)]);
    state
      ..change(matchCase: true, moveCursor: false)
      ..change(matchCase: false, moveCursor: false);
    expect(marked(editor, 'find-scope'), const [Range(1, 1, 3, 1)]);
  });

  test('a scope within another does not count', () {
    final (editor, state, _) = create(
      'a a\na',
      'a',
      scope: const [
        ...[Range(1, 1, 1, 2), Range(1, 1, 2, 2), Range(1, 4, 1, 4)],
        Range(1, 1, 2, 2),
      ],
    );
    expect(marked(editor, 'find-scope'), const [Range(1, 1, 2, 2)]);
    expect(state.matchesCount, 3);
  });

  test('the match that is selected counts, not the one before it', () {
    final (editor, state, model) = create('aaa', 'a');
    model
      ..moveToNextMatch()
      ..moveToNextMatch();
    expect(state.matchesPosition, 2);
    state.change(matchCase: true, moveCursor: false);
    expect(editor.selection, const Selection(1, 2, 1, 3));
    expect(state.matchesPosition, 2);
  });

  test('selects all with the first cursor where it was', () {
    final (editor, _, model) = create('a a a', 'a');
    editor.selection = const Selection(1, 4, 1, 3);
    model.selectAllMatches();
    expect(editor.selections, const [
      ...[Selection(1, 4, 1, 3), Selection(1, 1, 1, 2)],
      Selection(1, 5, 1, 6),
    ]);
    editor.selection = const Selection(1, 2, 1, 2);
    model.selectAllMatches();
    expect(editor.selections.first, const Selection(1, 1, 1, 2));
  });

  test('goes over empty matches at the ends of lines', () {
    final (editor, state, model) = create('b\nb', 'a*', isRegex: true);
    expect(state.matchesCount, 4);
    editor.position = const Position(2, 1);
    model.moveToPrevMatch();
    expect(editor.position, const Position(1, 2));
    model.moveToNextMatch();
    expect(editor.position, const Position(2, 1));
  });

  test(
    'takes an expression with ^ for one match in each line, as upstream',
    () {
      final (editor, state, model) = create('ab\nab', '^|c*', isRegex: true);
      expect(state.matchesCount, 6);
      editor.position = const Position(2, 3);
      model.moveToPrevMatch();
      expect(editor.position, const Position(1, 3));
      model.moveToNextMatch();
      expect(editor.position, const Position(2, 1));
    },
  );

  test('counts the matches before the cursor', () {
    final (editor, state, _) = create('a a a', 'x');
    for (final (column, position) in [(1, 1), (3, 2), (4, 2), (5, 3)]) {
      editor.position = Position(1, column);
      state
        ..change(searchString: 'x', moveCursor: false)
        ..change(searchString: 'a', moveCursor: false);
      expect(state.matchesPosition, position, reason: '$column');
    }
  });

  group('without matches', () {
    for (final (name, searchString) in [
      ('for an empty text', ''),
      ('for a wrong expression', '('),
      ('for what is not there', 'x'),
    ]) {
      test(name, () {
        final (editor, state, model) = create('a', searchString, isRegex: true);
        model
          ..moveToNextMatch()
          ..moveToPrevMatch()
          ..replace()
          ..replaceAll()
          ..selectAllMatches();
        expect(editor.text.getValue(), 'a');
        expect(editor.selections, const [Selection(1, 1, 1, 1)]);
        expect((state.matchesPosition, state.matchesCount), (0, 0));
      });
    }
  });

  group('with more matches than marks', () {
    /// 200 lines with 105 matches each, 21000 in all.
    final text = List.filled(200, 'a ' * 105).join('\n');
    // With the last one that is marked, 19999 = 190 * 105 + 49.
    const last = Selection(191, 97, 191, 98);

    test('goes on behind the marks and around', () {
      final (editor, state, model) = create(text, 'a');
      expect(state.matchesCount, kMatchesLimit);
      model.moveToMatch(kMatchesLimit - 1);
      expect(editor.selection, last);
      model.moveToNextMatch();
      expect(editor.selection, const Selection(191, 99, 191, 100));
      expect(state.matchesPosition, 0);
      model.moveToPrevMatch();
      expect(editor.selection, last);
      model.moveToPrevMatch();
      expect(editor.selection, const Selection(191, 95, 191, 96));
      editor.selection = const Selection(1, 1, 1, 1);
      model.moveToPrevMatch();
      expect(editor.selection, const Selection(200, 209, 200, 210));
      model.moveToPrevMatch();
      expect(editor.selection, const Selection(200, 207, 200, 208));
      model
        ..moveToNextMatch()
        ..moveToNextMatch();
      expect(editor.selection, const Selection(1, 1, 1, 2));
      expect(state.matchesPosition, 1);
    });

    test('goes back over line breaks', () {
      // Upstream takes match 9990 for the last one before the cursor.
      final (editor, _, model) = create('a\n' * 21000, r'a\n', isRegex: true);
      editor.selection = const Selection(20500, 1, 20500, 1);
      model.moveToPrevMatch();
      expect(editor.selection, const Selection(20499, 1, 20500, 1));
      editor.selection = const Selection(1, 1, 1, 1);
      model.moveToPrevMatch();
      expect(editor.selection, const Selection(21000, 1, 21001, 1));
    });

    test('goes back over line breaks from one scope to the one before', () {
      final (editor, _, model) = create(
        '${'a\n' * 20299}${'b\n' * 10}a\na',
        r'a\n',
        isRegex: true,
        scope: const [Range(1, 1, 20100, 2), Range(20300, 1, 20311, 2)],
      );
      editor.selection = const Selection(20305, 1, 20305, 1);
      model.moveToPrevMatch();
      expect(editor.selection, const Selection(20099, 1, 20100, 1));
    });

    test('stays in its scopes', () {
      final (editor, state, model) = create(
        text,
        'a',
        scope: const [
          ...[Range(1, 1, 195, 211), Range(198, 5, 198, 8)],
          Range(200, 1, 200, 4),
        ],
      );
      expect(state.matchesCount, kMatchesLimit);
      editor.selection = const Selection(195, 209, 195, 210);
      final places = <int>[];
      for (var i = 0; i < 5; i++) {
        model.moveToNextMatch();
        final Selection(:startLineNumber, :startColumn) = editor.selection;
        places.add(startLineNumber * 1000 + startColumn);
      }
      expect(places, [198005, 198007, 200001, 200003, 1001]);
      places.clear();
      for (var i = 0; i < 5; i++) {
        model.moveToPrevMatch();
        final Selection(:startLineNumber, :startColumn) = editor.selection;
        places.add(startLineNumber * 1000 + startColumn);
      }
      expect(places, [200003, 200001, 198007, 198005, 195209]);
    });

    test('replaces all of them in the same way', () {
      // Upstream takes the signs of a plain replacement for those of an expression.
      final (editor, state, model) = create(text, 'a', replaceString: r'$&b');
      model.replaceAll();
      expect(editor.text.getValue(), text.replaceAll('a', r'$&b'));
      expect(state.matchesCount, 0);
      editor.text.undo();
      expect(editor.text.getValue(), text);
    });

    test('replaces only whole words', () {
      // Upstream replaces all.
      final (editor, state, model) = create(
        '$text\nab',
        'a',
        replaceString: 'x',
      );
      state.change(wholeWord: true, moveCursor: false);
      model.replaceAll();
      expect(editor.text.getLineContent(201), 'ab');
      expect(editor.text.getLineContent(200), 'x ' * 105);
    });

    test('selects as many as there may be cursors', () {
      final notifications = _Notifications();
      final (editor, _, model) = create(
        text,
        'a',
        services: createTestServices(notifications: notifications),
      );
      editor.selection = const Selection(200, 1, 200, 2);
      model.selectAllMatches();
      expect(editor.selections, hasLength(10000));
      expect(editor.selection, const Selection(200, 1, 200, 2));
      expect(notifications.warnings, 1);
    });
  });

  group('several scopes, or one,', () {
    test('replace the match that is marked, not one that begins before', () {
      final (editor, state, model) = create(
        'a\nb c\nd e f\n',
        r'(\w+)\W+(\w+)',
        replaceString: r'$2-$1',
        isRegex: true,
        scope: const [Range(1, 1, 4, 1)],
      );
      expect(state.matchesCount, 3);
      model
        ..moveToNextMatch()
        ..moveToNextMatch();
      expect(editor.selection, const Selection(2, 3, 3, 2));
      model.replace();
      expect(editor.text.getValue(), 'a\nb d-c e f\n');
    });

    test('are one where they share a line', () {
      final (editor, state, model) = create(
        'aa\nbb\ncccc\ndd\nee',
        'bb\ncccc\ndd',
        replaceString: 'x',
        scope: const [Range(2, 1, 3, 2), Range(3, 3, 4, 3)],
      );
      expect(state.matchesCount, 1);
      expect(marked(editor, 'find-scope'), const [Range(2, 1, 4, 3)]);
      model
        ..moveToNextMatch()
        ..replace();
      expect(editor.text.getValue(), 'aa\nx\nee');
    });
  });

  test('a whole word is not one from the cursor on', () {
    // Upstream takes the `ab` of `xab`.
    final (editor, state, model) = create('xab ab', 'ab', replaceString: 'X');
    state.change(wholeWord: true, moveCursor: false);
    editor.position = const Position(1, 2);
    model
      ..replace()
      ..replace();
    expect(editor.text.getValue(), 'xab X');
  });

  group('who hears of another text before the search', () {
    test('can go to a match of it when all was replaced', () {
      final editor = createWholeEditor('a a');
      final state = FindReplaceState()
        ..change(searchString: 'a', moveCursor: false);
      late final FindModel model;
      editor.onDidChangeContent.listen((_) => model.moveToNextMatch());
      model = FindModel(editor, state);
      addTearDown(model.dispose);
      addTearDown(state.dispose);
      editor.text.setValue('b a a a');
      expect(state.matchesCount, 3);
      expect(editor.selection, const Selection(1, 3, 1, 4));
    });

    test('can go to a match of it when the editor shows another one', () {
      final (editor, state, model) = create('a a', 'a');
      editor.onDidChangeText.listen((_) => model.moveToNextMatch());
      editor.setText(editor.services.createText('b a a a'));
      expect(state.matchesCount, 3);
      expect(editor.selection, const Selection(1, 3, 1, 4));
    });
  });

  test('a text that takes long is searched when the user stops typing', () {
    // More than 50 MB.
    final text = '${'a' * (1 << 20)}\n' * 51;
    withTime((elapse) {
      final (editor, state, model) = create(
        '${text}b x\nb x\nb',
        '',
        linesInView: 1,
      );
      expect(editor.text.isTooLargeForSyncing, true);
      state.change(
        searchString: 'b',
        searchScope: const [Range(53, 1, 54, 2)],
        moveCursor: true,
      );
      elapse(200);
      state.change(wholeWord: true, moveCursor: false);
      elapse(200);
      expect(state.matchesCount, 0);
      elapse(40);
      // The scope and the move of the first change are not lost.
      expect(state.matchesCount, 2);
      expect(editor.selection, const Selection(53, 1, 53, 2));

      state.change(searchString: 'x', moveCursor: false);
      model.moveToNextMatch();
      expect(editor.selection, const Selection(53, 3, 53, 4));
      state.change(matchCase: true, moveCursor: false);
      elapse(240);
      state.change(searchString: 'b', moveCursor: false);
      elapse(240);
      expect(state.matchesCount, 2);
      // It has not moved the cursor.
      expect(editor.selection, const Selection(53, 3, 53, 4));
      state.change(searchString: 'x', moveCursor: false);
      elapse(240);
      state.change(searchString: 'b', moveCursor: false);
      model.dispose();
      elapse(1000);
      expect(state.matchesCount, 1);
      expect(editor.selection, const Selection(53, 3, 53, 4));

      // Nor is a scope lost for the next model, as with Find once more.
      state.change(searchScope: const [Range(52, 1, 53, 2)], moveCursor: true);
      final late = FindModel(editor, state);
      state.change(searchScope: const [Range(52, 1, 52, 2)], moveCursor: true);
      expect(late.scopes, isNull);
      late.dispose();
      final next = FindModel(editor, state, scopes: late.scopes);
      expect(state.matchesCount, 1);
      expect(next.scopes, [const Range(52, 1, 52, 2)]);
      next.dispose();
    });
  });

  test('leaves nothing when it ends in the middle of a search', () {
    for (final asksBefore in [false, true]) {
      final editor = createWholeEditor('a');
      final state = FindReplaceState();
      addTearDown(state.dispose);
      late final FindModel model;
      // Who hears that the scope went with the text may close the box.
      state.onDidChange.listen((event) {
        if (event.has(.searchScope) && state.searchScope.isEmpty) {
          model.dispose();
        }
      });
      state.change(
        searchString: 'a',
        searchScope: const [Range(1, 1, 1, 2)],
        moveCursor: false,
      );
      // One who hears of the text before the model does.
      if (asksBefore) {
        editor.onDidChangeContent.listen((_) => model.searchNow());
      }
      model = FindModel(editor, state);
      editor.text.setValue('a a');
      model.searchNow();
      expect(marked(editor), isEmpty);
      expect(state.matchesCount, 1);
    }
  });

  test('can hear of another search while no text is open', () {
    final (editor, state, _) = create('a', 'a');
    editor.setText(null);
    state.change(searchString: 'b', moveCursor: true);
    expect(state.matchesCount, 1);
  });

  test('does nothing after its end', () {
    withTime((elapse) {
      final (editor, state, model) = create('a', 'a');
      editor.type('a');
      model.dispose();
      elapse(1000);
      state.change(searchString: 'b', moveCursor: true);
      expect(marked(editor), isEmpty);
      expect(state.matchesCount, 1);
    });
  });
}
