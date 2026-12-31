import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../../platform/theme/test/common/test_theme_service.dart';
import '../../../../test/browser/test_clipboard.dart';
import '../../../../test/browser/test_code_editor.dart';
import '../../../../test/common/modes/supports/indentation_rules.dart';
import '../../../../test/common/test_font_info.dart';

class _Font() extends FontMeasurements {
  this : super((_, _) => const []);

  @override
  FontInfo readFontInfo(BareFontInfo font) => createTestFontInfo();
}

/// Lists of which a test does what the user does.
class _Lists() implements IQuickInputService {
  final List<List<QuickPickItem<Object>>> lists = [];
  Object? active;
  String? placeholder;
  Completer<Object?> picked = Completer();

  @override
  Future<T?> pick<T extends Object>(
    List<QuickPickItem<T>> items, {
    required String placeholder,
    QuickPickItem<T>? active,
  }) async {
    lists.add(items);
    this.placeholder = placeholder;
    this.active = active?.value;
    return await picked.future as T?;
  }
}

final _rules = LanguageConfiguration(
  indentationRules: javascriptIndentationRules,
);

/// A text for each command that changes the text, and what it makes of it. The
/// cursor is before the `a`.
final _changes = {
  IndentationCommands.convertToSpaces: ('{\n\ta', '{\n    a'),
  IndentationCommands.convertToTabs: ('{\n    a', '{\n\ta'),
  IndentationCommands.reindentLines: ('{\na', '{\n    a'),
  IndentationCommands.reindentSelectedLines: ('{\n  a', '{\n    a'),
};

CodeEditor _createEditor(IQuickInputService? quickInput) {
  final font = _Font();
  final themes = TestThemeService();
  final services = EditorServices(
    fontMeasurements: font,
    themes: themes,
    scheduleAtNextAnimationFrame: (_) => Disposable.none,
    clipboard: TestClipboard(),
    quickInput: quickInput,
  );
  final text = services.createText('a');
  final editor = CodeEditor(services, text: text);
  addTearDown(() {
    editor.dispose();
    text.dispose();
    services.dispose();
    themes.dispose();
    font.dispose();
  });
  return editor;
}

