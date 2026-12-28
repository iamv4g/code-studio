// Upstream has no test of `contrib/clipboard`.
import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../../platform/theme/test/common/test_theme_service.dart';
import '../../../../test/browser/test_clipboard.dart';
import '../../../../test/common/test_font_info.dart';

class _Font() extends FontMeasurements {
  this : super((_, _) => const []);

  @override
  FontInfo readFontInfo(BareFontInfo font) => createTestFontInfo();
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  EditorServices createServices(TestClipboard clipboard) {
    final font = _Font();
    final themes = TestThemeService();
    final services = EditorServices(
      fontMeasurements: font,
      themes: themes,
      scheduleAtNextAnimationFrame: (_) => Disposable.none,
      clipboard: clipboard,
    );
    addTearDown(() {
      services.dispose();
      themes.dispose();
      font.dispose();
    });
    return services;
  }

  CodeEditor create(
    EditorServices services,
    String? text, {
    bool readOnly = false,
    bool emptySelectionClipboard = true,
  }) {
    ITextModel? model;
    if (text != null) {
      model = services.createText(text);
      addTearDown(model.dispose);
    }
    final editor = CodeEditor(
      services,
      text: model,
      options: EditorOptions(
        readOnly: readOnly,
        emptySelectionClipboard: emptySelectionClipboard,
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
}
