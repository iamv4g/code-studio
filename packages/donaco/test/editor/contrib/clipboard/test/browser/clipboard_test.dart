// Upstream has no test of `contrib/clipboard`.
import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/clipboard_utils.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../../platform/theme/test/common/test_theme_service.dart';
import '../../../../test/browser/test_clipboard.dart';
import '../../../../test/browser/test_code_editor.dart';
import '../../../../test/common/test_font_info.dart';

class _Font() extends FontMeasurements {
  this : super((_, _) => const []);

  @override
  FontInfo readFontInfo(BareFontInfo font) => createTestFontInfo();
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  const language = 'clipboardLanguage';

  EditorServices createServices(TestClipboard clipboard) {
    final font = _Font();
    final themes = TestThemeService();
    final services = EditorServices(
      fontMeasurements: font,
      themes: themes,
      scheduleAtNextAnimationFrame: (_) => Disposable.none,
      clipboard: clipboard,
    );
    final registration = services.languages.registerLanguage(
      const LanguageExtensionPoint(id: language),
    );
    addTearDown(() {
      registration.dispose();
      services.dispose();
      themes.dispose();
      font.dispose();
    });
    return services;
  }

  CodeEditor create(
    EditorServices services,
    String? text, {
    String languageId = kPlaintextLanguageId,
    bool readOnly = false,
    bool emptySelectionClipboard = true,
    bool copyWithSyntaxHighlighting = true,
  }) {
    ITextModel? model;
    if (text != null) {
      model = services.createText(text, language: languageId);
      addTearDown(model.dispose);
    }
    final editor = CodeEditor(
      services,
      text: model,
      options: EditorOptions(
        readOnly: readOnly,
        emptySelectionClipboard: emptySelectionClipboard,
        copyWithSyntaxHighlighting: copyWithSyntaxHighlighting,
      ),
    );
    addTearDown(editor.dispose);
    return editor;
  }

  test('copies, cuts and pastes without a widget', () async {
    final clipboard = TestClipboard();
    final editor = create(createServices(clipboard), 'one two')
      ..selection = const Selection(1, 1, 1, 4);
    await editor.copyToClipboard();
    expect(clipboard.content.text, 'one');
    expect(editor.text.getValue(), 'one two');
    editor.selection = const Selection(1, 4, 1, 8);
    await editor.cutToClipboard();
    expect(clipboard.content.text, ' two');
    expect(editor.text.getValue(), 'one');
    editor.position = const Position(1, 1);
    await editor.pasteFromClipboard();
    expect(editor.text.getValue(), ' twoone');
  });

  test('a read-only text is copied and never changed', () async {
    final clipboard = TestClipboard();
    final editor = create(createServices(clipboard), 'one', readOnly: true);
    await editor.copyToClipboard();
    expect(clipboard.content.text, 'one\n');
    await editor.cutToClipboard();
    await editor.pasteFromClipboard();
    expect(editor.text.getValue(), 'one');
  });

  test('without an open text nothing is copied', () async {
    final clipboard = TestClipboard()
      ..content = const ClipboardContent(text: 'x');
    final editor = create(createServices(clipboard), null);
    await editor.copyToClipboard();
    await editor.cutToClipboard();
    await editor.pasteFromClipboard();
    expect(clipboard.writeCount, 0);
    expect(editor.text.getValue(), '');
  });

  test('nothing selected leaves the clipboard as it is', () async {
    final clipboard = TestClipboard();
    final editor = create(
      createServices(clipboard),
      'one',
      emptySelectionClipboard: false,
    );
    await editor.copyToClipboard();
    await editor.cutToClipboard();
    expect(clipboard.writeCount, 0);
    expect(editor.text.getValue(), 'one');
  });

  test('a cut does not wait, and an error goes to the caller', () async {
    final written = Completer<void>();
    final clipboard = TestClipboard()..written = written.future;
    final editor = create(createServices(clipboard), 'one\ntwo');
    final cut = editor.cutToClipboard();
    expect(editor.text.getValue(), 'two');
    written.completeError(StateError('no clipboard'));
    await expectLater(cut, throwsStateError);
    clipboard.ready = Future.error(StateError('no clipboard'))..ignore();
    await expectLater(editor.pasteFromClipboard(), throwsStateError);
    expect(editor.text.getValue(), 'two');
  });

