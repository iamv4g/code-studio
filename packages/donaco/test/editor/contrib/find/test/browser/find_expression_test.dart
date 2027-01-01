// What the user sees while an expression takes long. Upstream's window stands still then.
import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/find/browser/find_model.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';

class _Search(final ExpressionSearch search) implements IRunningSearch {
  final _result = Completer<FoundPlaces?>();
  bool isStopped = false;

  void finish() => _result.complete(search.run());
  void breakOff() => _result.complete(null);

  @override
  Future<FoundPlaces?> get result => _result.future;

  @override
  void stop() => isStopped = true;
}

class _Searcher() implements IExpressionSearcher {
  final List<_Search> searches = [];

  @override
  IRunningSearch start(ExpressionSearch search) {
    final running = _Search(search);
    searches.add(running);
    return running;
  }

  int get runningCount =>
      searches.where((it) => !it.isStopped && !it._result.isCompleted).length;
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  final heard = <String>[];
  late _Searcher searcher;
  late CodeEditor editor;
  late FindController find;
  late FindBox box;
  setUp(() {
    heard.clear();
    searcher = _Searcher();
    // Only what is said here goes away from the editor, on a slow machine too.
    final usual = FindModel.maxTimeInEditor;
    FindModel.maxTimeInEditor = const Duration(hours: 1);
    addTearDown(() => FindModel.maxTimeInEditor = usual);
  });

  /// Without a bound, but these texts are short enough to find something.
  const foo = '(f|f)*oo';

  void run(
    void Function(FakeAsync time) body, {
    String text = 'x\nfoo\nfoo\nfoo',
    EditorFindOptions options = const EditorFindOptions(
      seedSearchStringFromSelection: .never,
    ),
  }) => fakeAsync((time) {
    searcher = _Searcher();
    editor = createWholeEditor(
      text,
      services: createTestServices(
        announce: heard.add,
        expressionSearcher: searcher,
      ),
      options: EditorOptions(find: options, multiCursorLimit: 30000),
    );
    FindCommands.findAndReplace.execute(editor, null, 'test');
    find = FindController.of(editor)!;
    box = find.box!..press(.regex);
    body(time);
    // Nothing stays when the box is closed.
    final isKnown = find.state.status == .done;
    find.close();
    if (!isKnown) expect(find.state.matchesCount, 0);
    expect(searcher.runningCount, 0);
    expect(find.state.status, FindStatus.done);
    time.flushMicrotasks();
    editor.dispose();
    time.elapse(const Duration(seconds: 1));
    expect(time.pendingTimers, isEmpty);
  });

  void finish(FakeAsync time) {
    searcher.searches.last.finish();
    time.flushMicrotasks();
  }

  int marks() => editor.text
      .getAllDecorations()
      .where((it) => it.options.description.contains('find-match'))
      .length;

  const quiet = Duration(milliseconds: 100);

  test('an expression with a bound is looked for at once', () {
    run((_) {
      box.type(.find, 'fo+');
      expect((box.count, searcher.searches.length), ('1 of 3', 0));
    });
  });

  test('says that it searches, but not if it is done soon', () {
    run((time) {
      box.type(.find, 'x');
      time.flushMicrotasks();
      heard.clear();
      expect((box.count, marks()), ('1 of 1', 1));
      box.type(.find, foo);
      final ExpressionSearch(:params, :scopes) =
          searcher.searches.single.search;
      expect((params.searchString, params.isRegex), (foo, true));
      expect(scopes, [(0, 13)]);
      // The old ones, so that nothing flickers.
      expect((box.count, marks()), ('1 of 1', 1));
      finish(time);
      expect((box.count, marks()), ('1 of 3', 3));
      expect(editor.selection, const Selection(2, 1, 2, 4));
      expect(heard, ["foo, 1 of 3 found for '$foo', at 2:1"]);

      box.type(.find, '${foo}o?');
      time.elapse(quiet);
      expect((box.count, marks()), ('Searching...', 0));
      expect((box.fault, box.hasNoResults), (null, false));
      expect(heard.last, 'Searching...');
      expect(box.isEnabled(.next) && box.isEnabled(.previous), isTrue);
      expect(box.isEnabled(.replace) || box.isEnabled(.replaceAll), isFalse);
      finish(time);
      expect((box.count, marks()), ('1 of 3', 3));
      expect(box.isEnabled(.replace) && box.isEnabled(.replaceAll), isTrue);
      expect(searcher.searches, hasLength(2));
    });
  });

