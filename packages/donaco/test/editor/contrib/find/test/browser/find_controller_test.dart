// Upstream: src/vs/editor/contrib/find/test/browser/findController.test.ts
import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';

class _Clipboard() implements IFindClipboard {
  String text = '';

  @override
  Future<String> read() async => text;

  @override
  Future<void> write(String text) async => this.text = text;
}

/// The controller of an editor and what upstream's subclass for its tests does in place
/// of the box: it knows who has the keyboard.
class _Test(final CodeEditor editor, {bool hasBox = true}) {
  final FindController controller = FindController.of(editor)!;
  bool hasFocus = false;

  FindReplaceState get state => controller.state;

  this {
    if (hasBox) {
      controller.onDidAskForFocus.listen((field) {
        hasFocus = true;
        controller.focusedField = field;
      });
    }
  }

  Future<void> run<T>(EditorCommand<T> command, [Object? arguments]) async =>
      await command.executeJson(editor, arguments).completion;
}

_Test _create(
  String text, {
  EditorFindOptions find = const EditorFindOptions(),
  IFindClipboard? clipboard,
  IFindMemory? memory,
}) => _Test(
  createWholeEditor(
    text,
    services: createTestServices(findClipboard: clipboard, findMemory: memory),
    options: EditorOptions(find: find),
  ),
);

