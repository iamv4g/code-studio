@TestOn('vm')
library;

import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart';

import '../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import '../../../../support/test_font.dart';
import '../../../../support/test_input.dart';

void main() {
  setUpAll(loadTestFont);

  EditorServices createServices([IEditorClipboard? clipboard]) {
    final fonts = SystemFontMeasurements();
    final themes = TestThemeService(DefaultColorTheme(colorRegistry, .dark));
    final services = EditorServices(
      fontMeasurements: fonts,
      themes: themes,
      scheduleAtNextAnimationFrame: scheduleAtNextFrame,
      clipboard: clipboard,
    );
    addTearDown(() {
      services.dispose();
      themes.dispose();
      fonts.dispose();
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
        fontFamily: kTestFontFamily,
        readOnly: readOnly,
        emptySelectionClipboard: emptySelectionClipboard,
      ),
    );
    addTearDown(editor.dispose);
    return editor;
  }

  Future<void> show(WidgetTester tester, List<CodeEditor> editors) async {
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Column(
          children: [
            for (final editor in editors)
              Expanded(
                child: CodeEditorView(
                  editor: editor,
                  autofocus: editor == editors.first,
                ),
              ),
          ],
        ),
      ),
    );
    await tester.pump();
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

  testWidgets('the keys and the menu share the clipboard of the system', (
    tester,
  ) async {
    Object? text;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      switch (call.method) {
        case 'Clipboard.setData':
          text = (call.arguments as Map)['text'];
        case 'Clipboard.getData':
          return {'text': text};
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final first = create(createServices(), 'one\ntwo');
    // Also with other services.
    final second = create(createServices(), 'three')
      ..position = const Position(1, 3);
    await show(tester, [first, second]);

    // By key, and pasted by menu above the line, as it was a whole one.
    await pressKey(tester, 'KeyC', ['ctrlCmd']);
    await second.pasteFromClipboard();
    expect(second.text.getValue(), 'one\nthree');

    // The other way round, with the texts of two cursors.
    second.selections = const [Selection(1, 1, 1, 4), Selection(2, 1, 2, 6)];
    await second.cutToClipboard();
    expect(second.text.getValue(), '\n');
    expect(text, 'one\nthree');
    first.selections = const [Selection(1, 4, 1, 4), Selection(2, 4, 2, 4)];
    await pressKey(tester, 'KeyV', ['ctrlCmd']);
    await tester.idle();
    expect(first.text.getValue(), 'oneone\ntwothree');
    await tester.pump(const Duration(seconds: 1));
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

  testWidgets('an editor that is disposed of copies nothing', (tester) async {
    final clipboard = TestClipboard()
      ..content = const ClipboardContent(text: 'x');
    final editor = create(createServices(clipboard), 'one');
    final text = editor.text;
    await show(tester, [editor]);
    editor.dispose();
    // Its widget is still there.
    for (final key in ['KeyC', 'KeyX', 'KeyV']) {
      await pressKey(tester, key, ['ctrlCmd']);
      await tester.idle();
    }
    await editor.copyToClipboard();
    await editor.cutToClipboard();
    await editor.pasteFromClipboard();
    expect(clipboard.writeCount, 0);
    expect(text.getValue(), 'one');
    expect(tester.takeException(), isNull);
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
    final clipboard = services.clipboard! as TestClipboard;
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
}