  test('another letter, an edit or another text ends it', () {
    run((time) {
      box.type(.find, foo);
      box.type(.find, '$foo|x');
      expect([for (final it in searcher.searches) it.isStopped], [true, false]);
      // What the first one finds yet does not count.
      searcher.searches.first.finish();
      time.flushMicrotasks();
      expect(find.state.matchesCount, 0);

      editor.type('y');
      expect(searcher.runningCount, 0);
      time.elapse(quiet);
      expect(searcher.runningCount, 1);
      expect(searcher.searches.last.search.text, startsWith('yx\n'));

      box.press(.regex);
      expect((searcher.runningCount, box.count), (0, 'No results'));
      box.press(.regex);
      expect(searcher.runningCount, 1);
      final other = editor.services.createText('foo');
      addTearDown(other.dispose);
      editor.setText(other);
      expect(searcher.searches.last.search.text, 'foo');
      expect(searcher.runningCount, 1);
      finish(time);
      expect(box.count, '1 of 1');
    });
  });

  test('gives up after ten seconds', () {
    run((time) {
      box.type(.find, foo);
      time.elapse(const Duration(milliseconds: 9999));
      expect(box.count, 'Searching...');
      heard.clear();
      time.elapse(const Duration(milliseconds: 1));
      expect(searcher.runningCount, 0);
      const message = 'This expression takes too long.';
      expect((box.count, box.fault, marks()), ('', message, 0));
      expect(heard, ['Error: $message']);
      for (final button in [
        FindBoxButton.next,
        FindBoxButton.previous,
        FindBoxButton.replace,
        FindBoxButton.replaceAll,
      ]) {
        expect(box.isEnabled(button), isFalse);
      }

      // Who asks for a match hears it again.
      heard.clear();
      FindCommands.nextMatch.execute(editor, null, 'test');
      find
        ..replace()
        ..replaceAll()
        ..selectAllMatches();
      expect(heard, [message]);
      expect(editor.text.getValue(), 'x\nfoo\nfoo\nfoo');
      // Nor does it begin again with each letter in the text.
      editor.type('y');
      time.elapse(const Duration(seconds: 1));
      expect(searcher.searches, hasLength(1));
      expect(box.fault, message);

      // The key Enter in the field
      box.searchForDraft();
      FindCommands.nextMatch.execute(editor, null, 'test');
      expect(searcher.runningCount, 1);
      finish(time);
      expect((box.fault, box.count), (null, '1 of 3'));
      expect(editor.selection, const Selection(2, 1, 2, 4));
    });
  });

  test('a search that breaks off is one that takes too long', () {
    run((time) {
      box.type(.find, foo);
      searcher.searches.single.breakOff();
      time.flushMicrotasks();
      expect(box.fault, 'This expression takes too long.');
      box.type(.find, 'foo');
      expect((box.fault, box.count), (null, '1 of 3'));
    });
  });

  group('A move meanwhile', () {
    void move({bool isNext = true}) =>
        (isNext ? FindCommands.nextMatch : FindCommands.previousMatch).execute(
          editor,
          null,
          'test',
        );

    test('is done when the matches are known, the last one only', () {
      run((time) {
        box.type(.find, foo);
        move();
        move(isNext: false);
        move();
        expect((searcher.searches.length, heard.length), (1, 0));
        finish(time);
        // To the first one with the letter, and on with the key.
        expect(editor.selection, const Selection(3, 1, 3, 4));
        expect(box.count, '2 of 3');

        editor.type('foo');
        // It does not wait for the end of the edit.
        move(isNext: false);
        expect(searcher.runningCount, 1);
        finish(time);
        expect(editor.selection, const Selection(3, 1, 3, 4));
        find.moveToMatch(0);
        expect(editor.selection, const Selection(2, 1, 2, 4));
      });
    });

    test('goes to a match by its number', () {
      run((time) {
        box.type(.find, foo);
        find.moveToMatch(2);
        finish(time);
        expect(editor.selection, const Selection(4, 1, 4, 4));
      });
    });

    test('is forgotten if the user goes elsewhere', () {
      run((time) {
        box.type(.find, foo);
        move();
        editor.position = const Position(4, 2);
        finish(time);
        expect(editor.selection, const Selection(4, 2, 4, 2));
        expect(box.count, '3 of 3');
      }, text: 'x\nfoo\nfoo\nfoo');
      run((time) {
        editor.viewModel.hasWidgetFocus = true;
        box.type(.find, foo);
        move();
        editor.viewModel.hasWidgetFocus = false;
        finish(time);
        expect(editor.selection, const Selection(1, 1, 1, 1));
      });
    });

    test('closes the box if the option says so', () {
      run(
        (time) {
          box.focusedField = .find;
          box.type(.find, foo);
          move();
          expect(find.box, isNotNull);
          finish(time);
          expect(find.box, isNull);
          expect(editor.selection, const Selection(3, 1, 3, 4));
        },
        options: const EditorFindOptions(
          seedSearchStringFromSelection: .never,
          closeOnResult: true,
        ),
      );
    });
  });