FindChoices _choices({bool matchCase = false, bool wholeWord = false}) => (
  isRegex: false,
  wholeWord: wholeWord,
  matchCase: matchCase,
  preserveCase: false,
);

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  group('FindController', () {
    for (final (name, searchString) in const [
      ('undefined', null),
      ('""', ''),
      ('"explicit"', 'explicit'),
    ]) {
      test('issue #151311: findWithArgs respects searchString $name', () async {
        final it = _create('needle');
        it.editor.selection = const Selection(1, 1, 1, 7);
        for (var i = 0; i < 3; i++) {
          await it.run(FindCommands.findWithArguments, {
            'searchString': ?searchString,
            'isRegex': true,
          });
          expect(it.state.searchString, searchString ?? 'needle');
        }
      });

      test(
        'issue #151311: findWithArgs respects clipboard searchString $name',
        () async {
          final clipboard = _Clipboard();
          final it = _create(
            'needle',
            clipboard: clipboard,
            find: const EditorFindOptions(
              globalFindClipboard: true,
              seedSearchStringFromSelection: .never,
            ),
          );
          for (var i = 0; i < 3; i++) {
            await clipboard.write('clipboard');
            await it.run(FindCommands.findWithArguments, {
              'searchString': ?searchString,
              'isRegex': true,
            });
            expect(it.state.searchString, searchString ?? 'clipboard');
          }
        },
      );
    }

    // Upstream has these three as a comment, and runs them on macOS only.
    group('with the clipboard of the system', () {
      const text = 'ABC\nABC\nXYZ\nABC';
      const find = EditorFindOptions(globalFindClipboard: true);

      test(
        'stores to the global clipboard buffer on start find action',
        () async {
          final clipboard = _Clipboard();
          final it = _create(text, clipboard: clipboard, find: find);
          // I select ABC on the first line
          it.editor.selection = const Selection(1, 1, 1, 4);
          // I hit Ctrl+F to show the Find dialog
          await it.run(FindCommands.find);
          expect(clipboard.text, 'ABC');
          expect(it.state.searchString, 'ABC');
        },
      );

      test('reads from the global clipboard buffer on next find action if buffer exists', () async {
        final clipboard = _Clipboard()..text = 'ABC';
        final it = _create(
          text,
          clipboard: clipboard,
          find: const EditorFindOptions(
            globalFindClipboard: true,
            seedSearchStringFromSelection: .never,
          ),
        );
        await it.run(FindCommands.nextMatch);
        expect(it.state.searchString, 'ABC');
        expect(it.editor.selection, const Selection(1, 1, 1, 4));
      });

      test('writes to the global clipboard buffer when text changes', () {
        final clipboard = _Clipboard();
        final it = _create(text, clipboard: clipboard, find: find);
        it.state.change(searchString: 'ABC', moveCursor: true);
        expect(clipboard.text, 'ABC');
      });
    });

    test('issue #1857: F3, Find Next, acts like "Find Under Cursor"', () async {
      // The cursor is at the very top, of the file, at the first ABC
      final it = _create('ABC\nABC\nXYZ\nABC');
      final _Test(:editor, :state) = it;
      // I hit Ctrl+F to show the Find dialog
      await it.run(FindCommands.find);
      // I type ABC.
      state
        ..change(searchString: 'A', moveCursor: true)
        ..change(searchString: 'AB', moveCursor: true)
        ..change(searchString: 'ABC', moveCursor: true);
      // The first ABC is highlighted.
      expect(editor.selection, const Selection(1, 1, 1, 4));

      // I hit Esc to exit the Find dialog.
      it.controller.close();
      it.hasFocus = false;
      // The cursor is now at end of the first line, with ABC on that line
      // highlighted.
      expect(editor.selection, const Selection(1, 1, 1, 4));

      // I hit delete to remove it and change the text to XYZ.
      editor
        ..pushUndoStop()
        ..edit([const .new(range: Range(1, 1, 1, 4), text: '')])
        ..edit([const .new(range: Range(1, 1, 1, 1), text: 'XYZ')])
        ..pushUndoStop();
      // At this point the text editor looks like this:
      //   XYZ
      //   ABC
      //   XYZ
      //   ABC
      expect(editor.text.getLineContent(1), 'XYZ');
      // The cursor is at end of the first line.
      expect(editor.selection, const Selection(1, 4, 1, 4));

      // I hit F3 to "Find Next" to find the next occurrence of ABC, but
      // instead it searches for XYZ.
      await it.run(FindCommands.nextMatch);
      expect(state.searchString, 'ABC');
      expect(it.hasFocus, false);
    });

    test(
      'issue #3090: F3 does not loop with two matches on a single line',
      () async {
        final it = _create("import nls = require('vs/nls');");
        it.editor.position = const Position(1, 9);
        await it.run(FindCommands.nextMatch);
        expect(it.editor.selection, const Selection(1, 26, 1, 29));
        await it.run(FindCommands.nextMatch);
        expect(it.editor.selection, const Selection(1, 8, 1, 11));
      },
    );

    test('issue #6149: Auto-escape highlighted text for search and replace regex mode', () async {
      final it = _create('var x = (3 * 5)\nvar y = (3 * 5)\nvar z = (3  * 5)');
      it.editor.selection = const Selection(1, 9, 1, 13);
      it.controller.toggleRegex();
      await it.run(FindCommands.find);
      await it.run(FindCommands.nextMatch);
      expect(it.editor.selection, const Selection(2, 9, 2, 13));
      await it.run(FindCommands.nextMatch);
      expect(it.editor.selection, const Selection(1, 9, 1, 13));
    });

    test("issue #41027: Don't replace find input value on replace action if find input is active", () async {
      const testRegexString = 'tes.';
      // Upstream's tests share what the box keeps: the one before has left it on.
      final it = _create(
        'test',
        memory: FindMemory()
          ..choices = (
            isRegex: true,
            wholeWord: false,
            matchCase: false,
            preserveCase: false,
          ),
      );
      it.controller
        ..toggleRegex()
        ..setSearchString(testRegexString);
      await it.controller.start(focus: .find);
      await it.run(FindCommands.nextMatch);
      await it.run(FindCommands.findAndReplace);
      expect(it.state.searchString, 'tes.');
    });

    test('editor.find.closeOnResult: closes find widget when a match is found from explicit navigation', () async {
      final it = _create(
        'ABC\nABC\nXYZ',
        find: const EditorFindOptions(closeOnResult: true),
      );
      await it.run(FindCommands.find);
      expect(it.state.isRevealed, true);
      it.state.change(searchString: 'ABC', moveCursor: true);
      await it.run(FindCommands.nextMatch);
      expect(it.state.isRevealed, false);
    });

    test('editor.find.closeOnResult: keeps find widget open when no match is found', () async {
      final it = _create(
        'ABC\nDEF\nXYZ',
        find: const EditorFindOptions(closeOnResult: true),
      );
      await it.run(FindCommands.find);
      expect(it.state.isRevealed, true);
      it.state.change(searchString: 'NO_MATCH', moveCursor: true);
      await it.run(FindCommands.nextMatch);
      expect(it.state.matchesCount, 0);
      expect(it.state.isRevealed, true);
    });

    test('editor.find.closeOnResult: disabled keeps find widget open after navigation', () async {
      final it = _create('ABC\nABC\nXYZ');
      await it.run(FindCommands.find);
      expect(it.state.isRevealed, true);
      it.state.change(searchString: 'ABC', moveCursor: true);
      await it.run(FindCommands.nextMatch);
      expect(it.state.isRevealed, true);
    });

    test('issue #9043: Clear search scope when find widget is hidden', () {
      final it = _create('var x = (3 * 5)\nvar y = (3 * 5)\nvar z = (3 * 5)');
      it.controller.start();
      expect(it.state.searchScope, isEmpty);
      it.state.change(
        searchScope: const [Range(1, 1, 1, 5)],
        moveCursor: false,
      );
      expect(it.state.searchScope, const [Range(1, 1, 1, 5)]);
      it.controller.close();
      expect(it.state.searchScope, isEmpty);
    });

    test(
      'issue #18111: Regex replace with single space replaces with no space',
      () async {
        final it = _create('HRESULT OnAmbientPropertyChange(DISPID   dispid);');
        await it.run(FindCommands.find);
        it.state.change(
          searchString: r'\b\s{3}\b',
          replaceString: ' ',
          isRegex: true,
          moveCursor: false,
        );
        it.controller.moveToNextMatch();
        expect(it.editor.selections, const [Selection(1, 39, 1, 42)]);
        it.controller.replace();
        expect(
          it.editor.text.getValue(),
          'HRESULT OnAmbientPropertyChange(DISPID dispid);',
        );
      },
    );

    test(
      'issue #24714: Regular expression with ^ in search & replace',
      () async {
        final it = _create('\nline2\nline3');
        await it.run(FindCommands.find);
        it.state.change(
          searchString: '^',
          replaceString: 'x',
          isRegex: true,
          moveCursor: false,
        );
        it.controller.moveToNextMatch();
        expect(it.editor.selections, const [Selection(2, 1, 2, 1)]);
        it.controller.replace();
        expect(it.editor.text.getValue(), '\nxline2\nline3');
      },
    );

    test('issue #38232: Find Next Selection, regex enabled', () async {
      final it = _create('([funny]\n\n([funny]');
      // toggle regex
      it.state.change(isRegex: true, moveCursor: false);
      // change selection
      it.editor.selection = const Selection(1, 1, 1, 9);
      // cmd+f3
      await it.run(FindCommands.nextSelectionMatch);
      expect(it.editor.selections, const [Selection(3, 1, 3, 9)]);
    });

    test(
      'issue #38232: Find Next Selection, regex enabled, find widget open',
      () async {
        final it = _create('([funny]\n\n([funny]');
        // cmd+f - open find widget
        await it.run(FindCommands.find);
        // toggle regex
        it.state.change(isRegex: true, moveCursor: false);
        // change selection
        it.editor.selection = const Selection(1, 1, 1, 9);
        // cmd+f3
        await it.run(FindCommands.nextSelectionMatch);
        expect(it.editor.selections, const [Selection(3, 1, 3, 9)]);
      },
    );

    test('issue #47400, CMD+E supports feeding multiple line of text into the find widget', () async {
      final it = _create('ABC\nABC\nXYZ\nABC\nABC');
      // change selection
      it.editor.selection = const Selection(1, 1, 1, 1);
      // cmd+f - open find widget
      await it.run(FindCommands.find);
      it.editor.selection = const Selection(1, 1, 2, 4);
      await it.run(FindCommands.findSelected);
      expect(it.state.searchString.split('\n'), ['ABC', 'ABC']);
      it.editor.selection = const Selection(3, 1, 3, 1);
      await it.run(FindCommands.findSelected);
    });

    test('issue #109756, CMD+E with empty cursor should always work', () async {
      final it = _create('ABC\nABC\nXYZ\nABC\nABC');
      it.editor.selection = const Selection(1, 2, 1, 2);
      await it.run(FindCommands.findSelected);
      expect(it.state.searchString, 'ABC');
    });
  });

  group('FindController query options persistence', () {
    test('matchCase', () async {
      final memory = FindMemory()..choices = _choices(matchCase: true);
      // The cursor is at the very top, of the file, at the first ABC
      final it = _create('abc\nABC\nXYZ\nABC', memory: memory);
      // I hit Ctrl+F to show the Find dialog
      await it.run(FindCommands.find);
      // I type ABC.
      it.state.change(searchString: 'ABC', moveCursor: true);
      // The second ABC is highlighted as matchCase is true.
      expect(it.editor.selection, const Selection(2, 1, 2, 4));
    });

    test('wholeWord', () async {
      final memory = FindMemory()..choices = _choices(wholeWord: true);
      final it = _create('ABC\nAB\nXYZ\nABC', memory: memory);
      await it.run(FindCommands.find);
      // I type AB.
      it.state.change(searchString: 'AB', moveCursor: true);
      // The second AB is highlighted as wholeWord is true.
      expect(it.editor.selection, const Selection(2, 1, 2, 3));
    });

    test('toggling options is saved', () {
      final memory = FindMemory();
      final it = _create('ABC\nAB\nXYZ\nABC', memory: memory);
      it.controller.toggleRegex();
      expect(memory.choices.isRegex, true);
    });

    const text = 'var x = (3 * 5)\nvar y = (3 * 5)\nvar z = (3 * 5)';
    test(
      'issue #27083: Update search scope once find widget becomes visible',
      () {
        final it = _create(
          text,
          find: const EditorFindOptions(autoFindInSelection: .always),
        );
        it.editor.selection = const Selection(1, 1, 2, 1);
        it.controller.start(updatesSearchScope: true);
        expect(it.state.searchScope, const [Selection(1, 1, 2, 1)]);
        it.controller.close();
        it.editor.selections = const [
          Selection(1, 1, 2, 1),
          Selection(2, 1, 2, 5),
        ];
        it.controller.start(updatesSearchScope: true);
        expect(it.state.searchScope, const [
          Selection(1, 1, 2, 1),
          Selection(2, 1, 2, 5),
        ]);
      },
    );

    test('issue #58604: Do not update searchScope if it is empty', () {
      final it = _create(
        text,
        find: const EditorFindOptions(autoFindInSelection: .always),
      );
      it.editor.selection = const Selection(1, 2, 1, 2);
      it.controller.start(updatesSearchScope: true);
      expect(it.state.searchScope, isEmpty);
    });

    test('issue #58604: Update searchScope if it is not empty', () {
      final it = _create(
        text,
        find: const EditorFindOptions(autoFindInSelection: .always),
      );
      it.editor.selection = const Selection(1, 2, 1, 3);
      it.controller.start(updatesSearchScope: true);
      expect(it.state.searchScope, const [Selection(1, 2, 1, 3)]);
    });

    test(
      'issue #27083: Find in selection when multiple lines are selected',
      () {
        final it = _create(
          text,
          find: const EditorFindOptions(autoFindInSelection: .multiline),
        );
        it.editor.selection = const Selection(1, 6, 2, 1);
        it.controller.start(updatesSearchScope: true);
        expect(it.state.searchScope, const [Selection(1, 6, 2, 1)]);
      },
    );
  });
}
