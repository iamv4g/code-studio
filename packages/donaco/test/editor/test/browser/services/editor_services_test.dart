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
