import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../../../../platform/theme/test/common/test_theme_service.dart';
import '../../common/test_font_info.dart';
import '../test_clipboard.dart';

class _Font() extends FontMeasurements {
  this : super((_, _) => const []);

  @override
  FontInfo readFontInfo(BareFontInfo font) => createTestFontInfo();
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  final font = _Font();
  final themes = TestThemeService();
  late EditorServices services;
  tearDownAll(() {
    font.dispose();
    themes.dispose();
  });
  setUp(() {
    services = EditorServices(
      fontMeasurements: font,
      themes: themes,
      scheduleAtNextAnimationFrame: (_) => Disposable.none,
      clipboard: TestClipboard(),
    );
    addTearDown(services.dispose);
  });

  test('the words of the texts come only with the suggestions', () {
    for (final (contributions, has) in const [
      (EditorServices.defaultContributions, false),
      ([SuggestController.contribution], true),
    ]) {
      final services = EditorServices(
        fontMeasurements: font,
        themes: themes,
        scheduleAtNextAnimationFrame: (_) => Disposable.none,
        clipboard: TestClipboard(),
        contributions: contributions,
      );
      addTearDown(services.dispose);
      final text = services.createText('foo');
      addTearDown(text.dispose);
      expect(services.languageFeatures.completion.has(text), has);
    }
  });

  test('a text takes its language when somebody registers it', () {
    final text = services.createText('a', language: 'dart');
    addTearDown(text.dispose);
    expect(text.languageId, 'plaintext');
    services.languages.registerLanguage(
      const LanguageExtensionPoint(id: 'dart'),
    );
    expect(text.languageId, 'dart');
  });

  for (final (system, eol) in [
    (OperatingSystem.windows, '\r\n'),
    (OperatingSystem.macintosh, '\n'),
    (OperatingSystem.linux, '\n'),
  ]) {
    test('a text without a line ending gets that of ${system.name}', () {
      addTearDown(() => operatingSystem = .linux);
      operatingSystem = system;
      final text = services.createText('ab');
      addTearDown(text.dispose);
      final editor = CodeEditor(services, text: text);
      addTearDown(editor.dispose);
      editor
        ..setSelections([const Selection(1, 2, 1, 2)])
        ..type('\n');
      expect(text.getValue(), 'a${eol}b');

      final own = services.createText('a\nb');
      addTearDown(own.dispose);
      expect(own.eol, '\n');
      final other = services.createText('a\r\nb');
      addTearDown(other.dispose);
      expect(other.eol, '\r\n');
    });
  }

  test('a caller chooses the line ending of a text without one', () {
    addTearDown(() => operatingSystem = .linux);
    for (operatingSystem in OperatingSystem.values) {
      for (final (eol, expected) in [
        (DefaultEndOfLine.lf, '\n'),
        (DefaultEndOfLine.crlf, '\r\n'),
      ]) {
        final text = services.createText('a', defaultEol: eol);
        addTearDown(text.dispose);
        expect(text.eol, expected);
        final options = services.createText(
          'a',
          options: kDefaultTextModelCreationOptions.copyWith(defaultEol: eol),
        );
        addTearDown(options.dispose);
        expect(options.eol, expected);
      }
    }
  });

  for (final (name, value, tabSize, insertSpaces, typed) in [
    ('two spaces', 'a\n  b\n    c\n  d\n', 2, true, '  '),
    ('tabs', 'a\n\tb\n\t\tc\n\td\n', 4, false, '\t'),
    ('no indentation', 'a\nb\n', 4, true, '    '),
    ('no text', '', 4, true, '    '),
  ]) {
    test('a text goes on with the indentation that it has: $name', () {
      final text = services.createText(value);
      addTearDown(text.dispose);
      expect(text.options.tabSize, tabSize);
      expect(text.options.indentSize, tabSize);
      expect(text.options.insertSpaces, insertSpaces);

      final editor = CodeEditor(services, text: text)
        ..setSelections([const Selection(1, 1, 1, 1)])
        ..runCommand('tab');
      addTearDown(editor.dispose);
      expect(text.getLineContent(1), startsWith(typed));
      expect(text.getValue(), '$typed$value');
    });
  }

  test('one step of the indentation is as wide as a tab', () {
    final text = services.createText('a')..updateOptions(tabSize: 3);
    addTearDown(text.dispose);
    expect(text.options.indentSize, 3);
  });

