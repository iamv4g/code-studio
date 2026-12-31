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

/// The commands, and what they do in another way than VS Code; `port/notes/cursor.md`
/// says what that does. Upstream's tests are in `indentation_test.dart`.
void main() {
  test('every command is there once', () {
    expect(
      [for (final command in IndentationCommands.all) command.id],
      const [
        'editor.action.indentationToSpaces',
        'editor.action.indentationToTabs',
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

  test('a read-only text can only be looked at', () {
    withTestCodeEditor('\ta', options: EditorOptions(readOnly: true), (editor) {
      for (final command in IndentationCommands.all) {
        expect(
          command.canRun(editor),
          command == IndentationCommands.detectIndentation,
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