  group('Behind the marks', () {
    final text = List.filled(20001, 'foo').join('\n');
    void search(FakeAsync time) {
      box.type(.find, '(f|f)+(oo)');
      finish(time);
      expect(box.count, '1 of 19999+');
    }

    test('it knows all places', () {
      run(text: text, (time) {
        search(time);
        editor.position = const Position(19999, 2);
        find.moveToNextMatch();
        expect(editor.selection, const Selection(20000, 1, 20000, 4));
        find.moveToNextMatch();
        find.moveToNextMatch();
        expect(editor.selection, const Selection(1, 1, 1, 4));
        find.moveToPrevMatch();
        expect(editor.selection, const Selection(20001, 1, 20001, 4));
        find.moveToPrevMatch();
        expect(editor.selection, const Selection(20000, 1, 20000, 4));
        editor.position = const Position(20000, 2);
        find.moveToPrevMatch();
        expect(editor.selection, const Selection(19999, 1, 19999, 4));
        find.selectAllMatches();
        expect(editor.selections, hasLength(20001));
        expect(editor.selection, const Selection(19999, 1, 19999, 4));
        expect(searcher.searches, hasLength(1));
      });
    });

    test('it replaces all without another search', () {
      run(text: text, (time) {
        search(time);
        box.type(.replace, 'bar');
        find.replaceAll();
        // That is the one after it.
        expect(searcher.searches, hasLength(2));
        expect(editor.text.getValue(), text.replaceAll('foo', 'bar'));
        finish(time);
        expect(box.count, 'No results');
        editor.text.undo();
        expect(editor.text.getValue(), text);
      });
    });
  });

  group('Replacing', () {
    test('one asks for its groups', () {
      run((time) {
        box.type(.find, '(f|f)+(oo)');
        finish(time);
        box.type(.replace, r'$2$1');
        find.replace();
        expect((marks(), box.count), (3, '1 of 3'));
        time.elapse(quiet);
        expect((marks(), box.count), (3, 'Searching...'));
        expect(box.isEnabled(.replace), isFalse);
        finish(time);
        expect(editor.text.getValue(), 'x\noof\nfoo\nfoo');
        finish(time);
        expect(editor.selection, const Selection(3, 1, 3, 4));
        expect(box.count, '1 of 2');

        // Without groups it is done at once, and first it goes to a match.
        box.type(.replace, 'bar');
        editor.position = const Position(1, 1);
        final count = searcher.searches.length;
        find.replace();
        expect(editor.selection, const Selection(3, 1, 3, 4));
        expect(searcher.searches, hasLength(count));
        find.replace();
        expect(editor.text.getValue(), 'x\noof\nbar\nfoo');
      });
    });

    test('one is forgotten if the user goes elsewhere', () {
      run((time) {
        box.type(.find, '(f|f)+(oo)');
        finish(time);
        box.type(.replace, r'$2');
        find.replace();
        time.elapse(quiet);
        editor.position = const Position(1, 1);
        finish(time);
        expect(editor.text.getValue(), 'x\nfoo\nfoo\nfoo');
        expect(find.state.status, FindStatus.done);
      });
    });

    test('all is one step to undo', () {
      run((time) {
        box.type(.find, '(f|f)+(oo)');
        finish(time);
        box.type(.replace, r'$2$1');
        box.press(.preserveCase);
        find.replaceAll();
        time.elapse(quiet);
        expect(marks(), 3);
        expect(editor.text.getValue(), 'x\nfoo\nfoo\nfoo');
        // A move does not end it.
        editor.position = const Position(1, 1);
        finish(time);
        expect(editor.text.getValue(), 'x\noof\noof\noof');
        editor.text.undo();
        expect(editor.text.getValue(), 'x\nfoo\nfoo\nfoo');
      });
    });

    test('all changes nothing if it takes too long or if the text changes', () {
      run((time) {
        box.type(.find, '(f|f)+(oo)');
        finish(time);
        box.type(.replace, r'$2$1');
        find.replaceAll();
        editor.type('y');
        searcher.searches.last.finish();
        time.elapse(quiet);
        expect(editor.text.getValue(), 'x\ny\nfoo\nfoo');
        finish(time);
        expect(box.count, '? of 2');

        find.replaceAll();
        time.elapse(const Duration(seconds: 10));
        expect(editor.text.getValue(), 'x\ny\nfoo\nfoo');
        expect(box.fault, 'This expression takes too long.');
        expect(marks(), 0);
      });
    });
  });

