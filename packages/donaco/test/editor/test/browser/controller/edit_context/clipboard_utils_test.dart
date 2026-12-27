// Upstream: src/vs/editor/test/browser/controller/clipboardUtils.test.ts
import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/clipboard_utils.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:donaco/src/editor/browser/view/view_controller.dart';
import 'package:test/test.dart';

import '../../test_code_editor.dart';

/// Only hears of what is pasted.
class _Delegate implements ICommandDelegate {
  final pasted = <List<Object?>>[];

  @override
  void paste(
    String text, {
    required bool pasteOnNewLine,
    List<String>? multicursorText,
    String? mode,
    bool isBlock = false,
  }) => pasted.add([text, pasteOnNewLine, multicursorText, mode, isBlock]);

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  test('pasting files copied in a file manager generates text from their paths, falling back to their names', () {
    ({String text, ClipboardMetadata? metadata}) paste({
      required bool hasPaths,
    }) {
      final content = ClipboardContent(
        files: [
          for (final (name, folder) in [
            ('example.txt', '/home/john/Downloads'),
            ('notes #1.md', '/home/john/Downloads/my folder'),
          ])
            (name: name, path: hasPaths ? '$folder/$name' : null),
        ],
      );
      return (text: content.textToPaste, metadata: content.metadata);
    }

    expect(paste(hasPaths: true), (
      text:
          '/home/john/Downloads/example.txt\n'
          '/home/john/Downloads/my folder/notes #1.md',
      metadata: null,
    ));
    // Upstream asks a function for the path, which can know none, or takes the
    // one of its platform, which knows none in a test. Here both are no path.
    expect(paste(hasPaths: false), (
      text: 'example.txt\nnotes #1.md',
      metadata: null,
    ));
  });