  test('a late paste goes into no other text', () async {
    final services = createServices(
      TestClipboard()..content = const ClipboardContent(text: 'x'),
    );
    final clipboard = services.clipboard as TestClipboard;
    final editor = create(services, 'one');
    final old = editor.text;
    final next = services.createText('two');
    addTearDown(next.dispose);

    var ready = Completer<void>();
    clipboard.ready = ready.future;
    var pasted = editor.pasteFromClipboard();
    editor.setText(next);
    ready.complete();
    await pasted;
    expect(old.getValue(), 'one');
    expect(next.getValue(), 'two');

    // It was closed and opened again.
    ready = Completer<void>();
    clipboard.ready = ready.future;
    pasted = editor.pasteFromClipboard();
    editor
      ..setText(null)
      ..setText(next);
    ready.complete();
    await pasted;
    expect(next.getValue(), 'two');

    ready = Completer<void>();
    clipboard.ready = ready.future;
    pasted = editor.pasteFromClipboard();
    editor.dispose();
    ready.complete();
    await pasted;
    expect(next.getValue(), 'two');
  });

  test('a late paste changes no text that is read-only by then', () async {
    final ready = Completer<void>();
    final clipboard = TestClipboard()
      ..content = const ClipboardContent(text: 'x')
      ..ready = ready.future;
    final editor = create(createServices(clipboard), 'one');
    final pasted = editor.pasteFromClipboard();
    editor.updateOptions(EditorOptions(readOnly: true));
    ready.complete();
    await pasted;
    expect(editor.text.getValue(), 'one');
  });

  test(
    'the commands do the same, and have the error of the clipboard',
    () async {
      final clipboard = TestClipboard();
      final editor = create(createServices(clipboard), 'one two')
        ..selection = const Selection(1, 1, 1, 4);
      Future<void> run(String name) {
        final (:status, :completion) = editor.runCommand(
          'editor.action.clipboard${name}Action',
        );
        expect(status, CommandStatus.ran);
        return completion!;
      }

      await run('Copy');
      expect(clipboard.content.text, 'one');
      expect(editor.text.getValue(), 'one two');
      await run('Cut');
      expect(editor.text.getValue(), ' two');
      editor.position = const Position(1, 5);
      await run('Paste');
      expect(editor.text.getValue(), ' twoone');
      clipboard.written = Future.error(StateError('no clipboard'))..ignore();
      await expectLater(run('Copy'), throwsStateError);
    },
  );

  test('the keys are those of the system', () {
    final previous = operatingSystem;
    addTearDown(() => operatingSystem = previous);
    // A key is taken also when nothing can be done.
    final editor = create(
      createServices(TestClipboard()),
      'one',
      readOnly: true,
      emptySelectionClipboard: false,
    );
    String? find(KeyPress key) => findKeyBinding(
      EditorServices.defaultKeyBindings,
      key,
      editor,
    )?.command.id;
    const keys = [
      (KeyPress(.keyC, ctrlCmd: true), ClipboardCommands.copy),
      (KeyPress(.keyX, ctrlCmd: true), ClipboardCommands.cut),
      (KeyPress(.keyV, ctrlCmd: true), ClipboardCommands.paste),
      (KeyPress(.insert, ctrlCmd: true), ClipboardCommands.copy),
      (KeyPress(.delete, shift: true), ClipboardCommands.cut),
      (KeyPress(.insert, shift: true), ClipboardCommands.paste),
    ];
    for (final os in OperatingSystem.values) {
      operatingSystem = os;
      for (final (index, (key, command)) in keys.indexed) {
        expect(
          find(key),
          os == .macintosh && index > 2 ? null : command.id,
          reason: '$os $index',
        );
        // The text field of a widget has its own.
        expect(
          findKeyBinding(
            EditorServices.defaultKeyBindings,
            key,
            editor,
            textHasFocus: false,
          ),
          isNull,
        );
      }
      for (final key in const [
        KeyPress(.keyC),
        KeyPress(.keyC, ctrlCmd: true, shift: true),
        KeyPress(.keyV, winCtrl: true),
        KeyPress(.delete),
        KeyPress(.insert),
      ]) {
        expect(find(key), isNot(startsWith('editor.action.clipboard')));
      }
    }
  });

  test('a user can give a command another key', () async {
    final clipboard = TestClipboard();
    final editor = create(createServices(clipboard), 'one');
    const key = KeyPress(.keyC, alt: true);
    final binding = findKeyBinding(
      const [
        ...EditorServices.defaultKeyBindings,
        KeyBinding(ClipboardCommands.copy, [key], weight: 1000),
      ],
      key,
      editor,
    )!;
    await binding.command.executeJson(editor).completion;
    expect(clipboard.content.text, 'one\n');
  });