  test('does not try again in the editor after each edit', () {
    run(text: 'b' * 1800, (time) {
      void cutTo(int length) {
        editor.text.applyEdits([
          .new(
            range: .new(1, length + 1, 1, editor.text.getLineMaxColumn(1)),
            text: '',
          ),
        ]);
        time.elapse(quiet);
      }

      box.type(.find, 'b.*x');
      finish(time);
      expect(searcher.searches, hasLength(1));
      // It would be quick enough now.
      cutTo(1300);
      expect(searcher.searches, hasLength(2));
      finish(time);
      // Half of the first one.
      cutTo(900);
      expect((searcher.searches.length, box.count), (2, 'No results'));
      // Nor is it remembered for another expression.
      editor.type('b' * 300);
      time.elapse(quiet);
      expect(searcher.searches, hasLength(2));
      editor.type('b' * 800);
      time.elapse(quiet);
      expect(searcher.searches, hasLength(3));
      box.type(.find, 'b+');
      expect((searcher.searches.length, box.count), (3, '1 of 1'));
    });
  });

  test('what takes too much time in the editor goes on beside it', () {
    FindModel.maxTimeInEditor = const Duration(microseconds: -1);
    run(text: 'foo\n' * 5000, (time) {
      box.type(.find, 'fo+');
      expect(searcher.runningCount, 1);
      finish(time);
      expect(box.count, '1 of 5000');
    });
  });

  test('ends when the editor is disposed of', () {
    fakeAsync((time) {
      final editor = createWholeEditor(
        'foo',
        services: createTestServices(expressionSearcher: searcher),
      );
      FindCommands.find.execute(editor, null, 'test');
      FindController.of(editor)!.box!
        ..press(.regex)
        ..type(.find, foo);
      time.elapse(quiet);
      expect(searcher.runningCount, 1);
      editor.dispose();
      expect(searcher.runningCount, 0);
      searcher.searches.last.finish();
      time.elapse(const Duration(seconds: 1));
      expect(time.pendingTimers, isEmpty);
    });
  });

  test('without a searcher all is done in the editor, as in VS Code', () {
    fakeAsync((time) {
      final editor = createWholeEditor('x\nfoo\nfoo');
      FindCommands.find.execute(editor, null, 'test');
      final state = FindController.of(editor)!.state;
      final statuses = <FindStatus>{};
      state.onDidChange.listen((_) => statuses.add(state.status));
      final box = FindController.of(editor)!.box!
        ..press(.regex)
        ..type(.find, foo);
      expect(box.count, '1 of 2');
      FindCommands.nextMatch.execute(editor, null, 'test');
      expect(editor.selection, const Selection(3, 1, 3, 4));
      box.type(.replace, r'<$1>');
      FindController.of(editor)!.replaceAll();
      expect(editor.text.getValue(), 'x\n<f>\n<f>');
      time.elapse(const Duration(seconds: 20));
      expect(statuses, {FindStatus.done});
    });
  });