  test('a caller chooses the indentation of a text', () {
    const value = 'a\n  b\n    c\n  d\n';
    final defaults = EditorServices.defaultTextOptions;
    for (final (options, tabSize, indentSize, insertSpaces) in [
      (defaults.copyWith(detectIndentation: false), 4, 4, true),
      (defaults.copyWith(detectIndentation: false, tabSize: 3), 3, 3, true),
      (
        defaults.copyWith(
          detectIndentation: false,
          tabSize: 8,
          indentSize: const IndentSize(5),
          insertSpaces: false,
        ),
        8,
        5,
        false,
      ),
      // The guess is stronger than a size, as in VS Code.
      (defaults.copyWith(tabSize: 8), 2, 2, true),
      // As they are, also those that the class itself has.
      (kDefaultTextModelCreationOptions, 4, 4, true),
    ]) {
      final text = services.createText(value, options: options);
      addTearDown(text.dispose);
      expect(text.options.tabSize, tabSize);
      expect(text.options.indentSize, indentSize);
      expect(text.options.insertSpaces, insertSpaces);
    }
  });

  test('texts share what can be undone', () {
    final uri = ResourceUri.parse('file:///a');
    final text = services.createText('a', uri: uri);
    addTearDown(text.dispose);
    final editor = CodeEditor(services, text: text)..type('x');
    addTearDown(editor.dispose);
    expect(services.undoRedo.canUndo(uri), isTrue);
    services.undoRedo.undo(uri);
    expect(text.getValue(), 'a');
  });

  test('says which editors there are', () {
    final log = <Object>[];
    services
      ..onDidAddEditor.listen((editor) => log.add(('added', editor.id)))
      ..onDidRemoveEditor.listen((editor) => log.add(('removed', editor.id)));
    final first = CodeEditor(services), second = CodeEditor(services);
    expect(services.editors, [first, second]);
    first.dispose();
    expect(services.editors, [second]);
    second.dispose();
    expect(services.editors, isEmpty);
    expect(log, [
      ('added', first.id),
      ('added', second.id),
      ('removed', first.id),
      ('removed', second.id),
    ]);
  });

  test('says which editor has the focus, or had it last', () {
    final first = CodeEditor(services), second = CodeEditor(services);
    addTearDown(second.dispose);
    expect(services.focusedEditor, isNull);
    expect(services.activeEditor, isNull);
    first.viewModel.hasWidgetFocus = true;
    expect(services.focusedEditor, first);
    // The text comes before the widgets.
    second.viewModel.hasFocus = true;
    expect(services.focusedEditor, second);
    second.viewModel.hasFocus = false;
    expect(services.focusedEditor, first);
    first.viewModel.hasWidgetFocus = false;
    expect(services.focusedEditor, isNull);
    expect(services.activeEditor, second);
    first.viewModel.hasWidgetFocus = true;
    first.dispose();
    expect(services.focusedEditor, isNull);
    expect(services.activeEditor, isNull);
  });

  test('an app has the commands of all contributions', () {
    for (final command in [
      ...BracketCommands.all,
      ...CaretCommands.all,
      ...CommentCommands.all,
      ...FinalNewLineCommands.all,
      ...LineSelectionCommands.all,
      ...LinesCommands.all,
      ...SmartSelectCommands.all,
      ...WordPartCommands.all,
    ]) {
      expect(services.commands[command.id], same(command));
    }
  });

  test('each command that has a key can be called by its name', () {
    final editor = CodeEditor(services, text: services.createText('one'));
    addTearDown(editor.text.dispose);
    addTearDown(editor.dispose);
    final ids = {
      for (final binding in EditorServices.defaultKeyBindings)
        binding.command.id,
    };
    expect(ids, contains('cursorWordEndRight'));
    for (final id in ids) {
      expect(editor.runCommand(id).status, isNot(CommandStatus.unknown));
    }
  });

  test('nothing is agreed to when nobody can be asked', () async {
    final isConfirmed = await services.dialogs.confirm(
      message: 'Undo in all files?',
      primaryButton: 'Yes',
      cancelButton: 'No',
    );
    expect(isConfirmed, isFalse);
  });

  test('a message has its links where they belong', () {
    const link = (text: 'here', link: 'https://example.com');
    NotificationText format(String template) => .format(template, const [link]);
    expect(format('Look {0}.').parts, const [
      (text: 'Look ', link: null),
      link,
      (text: '.', link: null),
    ]);
    expect(format('{0}').parts, const [link]);
    expect('${format('{0} or {1}')}', 'here or {1}');
  });
}