  group('not in upstream', () {
    test('a text in the clipboard comes before its files', () {
      const files = [(name: 'a', path: null)];
      expect(const ClipboardContent(text: 'x', files: files).textToPaste, 'x');
      expect(
        const ClipboardContent(
          metadata: ClipboardMetadata(),
          files: files,
        ).textToPaste,
        '',
      );
    });

    test('what belongs to a text is read as VS Code writes it', () {
      final metadata = ClipboardMetadata.parse(
        '{"version":1,"id":"0","isFromEmptySelection":true,"isBlock":false,'
        '"multicursorText":null,"mode":"dart"}',
      )!;
      expect(metadata.isFromEmptySelection, isTrue);
      expect(metadata.isBlock, isFalse);
      expect(metadata.multicursorText, isNull);
      expect(metadata.mode, 'dart');
    });

    test('what is written comes back', () {
      final metadata = ClipboardMetadata.parse(
        const ClipboardMetadata(
          isFromEmptySelection: true,
          isBlock: true,
          multicursorText: ['a', 'b\n'],
          mode: 'dart',
        ).toJson(),
      )!;
      expect(metadata.isFromEmptySelection, isTrue);
      expect(metadata.isBlock, isTrue);
      expect(metadata.multicursorText, ['a', 'b\n']);
      expect(metadata.mode, 'dart');
    });

    for (final source in [
      '',
      'text',
      '[]',
      '{}',
      '{"version":2}',
      '{"version":1,"multicursorText":[1]}',
    ]) {
      test("another program's data is no error: $source", () {
        expect(ClipboardMetadata.parse(source), isNull);
      });
    }

    test('a selection is copied, and a line without one', () {
      withTestCodeEditor('one\ntwo', (editor) {
        editor.selection = const Selection(1, 2, 2, 2);
        final (:text, :metadata) = textToCopy(editor.viewModel)!;
        expect(text, 'ne\nt');
        expect(metadata.isPlain, isTrue);
        editor.position = const Position(2, 2);
        final line = textToCopy(editor.viewModel)!;
        expect(line.text, 'two\n');
        expect(line.metadata.isFromEmptySelection, isTrue);
        expect(line.metadata.isPlain, isFalse);
        editor.selections = const [
          Selection(2, 1, 2, 2),
          Selection(1, 1, 1, 2),
        ];
        final several = textToCopy(editor.viewModel)!;
        expect(several.text, 'o\nt');
        expect(several.metadata.multicursorText, ['o', 't']);
        expect(several.metadata.isPlain, isFalse);
        expect(several.metadata.isFromEmptySelection, isFalse);
      });
    });

    test('texts are joined as the lines of the model are', () {
      withTestCodeEditor('one\r\ntwo', (editor) {
        editor.selections = const [
          Selection(1, 1, 1, 2),
          Selection(2, 1, 2, 2),
        ];
        expect(textToCopy(editor.viewModel)!.text, 'o\r\nt');
      });
    });

    test('a line with several cursors is no line for one, as in upstream', () {
      withTestCodeEditor('one\ntwo', (editor) {
        editor.selections = const [
          Selection(1, 1, 1, 1),
          Selection(1, 3, 1, 3),
        ];
        final (:text, :metadata) = textToCopy(editor.viewModel)!;
        expect(text, 'one\n');
        expect(metadata.isFromEmptySelection, isFalse);
      });
    });

    test('all that belongs to a text is pasted', () {
      for (final hasLines in [true, false]) {
        withTestCodeEditor(
          'one',
          options: EditorOptions(emptySelectionClipboard: hasLines),
          (editor) {
            final delegate = _Delegate();
            pasteContent(
              const ClipboardContent(
                text: 'a\nb',
                metadata: ClipboardMetadata(
                  isFromEmptySelection: true,
                  isBlock: true,
                  multicursorText: ['a', 'b'],
                  mode: 'dart',
                ),
              ),
              editor.viewModel,
              delegate,
            );
            pasteContent(
              const ClipboardContent(text: 'c'),
              editor.viewModel,
              delegate,
            );
            pasteContent(const .new(), editor.viewModel, delegate);
            expect(delegate.pasted, [
              [
                'a\nb',
                hasLines,
                ['a', 'b'],
                'dart',
                true,
              ],
              ['c', false, null, null, false],
            ]);
          },
        );
      }
    });

    test('nothing is copied when the option for lines is off', () {
      withTestCodeEditor(
        'one',
        options: EditorOptions(emptySelectionClipboard: false),
        (editor) {
          expect(textToCopy(editor.viewModel), isNull);
          editor.selection = const Selection(1, 1, 1, 2);
          final (:text, :metadata) = textToCopy(editor.viewModel)!;
          expect(text, 'o');
          expect(metadata.isPlain, isTrue);
        },
      );
    });

    test('a clipboard forgets what belonged to an earlier text', () async {
      var system = '';
      final clipboard = PlainTextClipboard(
        read: () async => system,
        write: (text) async => system = text,
      );
      await clipboard.write('a\n', const .new(isFromEmptySelection: true));
      expect((await clipboard.read()).metadata!.isFromEmptySelection, isTrue);
      await clipboard.write('a\n', const .new());
      expect((await clipboard.read()).metadata, isNull);
    });

    test('a late answer knows what belongs to its text', () async {
      final answers = <Completer<String?>>[];
      final clipboard = PlainTextClipboard(
        read: () => (answers..add(Completer())).last.future,
        write: (_) async {},
      );
      Future<String?> read(String text, {String? copiedMeanwhile}) async {
        final content = clipboard.read();
        if (copiedMeanwhile != null) {
          await clipboard.write(copiedMeanwhile, .new(mode: copiedMeanwhile));
        }
        answers.last.complete(text);
        return (await content).metadata?.mode;
      }

      await clipboard.write('a', const .new(mode: 'a'));
      expect(await read('a', copiedMeanwhile: 'b'), 'a');
      expect(await read('b'), 'b');
      expect(await read('c', copiedMeanwhile: 'c'), 'c');
      expect(await read('x', copiedMeanwhile: 'd'), isNull);
      expect(await read('d'), 'd');
      // Another program had the clipboard since.
      expect(await read('x'), isNull);
      expect(await read('d'), isNull);
    });

    test('what belongs to a text is known before the system has it', () async {
      final written = Completer<void>();
      final clipboard = PlainTextClipboard(
        read: () async => 'a',
        write: (_) => written.future,
      );
      final writing = clipboard.write('a', const .new(mode: 'dart'));
      expect((await clipboard.read()).metadata!.mode, 'dart');
      written.complete();
      await writing;
    });

    test('the keys are those of the system', () {
      final previous = operatingSystem;
      addTearDown(() => operatingSystem = previous);
      const keys = [
        (KeyPress(.keyC, ctrlCmd: true), ClipboardAction.copy),
        (KeyPress(.keyX, ctrlCmd: true), ClipboardAction.cut),
        (KeyPress(.keyV, ctrlCmd: true), ClipboardAction.paste),
        (KeyPress(.insert, ctrlCmd: true), ClipboardAction.copy),
        (KeyPress(.delete, shift: true), ClipboardAction.cut),
        (KeyPress(.insert, shift: true), ClipboardAction.paste),
      ];
      for (final os in OperatingSystem.values) {
        operatingSystem = os;
        for (final (index, (key, action)) in keys.indexed) {
          expect(
            ClipboardAction.of(key),
            os == .macintosh && index > 2 ? null : action,
          );
        }
        for (final key in const [
          KeyPress(.keyC),
          KeyPress(.keyC, ctrlCmd: true, shift: true),
          KeyPress(.keyV, winCtrl: true),
          KeyPress(.delete),
          KeyPress(.insert),
        ]) {
          expect(ClipboardAction.of(key), isNull);
        }
      }
    });
  });
}