  group('Behind the marks of a search in the editor', () {
    // The last line is too long for one call.
    final text = '${'ab\n' * 20000}${'a' * 5000}b';
    void search() {
      box.type(.find, 'a.*b');
      expect((box.count, searcher.searches.length), ('1 of 19999+', 0));
      editor.position = const Position(20000, 1);
    }

    test('what is near is found at once', () {
      run(text: text, (time) {
        search();
        find.moveToNextMatch();
        expect(editor.selection, const Selection(20000, 1, 20000, 3));
        find.moveToPrevMatch();
        expect(editor.selection, const Selection(19999, 1, 19999, 3));
        expect(searcher.searches, isEmpty);
      });
    });

    test('a move that takes too long goes on beside it', () {
      run(text: text, (time) {
        search();
        editor.position = const Position(20000, 3);
        FindCommands.nextMatch.execute(editor, null, 'test');
        expect(searcher.runningCount, 1);
        time.elapse(quiet);
        // All of them, and one for the ruler.
        expect((marks(), box.count), (20000, 'Searching...'));
        finish(time);
        expect(editor.selection, const Selection(20001, 1, 20001, 5002));
        expect(box.count, '? of 19999+');
        // Now all places are known.
        FindCommands.nextMatch.execute(editor, null, 'test');
        expect(editor.selection, const Selection(1, 1, 1, 3));
        FindCommands.previousMatch.execute(editor, null, 'test');
        expect(editor.selection, const Selection(20001, 1, 20001, 5002));
        expect(searcher.searches, hasLength(1));
      });
      run(text: text, (time) {
        search();
        editor.position = const Position(1, 1);
        find.moveToPrevMatch();
        expect(searcher.runningCount, 1);
        editor.position = const Position(3, 1);
        finish(time);
        expect(editor.selection, const Selection(3, 1, 3, 1));
      });
    });

    test('the jump comes before what is pressed after it', () {
      run(text: '$text\nab\nab', (time) {
        search();
        box.type(.replace, 'x');
        editor.selection = const Selection(20000, 1, 20000, 3);
        find.replace();
        expect(editor.text.getLineContent(20000), 'x');
        // It looks for the next one, which takes too long.
        expect(searcher.runningCount, 1);
        find.replace();
        finish(time);
        expect(editor.text.getLineContent(20001), 'x');
      });
    });

    test('the next match becomes one more selection a moment later', () {
      for (final goesOn in [false, true]) {
        run(text: '$text\nab', (time) {
          search();
          const near = Selection(20000, 1, 20000, 3);
          editor.selection = near;
          MultiCursorCommands.addNextMatch.executeJson(editor);
          expect(searcher.runningCount, 1);
          // Then the user does not wait for it any more.
          if (goesOn) box.type(.replace, 'x');
          finish(time);
          expect(editor.selections, [
            near,
            if (!goesOn) const Selection(20001, 1, 20001, 5002),
          ]);
        });
      }
    });

    test('only the last thing that is pressed is done', () {
      for (final first in <void Function()>[
        () => find.moveToPrevMatch(),
        () => find.replace(),
        () => find.selectAllMatches(),
      ]) {
        run(text: '$text\n${'a' * 5000}b', (time) {
          search();
          box.type(.replace, 'x');
          // Neither before the first mark nor behind the last one it is near.
          editor.selection = const Selection(20001, 1, 20001, 5002);
          var asked = 0;
          final listener = editor.onDidAskForFocus.listen((_) => asked++);
          first();
          expect(searcher.runningCount, 1);
          find.moveToNextMatch();
          finish(time);
          expect(editor.selections, [const Selection(20002, 1, 20002, 5002)]);
          expect(editor.text.getLineLength(20001), 5001);
          expect(asked, 0);
          listener.dispose();
        });
      }
    });

    test('all are replaced and selected, a moment later', () {
      run(text: text, (time) {
        search();
        box.type(.replace, 'x');
        find.replaceAll();
        time.elapse(quiet);
        expect(marks(), 20000);
        expect(editor.text.getValue(), text);
        finish(time);
        expect(editor.text.getValue(), '${'x\n' * 20000}x');
      });
      run(text: text, (time) {
        search();
        box.type(.replace, r'<$&>');
        find.replaceAll();
        finish(time);
        expect(editor.text.getValue(), '${'<ab>\n' * 20000}<${'a' * 5000}b>');
      });
      run(text: text, (time) {
        search();
        find.selectAllMatches();
        expect(editor.selections, hasLength(1));
        finish(time);
        expect(editor.selections, hasLength(20001));
      });
    });

    test('one is replaced a moment later', () {
      run(text: text, (time) {
        search();
        box.type(.replace, 'x');
        editor.position = const Position(20000, 3);
        find.replace();
        finish(time);
        expect(editor.selection, const Selection(20001, 1, 20001, 5002));
        find.replace();
        expect(editor.text.getLineContent(20001), 'x');
      });
    });
  });