  group('in colors', () {
    const copyInColors = ClipboardCommands.copyWithSyntaxHighlighting;
    const text = '<div><span style="">one</span></div>';

    Future<TestClipboard> run(
      EditorCommand<Object?> command,
      String text, {
      String languageId = language,
      bool takesHtml = true,
      bool copyWithSyntaxHighlighting = true,
      Selection selection = const Selection(1, 1, 1, 4),
    }) async {
      final clipboard = TestClipboard(takesHtml: takesHtml);
      final editor = create(
        createServices(clipboard),
        text,
        languageId: languageId,
        copyWithSyntaxHighlighting: copyWithSyntaxHighlighting,
      )..selection = selection;
      await command.executeJson(editor).completion;
      return clipboard;
    }

    test('a clipboard gets them if it takes them', () async {
      // The text is gone from the editor when a cut has been written.
      for (final command in [
        ClipboardCommands.copy,
        ClipboardCommands.cut,
        copyInColors,
      ]) {
        final clipboard = await run(command, 'one two');
        expect(clipboard.html, contains(text));
        expect(clipboard.content.text, 'one');
        expect(clipboard.content.metadata!.mode, language);
        expect(clipboard.writeCount, 1);
      }
    });

    test('a clipboard for text gets the language only', () async {
      for (final command in [ClipboardCommands.copy, copyInColors]) {
        final clipboard = await run(command, 'one two', takesHtml: false);
        expect(clipboard.html, isNull);
        expect(clipboard.content.text, 'one');
        expect(clipboard.content.metadata!.mode, language);
      }
      // There the command is a copy, and has nothing of its own.
      final clipboard = await run(
        copyInColors,
        'one two',
        takesHtml: false,
        copyWithSyntaxHighlighting: false,
      );
      expect(clipboard.content.text, 'one');
      expect(clipboard.content.metadata!.isPlain, isTrue);
    });

    test('a text without a language has none', () async {
      final clipboard = await run(
        copyInColors,
        'one two',
        languageId: kPlaintextLanguageId,
      );
      expect(clipboard.html, isNull);
      expect(clipboard.content.text, 'one');
      expect(clipboard.content.metadata!.isPlain, isTrue);
    });

    test('without the option only its command makes them', () async {
      for (final command in [ClipboardCommands.copy, ClipboardCommands.cut]) {
        final copied = await run(
          command,
          'one two',
          copyWithSyntaxHighlighting: false,
        );
        expect(copied.html, isNull);
        expect(copied.content.metadata!.mode, isNull);
      }
      final inColors = await run(
        copyInColors,
        'one two',
        copyWithSyntaxHighlighting: false,
      );
      expect(inColors.html, contains(text));
      expect(inColors.content.metadata!.mode, language);
    });

    test('a long text has them only by the command', () async {
      final long = 'a' * 65536;
      Future<TestClipboard> copy(EditorCommand<Object?> command, int length) =>
          run(command, long, selection: Selection(1, 1, 1, length + 1));
      expect((await copy(ClipboardCommands.copy, 65535)).html, isNotNull);
      final copied = await copy(ClipboardCommands.copy, 65536);
      expect(copied.html, isNull);
      expect(copied.content.text, long);
      expect(copied.content.metadata!.isPlain, isTrue);
      expect((await copy(copyInColors, 65536)).html, contains(long));
    });

    test('the command has the name of upstream', () async {
      final clipboard = TestClipboard(takesHtml: true);
      final editor = create(
        createServices(clipboard),
        'one',
        languageId: language,
      );
      await editor
          .runCommand('editor.action.clipboardCopyWithSyntaxHighlightingAction')
          .completion;
      expect(clipboard.html, contains(text));
    });

    test('are not asked for by default', () {
      withTestCodeEditor(
        'one',
        languageId: language,
        options: EditorOptions(copyWithSyntaxHighlighting: false),
        (editor) => expect(textToCopy(editor.viewModel)!.metadata.mode, isNull),
      );
    });

    test('are not made for a clipboard that does not take them', () {
      withTestCodeEditor('one', languageId: language, (editor) {
        expect(textToCopy(editor.viewModel)!.metadata.mode, language);
        textToCopy(editor.viewModel, alwaysInColors: true);
        expect(editor.viewModel.htmlCount, 0);
        textToCopy(editor.viewModel, takesHtml: true);
        expect(editor.viewModel.htmlCount, 1);
      });
    });

    test('a pasted text brings its language', () async {
      final clipboard = TestClipboard();
      final editor = create(
        createServices(clipboard),
        'one',
        languageId: language,
      );
      final pasted = <String?>[];
      final listener = editor.onDidPaste.listen(
        (event) => pasted.add(event.languageId),
      );
      addTearDown(listener.dispose);
      await editor.copyToClipboard();
      await editor.pasteFromClipboard();
      expect(pasted, [language]);
    });
  });
}