/// The commands, and what they do in another way than VS Code; `port/notes/cursor.md`
/// says what that does. Upstream's tests are in `indentation_test.dart`.
void main() {
  test('every command is there once', () {
    expect(
      [for (final command in IndentationCommands.all) command.id],
      const [
        'editor.action.indentationToSpaces',
        'editor.action.indentationToTabs',
        'editor.action.indentUsingTabs',
        'editor.action.indentUsingSpaces',
        'editor.action.changeTabDisplaySize',
        'editor.action.detectIndentation',
        'editor.action.reindentlines',
        'editor.action.reindentselectedlines',
      ],
    );
  });

  test('an app has the commands without asking for them', () {
    final services = EditorServices(
      fontMeasurements: _Font(),
      themes: TestThemeService(),
      scheduleAtNextAnimationFrame: (_) => Disposable.none,
      clipboard: TestClipboard(),
    );
    addTearDown(services.dispose);
    for (final command in IndentationCommands.all) {
      expect(services.commands[command.id], same(command));
    }
  });

  test('every change is a step of its own to undo', () {
    void type(TestCodeEditor editor) => editor.model.pushEditOperations(null, [
      SingleEditOperation(
        range: .fromPositions(editor.model.fullModelRange.endPosition),
        text: 'x',
      ),
    ], null);
    for (final MapEntry(key: command, value: (before, after))
        in _changes.entries) {
      withTestCodeEditor(before, configuration: _rules, (editor) {
        editor.position = editor.model.fullModelRange.endPosition;
        type(editor);
        expect(command.executeJson(editor).status, CommandStatus.ran);
        expect(editor.value, '${after}x', reason: command.id);
        expect(editor.executed, [command.id]);
        type(editor);
        editor.model.undo();
        expect(editor.value, '${after}x', reason: command.id);
        editor.model.undo();
        expect(editor.value, '${before}x', reason: command.id);
      });
    }
  });

  test('a text that is right already stays the same version', () {
    for (final MapEntry(key: command, value: (_, after)) in _changes.entries) {
      withTestCodeEditor(after, configuration: _rules, (editor) {
        editor.position = const Position(2, 1);
        final version = editor.model.versionId;
        command.execute(editor);
        expect(editor.value, after);
        expect(editor.model.versionId, version, reason: command.id);
        expect(editor.position, const Position(2, 1));
      });
    }
  });

  test('a read-only text keeps its lines, and its options can change', () {
    withTestCodeEditor('\ta', options: EditorOptions(readOnly: true), (editor) {
      for (final command in IndentationCommands.all) {
        expect(
          command.canRun(editor),
          !_changes.containsKey(command),
          reason: command.id,
        );
      }
    });
  });

  group('convert', () {
    test('goes on with what it has written', () {
      withTestCodeEditor('\ta', (editor) {
        IndentationCommands.convertToTabs.execute(editor);
        expect(editor.model.options.insertSpaces, isFalse);
        IndentationCommands.convertToSpaces.execute(editor);
        expect(editor.model.options.insertSpaces, isTrue);
        expect(editor.value, '    a');
      });
    });

    test('takes the size of a tab of the text', () {
      withTestCodeEditor('\ta', (editor) {
        editor.model.updateOptions(tabSize: 2, indentSize: const .new(8));
        IndentationCommands.convertToSpaces.execute(editor);
        expect(editor.value, '  a');
      });
    });

    test('moves all cursors with the text', () {
      withTestCodeEditor('\tabc\n\tdef\nghi', (editor) {
        editor.selections = const [
          Selection(1, 3, 1, 3),
          Selection(2, 3, 2, 5),
          Selection(3, 2, 3, 2),
        ];
        IndentationCommands.convertToSpaces.execute(editor);
        expect(editor.selections, const [
          Selection(1, 6, 1, 6),
          Selection(2, 6, 2, 8),
          Selection(3, 2, 3, 2),
        ]);
        IndentationCommands.convertToTabs.execute(editor);
        expect(editor.value, '\tabc\n\tdef\nghi');
        expect(editor.selections, const [
          Selection(1, 3, 1, 3),
          Selection(2, 3, 2, 5),
          Selection(3, 2, 3, 2),
        ]);
      });
    });

    test('leaves the rest of a line alone', () {
      withTestCodeEditor(' \t \ta\tb\n\t\n', (editor) {
        IndentationCommands.convertToSpaces.execute(editor);
        expect(editor.value, '${' ' * 10}a\tb\n    \n');
      });
    });
  });

  group('the size of a tab', () {
    const commands = [
      IndentationCommands.indentUsingTabs,
      IndentationCommands.indentUsingSpaces,
      IndentationCommands.changeTabDisplaySize,
    ];

    /// The size of a tab, that of an indentation, and whether it is spaces.
    (int, int, bool) optionsOf(ITextModel model) => (
      model.options.tabSize,
      model.options.indentSize,
      model.options.insertSpaces,
    );

    void setOptions(ITextModel model, {required bool insertSpaces}) =>
        model.updateOptions(
          tabSize: 3,
          indentSize: const .new(6),
          insertSpaces: insertSpaces,
        );

    test('is set by an argument, and no line changes', () {
      for (final insertSpaces in [true, false]) {
        for (final (command, expected) in [
          (IndentationCommands.indentUsingTabs, (5, 5, false)),
          (IndentationCommands.indentUsingSpaces, (5, 5, true)),
          (IndentationCommands.changeTabDisplaySize, (5, 6, insertSpaces)),
        ]) {
          withTestCodeEditor('\ta\n    b', (editor) {
            final lists = editor.quickInput = _Lists();
            setOptions(editor.model, insertSpaces: insertSpaces);
            final version = editor.model.versionId;
            final (:status, :completion) = command.executeJson(editor, const {
              'tabSize': 5,
            });
            expect(status, CommandStatus.ran);
            expect(completion, isNull);
            expect(optionsOf(editor.model), expected, reason: command.id);
            expect(editor.model.versionId, version);
            expect(lists.lists, isEmpty);
          });
        }
      }
    });

    test('is no other argument than a whole number from 1 to 100', () {
      withTestCodeEditor('a', (editor) {
        setOptions(editor.model, insertSpaces: true);
        for (final command in commands) {
          for (final json in const <Object>[
            4,
            {'tabSize': null},
            {'tabSize': '4'},
            {'tabSize': 0},
            {'tabSize': 101},
            {'tabSize': 2.5},
          ]) {
            expect(
              command.executeJson(editor, json).status,
              CommandStatus.invalidArguments,
              reason: '$json',
            );
          }
          expect(optionsOf(editor.model), (3, 6, true));
          for (final size in const [100, 1]) {
            command.executeJson(editor, {'tabSize': size});
            expect(editor.model.options.tabSize, size);
          }
          setOptions(editor.model, insertSpaces: true);
        }
      });
    });

    test('can be a double in JSON, and is checked in Dart too', () {
      withTestCodeEditor('a', (editor) {
        const command = IndentationCommands.indentUsingTabs;
        command.executeJson(editor, const {'tabSize': 6.0});
        expect(optionsOf(editor.model), (6, 6, false));
        for (final size in const [0, -3, 101]) {
          expect(() => command.execute(editor, size), throwsRangeError);
        }
        expect(optionsOf(editor.model), (6, 6, false));
      });
    });

    test('of an indentation stays or goes with that of a tab', () {
      withTestCodeEditor('a', (editor) {
        IndentationCommands.indentUsingSpaces.execute(editor, 4);
        IndentationCommands.changeTabDisplaySize.execute(editor, 8);
        expect(optionsOf(editor.model), (8, 4, true));
        editor.model.updateOptions(tabSize: 4, indentSize: .tabSize);
        IndentationCommands.changeTabDisplaySize.execute(editor, 8);
        expect(optionsOf(editor.model), (8, 8, true));
      });
    });

    test('is asked for with arguments that do not name it', () {
      withTestCodeEditor('a', (editor) {
        final lists = editor.quickInput = _Lists();
        IndentationCommands.indentUsingTabs.executeJson(
          editor,
          const <String, Object?>{},
        );
        expect(lists.lists, hasLength(1));
      });
    });

    test('is one that the user picks', () async {
      for (final (command, expected) in const [
        (IndentationCommands.indentUsingTabs, (7, 7, false)),
        (IndentationCommands.indentUsingSpaces, (7, 7, true)),
        (IndentationCommands.changeTabDisplaySize, (7, 6, true)),
      ]) {
        final lists = _Lists();
        final editor = _createEditor(lists);
        setOptions(editor.text, insertSpaces: true);
        final done = command.executeJson(editor).completion;
        expect(lists.placeholder, 'Select Tab Size for Current File');
        expect(lists.active, 3);
        expect(
          [
            for (final item in lists.lists.single)
              (item.value, item.label, item.description),
          ],
          const [
            (1, '1', null),
            (2, '2', null),
            (3, '3', 'Current Tab Size'),
            (4, '4', 'Default Tab Size'),
            (5, '5', null),
            (6, '6', null),
            (7, '7', null),
            (8, '8', null),
          ],
        );
        expect(optionsOf(editor.text), (3, 6, true));
        lists.picked.complete(7);
        await done;
        expect(optionsOf(editor.text), expected, reason: command.id);
      }
    });

    test('is shown beside the one of the settings', () {
      for (final (setting, current, expected, active) in const [
        (null, 4, {4: 'Configured Tab Size'}, 4),
        (2, 8, {2: 'Default Tab Size', 8: 'Current Tab Size'}, 8),
        // Not in the list
        (12, 20, <int, String>{}, 8),
      ]) {
        withTestCodeEditor('a', (editor) {
          final lists = editor.quickInput = _Lists();
          if (setting != null) editor.settings['editor.tabSize'] = setting;
          editor.model.updateOptions(tabSize: current);
          unawaited(
            IndentationCommands.indentUsingTabs.executeJson(editor).completion,
          );
          expect({
            for (final item in lists.lists.single)
              item.value: ?item.description,
          }, expected);
          expect(lists.active, active);
        });
      }
    });

    test('is asked for in the language of the user', () {
      final previous = messageLookup;
      addTearDown(() => messageLookup = previous);
      messageLookup = (file, key) => '$file $key';
      const file = 'vs/editor/contrib/indentation/browser/indentation';
      for (final (current, expected) in const [
        (4, {4: '$file configuredTabSize'}),
        (2, {2: '$file currentTabSize', 4: '$file defaultTabSize'}),
      ]) {
        withTestCodeEditor('a', (editor) {
          final lists = editor.quickInput = _Lists();
          editor.model.updateOptions(tabSize: current);
          unawaited(
            IndentationCommands.indentUsingTabs.executeJson(editor).completion,
          );
          expect(lists.placeholder, '$file selectTabWidth');
          expect({
            for (final item in lists.lists.single)
              item.value: ?item.description,
          }, expected);
          expect(lists.lists.single.first.label, '1');
        });
      }
    });

    test('stays when the user cancels, or can pick from nothing', () async {
      final lists = _Lists()..picked.complete(null);
      final editor = _createEditor(lists);
      setOptions(editor.text, insertSpaces: false);
      for (final command in commands) {
        await command.executeJson(editor).completion;
        expect(optionsOf(editor.text), (3, 6, false));
      }
      expect(lists.lists, hasLength(3));
      final other = _createEditor(null);
      setOptions(other.text, insertSpaces: false);
      for (final command in commands) {
        final (:status, :completion) = command.executeJson(other);
        expect((status, completion), (CommandStatus.ran, null));
        expect(optionsOf(other.text), (3, 6, false));
      }
    });

    test('is for the text that was there when the list opened', () async {
      final lists = _Lists();
      final editor = _createEditor(lists);
      final first = editor.text;
      final second = editor.services.createText('b');
      addTearDown(second.dispose);
      setOptions(first, insertSpaces: true);
      setOptions(second, insertSpaces: true);
      final done = IndentationCommands.indentUsingTabs
          .executeJson(editor)
          .completion;
      editor.setText(second);
      lists.picked.complete(2);
      await done;
      expect(optionsOf(first), (2, 2, false));
      expect(optionsOf(second), (3, 6, true));
    });

    test('of a text that is gone is forgotten', () async {
      final lists = _Lists();
      final editor = _createEditor(lists);
      final text = editor.services.createText('b');
      editor.setText(text);
      final done = IndentationCommands.indentUsingTabs
          .executeJson(editor)
          .completion;
      text.dispose();
      lists.picked.complete(2);
      await done;
    });

    test('has the error of the list', () async {
      final lists = _Lists();
      final editor = _createEditor(lists);
      final done = IndentationCommands.indentUsingTabs
          .executeJson(editor)
          .completion;
      lists.picked.completeError(StateError('no list'));
      await expectLater(done, throwsStateError);
    });
  });

  group('detect', () {
    void expectDetected(
      String text,
      Map<String, Object?> settings,
      int tabSize, {
      required bool insertSpaces,
    }) => withTestCodeEditor(text, (editor) {
      editor.settings.addAll(settings);
      editor.model.updateOptions(
        tabSize: 3,
        insertSpaces: !insertSpaces,
        indentSize: const .new(7),
      );
      IndentationCommands.detectIndentation.execute(editor);
      final options = editor.model.options;
      expect(options.tabSize, tabSize, reason: '$settings');
      expect(options.indentSize, tabSize);
      expect(options.insertSpaces, insertSpaces, reason: '$settings');
      expect(editor.value, text);
    });

    test('what the text has', () {
      const settings = {'editor.tabSize': 8, 'editor.insertSpaces': false};
      expectDetected('a\n  b\n  c\n    d', settings, 2, insertSpaces: true);
      expectDetected('a\n\tb\n\tc\n\t\td', const {}, 4, insertSpaces: false);
    });

    test('what the settings have if the text does not tell', () {
      for (final (size, insertSpaces, expectedSize, expectedSpaces) in const [
        (null, null, 4, true),
        (8, false, 8, false),
        (0, 'false', 1, false),
        (200, 'no', 100, true),
        ('6', 0, 6, false),
        ('x', true, 4, true),
      ]) {
        expectDetected(
          'a',
          {'editor.tabSize': size, 'editor.insertSpaces': insertSpaces},
          expectedSize,
          insertSpaces: expectedSpaces,
        );
      }
    });
  });

  test('reindenting moves the cursors with the text', () {
    withTestCodeEditor('{\na\n  b', configuration: _rules, (editor) {
      editor.selections = const [Selection(3, 4, 3, 3), Selection(2, 1, 2, 2)];
      IndentationCommands.reindentSelectedLines.execute(editor);
      expect(editor.value, '{\n    a\n    b');
      expect(editor.selections, const [
        Selection(3, 6, 3, 5),
        Selection(2, 5, 2, 6),
      ]);
    });
  });
}