  test('what is pressed right after a letter is not lost', () {
    run((time) {
      box.type(.find, foo);
      box.type(.replace, 'bar');
      expect(box.isEnabled(.replaceAll), isTrue);
      box.press(.replaceAll);
      time.elapse(quiet);
      finish(time);
      expect(editor.text.getValue(), 'x\nbar\nbar\nbar');
    });
    run((time) {
      box.type(.find, foo);
      box.type(.replace, 'bar');
      finish(time);
      find.replace();
      find.replace();
      finish(time);
      expect(editor.text.getValue(), 'x\nbar\nbar\nfoo');
      finish(time);
      find.selectAllMatches();
      expect(editor.selection, const Selection(4, 1, 4, 4));
    });
    run((time) {
      box.type(.find, foo);
      find.selectAllMatches();
      finish(time);
      expect(editor.selections, hasLength(3));
    });
    run((time) {
      box.type(.find, foo);
      box.type(.replace, 'bar');
      time.elapse(quiet);
      find
        ..replace()
        ..replaceAll()
        ..selectAllMatches();
      finish(time);
      expect(editor.text.getValue(), 'x\nfoo\nfoo\nfoo');
      expect(editor.selections, hasLength(1));
    });
  });

  test('what waits is forgotten when the user goes on in the box', () {
    for (final goOn in <void Function()>[
      () => box.type(.replace, 'b'),
      () => box.press(.preserveCase),
      () => box.focusedField = .replace,
    ]) {
      for (final wish in [
        () => find.replaceAll(),
        () => find.selectAllMatches(),
      ]) {
        run((time) {
          box
            ..focusedField = .find
            ..type(.replace, 'bar')
            ..type(.find, foo);
          wish();
          time.elapse(const Duration(seconds: 3));
          goOn();
          finish(time);
          expect(editor.text.getValue(), 'x\nfoo\nfoo\nfoo');
          expect(editor.selections, hasLength(1));
          // The jump to the first match is no wish.
          expect(editor.selection, const Selection(2, 1, 2, 4));
        });
      }
    }
  });

  test('nothing is selected after a search that took too long', () {
    run((time) {
      box.type(.find, foo);
      time.elapse(const Duration(seconds: 10));
      var asked = 0;
      final listener = editor.onDidAskForFocus.listen((_) => asked++);
      find.selectAllMatches();
      expect(asked, 0);
      listener.dispose();
      expect(editor.selections, hasLength(1));
    });
  });

  test('a letter ends it at once also in a text that is searched later', () {
    fakeAsync((time) {
      final editor = createWholeEditor(
        'foo\n${'x' * 60 * 1024 * 1024}',
        services: createTestServices(expressionSearcher: searcher),
      );
      expect(editor.text.isTooLargeForSyncing, isTrue);
      FindCommands.find.execute(editor, null, 'test');
      final box = FindController.of(editor)!.box!
        ..press(.regex)
        ..type(.find, foo);
      time.elapse(const Duration(milliseconds: 240));
      expect(searcher.runningCount, 1);
      box.type(.find, '$foo|y');
      expect(searcher.runningCount, 0);
      time.elapse(const Duration(milliseconds: 240));
      expect(searcher.runningCount, 1);
      editor.dispose();
    });
  });

  test('searches only where it should', () {
    run((time) {
      editor.selection = const Selection(2, 1, 3, 4);
      box.press(.inSelection);
      box.type(.find, foo);
      time.elapse(quiet);
      expect(searcher.searches.last.search.scopes, [(2, 9)]);
      finish(time);
      expect(box.count, '1 of 2');
      // The part goes with the text, also while nothing is known.
      box.type(.find, '${foo}o?');
      editor.position = const Position(1, 1);
      editor.type('yy');
      time.elapse(quiet);
      expect(searcher.searches.last.search.scopes, [(4, 11)]);
    });
  });
}
