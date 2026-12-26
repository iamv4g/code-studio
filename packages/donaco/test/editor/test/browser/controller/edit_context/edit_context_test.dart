import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/edit_context.dart';
import 'package:donaco/src/editor/browser/view/view_controller.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:test/test.dart';

import '../../test_code_editor.dart';

/// Types into an editor, and writes down how.
class _Delegate(final TestCodeEditor _editor) implements ICommandDelegate {
  final List<Object> calls = [];

  @override
  void type(String text) {
    calls.add(text);
    _editor.viewModel.type(text, 'keyboard');
  }

  @override
  void compositionType(
    String text, {
    required int replacePrevCharCount,
    required int replaceNextCharCount,
    required int positionDelta,
  }) {
    calls.add((
      text,
      replacePrevCharCount,
      replaceNextCharCount,
      positionDelta,
    ));
    _editor.viewModel.compositionType(
      text,
      replacePrevCharCount: replacePrevCharCount,
      replaceNextCharCount: replaceNextCharCount,
      positionDelta: positionDelta,
      source: 'keyboard',
    );
  }

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// A system with a text of its own, which only learns of others by [send].
class _System {
  TextInputState state = (text: '', selectionStart: 0, selectionEnd: 0);
  int sentCount = 0;
  int sentLength = 0;

  void send(TextInputState state) {
    this.state = state;
    sentCount++;
    sentLength += state.text.length;
  }

  /// Puts [text] in the place of what is selected, or of what is between [start]
  /// and [end].
  TextInputChange type(String text, {int? start, int? end, int? cursor}) {
    final old = state;
    final from = start ?? old.selectionStart;
    final to = end ?? start ?? old.selectionEnd;
    final selection = cursor ?? from + text.length;
    state = (
      text: old.text.replaceRange(from, to, text),
      selectionStart: selection,
      selectionEnd: selection,
    );
    return .new(
      oldText: old.text,
      start: from,
      end: to,
      text: text,
      selectionStart: selection,
      selectionEnd: selection,
    );
  }
}

void main() {
  void testInput(
    String name,
    String text,
    void Function(
      TestCodeEditor editor,
      EditContext context,
      _System system,
      _Delegate delegate,
    )
    body, {
    EditorOptions? options,
    LanguageConfiguration? configuration,
  }) => test(
    name,
    () => withTestCodeEditor(
      text,
      options: options,
      configuration: configuration,
      (editor) {
        final system = _System();
        final delegate = _Delegate(editor);
        final context = EditContext(
          editor.viewModel,
          delegate,
          send: system.send,
        )..update();
        body(editor, context, system, delegate);
      },
    ),
  );

  group('the piece of text', () {
    testInput('is the line of the cursor', 'one\ntwo\nthree', (
      editor,
      context,
      system,
      _,
    ) {
      expect(system.state, (text: 'one', selectionStart: 0, selectionEnd: 0));
      editor.position = const Position(2, 3);
      context.update();
      expect(system.state, (text: 'two', selectionStart: 2, selectionEnd: 2));
    });

    testInput('is all lines of a selection', 'one\r\ntwo\r\nthree\r\nfour', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(3, 3, 1, 2);
      context.update();
      expect(system.state, (
        text: 'one\ntwo\nthree',
        selectionStart: 1,
        selectionEnd: 10,
      ));
    });

    testInput('is that of the first cursor', 'one\ntwo', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [Selection(2, 2, 2, 2), Selection(1, 1, 1, 1)];
      context.update();
      expect(system.state.text, 'two');
    });

    testInput('is sent only if it is another', 'one', (_, context, system, _) {
      context
        ..update()
        ..update();
      expect(system.sentCount, 1);
      context
        ..reset()
        ..update();
      expect(system.sentCount, 2);
    });

    testInput('is a part of a long line', 'x' * 100000, (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 50001);
      context.update();
      expect(system.state, (
        text: 'x' * 2048,
        selectionStart: 1024,
        selectionEnd: 1024,
      ));
    });

    testInput('is only the ends of a long selection', 'x\n' * 100000, (
      editor,
      context,
      system,
      delegate,
    ) {
      editor.selection = Selection.fromRange(editor.model.fullModelRange, .ltr);
      context.update();
      expect(system.state, (
        text: 'x\n' * 1024,
        selectionStart: 0,
        selectionEnd: 2048,
      ));
      context.apply(system.type('a'));
      expect(editor.value, 'a');
      expect(system.state, (text: 'a', selectionStart: 1, selectionEnd: 1));
      expect(delegate.calls, ['a']);
    });

    testInput('does not cut a character', '😀' * 5000, (
      editor,
      context,
      system,
      _,
    ) {
      for (var column = 4001; column < 4009; column += 2) {
        editor.position = Position(1, column);
        context
          ..reset()
          ..update();
        final (:text, :selectionStart, selectionEnd: _) = system.state;
        expect(text.length.isEven && selectionStart.isEven, isTrue);
        expect(text, '😀' * (text.length ~/ 2));
      }
    });
  });

  group('typing', () {
    testInput('a letter sends nothing back', 'one', (
      editor,
      context,
      system,
      delegate,
    ) {
      for (final letter in 'two '.split('')) {
        context.apply(system.type(letter));
      }
      expect(editor.value, 'two one');
      expect(delegate.calls, ['t', 'w', 'o', ' ']);
      expect(system.sentCount, 1);
    });

    testInput('a long text in a long line sends little', 'x' * 100000, (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 50001);
      context.update();
      final before = system.sentLength;
      for (var i = 0; i < 3000; i++) {
        context.apply(system.type('a'));
      }
      expect(editor.value, '${'x' * 50000}${'a' * 3000}${'x' * 50000}');
      expect(system.sentLength - before, lessThan(5000));
    });

    testInput('Enter begins a line', 'one two', (editor, context, system, _) {
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.type('\n'));
      expect(editor.value, 'one\n two');
      expect(system.state, (text: ' two', selectionStart: 0, selectionEnd: 0));
    });

    testInput(
      'a bracket gets the second one',
      'a',
      (editor, context, system, _) {
        editor.position = const Position(1, 2);
        context
          ..update()
          ..apply(system.type('('));
        expect(editor.value, 'a()');
        expect(system.state, (text: 'a()', selectionStart: 2, selectionEnd: 2));
        context.apply(system.type(')'));
        expect(editor.value, 'a()');
        expect(system.state, (text: 'a()', selectionStart: 3, selectionEnd: 3));
      },
      configuration: const LanguageConfiguration(
        brackets: [(open: '(', close: ')')],
      ),
    );

    testInput('all cursors type', 'one\ntwo', (editor, context, system, _) {
      editor.selections = const [Selection(1, 1, 1, 2), Selection(2, 1, 2, 2)];
      context
        ..update()
        ..apply(system.type('a'));
      expect(editor.value, 'ane\nawo');
    });

    testInput('nothing changes in a read-only editor', 'one', (
      editor,
      context,
      system,
      _,
    ) {
      context.apply(system.type('a'));
      expect(editor.value, 'one');
      expect(system.state, (text: 'one', selectionStart: 0, selectionEnd: 0));
    }, options: EditorOptions(readOnly: true));
  });

  group('a replacement', () {
    testInput('of the letter before the cursor', 'cafe x', (
      editor,
      context,
      system,
      delegate,
    ) {
      // The menu of accents, after holding a key
      editor.position = const Position(1, 5);
      context
        ..update()
        ..apply(system.type('é', start: 3, end: 4));
      expect(editor.value, 'café x');
      expect(editor.position, const Position(1, 5));
      expect(delegate.calls, [('é', 1, 0, 0)]);
      expect(system.sentCount, 2);
    });

    testInput('around the cursor', 'abcdef', (
      editor,
      context,
      system,
      delegate,
    ) {
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.type('XYZ', start: 1, end: 5, cursor: 2));
      expect(editor.value, 'aXYZf');
      expect(editor.position, const Position(1, 3));
      expect(delegate.calls, [('XYZ', 2, 2, -2)]);
    });

    testInput('of a part of the selection', 'abcdef', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 2, 1, 6);
      context
        ..update()
        ..apply(system.type('X', start: 2, end: 4));
      expect(editor.value, 'abXef');
    });

    testInput('of nothing moves the cursor', 'abcdef', (
      editor,
      context,
      system,
      delegate,
    ) {
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.type('', start: 0, cursor: 1));
      expect(editor.position, const Position(1, 2));
      expect(editor.value, 'abcdef');
      context.apply(system.type('', start: 1));
      expect(delegate.calls, [('', 0, 0, -2)]);
    });

    testInput('of nothing types nothing that was selected before', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 1, 1, 2);
      context.update();
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.type('', start: 0, cursor: 1));
      expect(editor.value, 'abc');
      expect(editor.position, const Position(1, 2));
    });

    testInput('deletes', 'abcdef', (editor, context, system, _) {
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.type('', start: 1, end: 3));
      expect(editor.value, 'adef');
      expect(editor.position, const Position(1, 2));
      editor.selection = const Selection(1, 2, 1, 4);
      context
        ..update()
        ..apply(system.type(''));
      // As upstream, which types nothing here. The system hears that it stays.
      expect(editor.value, 'adef');
      expect(system.state, (text: 'adef', selectionStart: 1, selectionEnd: 3));
    });
  });

  // Flutter leaves out what was selected already.
  group('a shortened change', () {
    TextInputChange shorten(TextInputChange change, String selected) => .new(
      oldText: change.oldText,
      start: change.start + selected.length,
      end: change.start + selected.length,
      text: change.text.substring(selected.length),
      selectionStart: change.selectionStart,
      selectionEnd: change.selectionEnd,
    );

    testInput('types all of the text at each cursor', 'one two', (
      editor,
      context,
      system,
      delegate,
    ) {
      editor.selections = const [Selection(1, 1, 1, 2), Selection(1, 5, 1, 6)];
      context
        ..update()
        ..apply(shorten(system.type('or'), 'o'));
      expect(editor.value, 'orne orwo');
      expect(delegate.calls, ['or']);
    });

    testInput('of the same text types it', 'one two', (
      editor,
      context,
      system,
      delegate,
    ) {
      editor.selections = const [Selection(1, 1, 1, 2), Selection(1, 5, 1, 6)];
      context
        ..update()
        ..apply(shorten(system.type('o'), 'o'));
      expect(editor.value, 'one owo');
      expect(delegate.calls, ['o']);
      expect(editor.selection, const Selection(1, 2, 1, 2));
    });

    testInput('that comes late too', 'one two', (editor, context, system, _) {
      editor.selection = const Selection(1, 1, 1, 2);
      context.update();
      final change = shorten(system.type('or'), 'o');
      editor.position = const Position(1, 8);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'one twoor');
    });
  });

  // The system has not heard yet of what a program or a key has changed.
  group('a change that comes late', () {
    testInput('types a letter where the cursor is now', 'one\ntwo', (
      editor,
      context,
      system,
      _,
    ) {
      final change = system.type('a');
      editor.position = const Position(2, 4);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'one\ntwoa');
      expect(system.state, (text: 'twoa', selectionStart: 4, selectionEnd: 4));
    });

    testInput('types also if only the cursor has moved', 'one', (
      editor,
      context,
      system,
      _,
    ) {
      final change = system.type('a');
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'onea');
    });

    testInput('types in the place of what was selected', 'one two', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 1, 1, 4);
      context.update();
      final change = system.type('a');
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), '// '),
      ]);
      context
        ..update()
        ..apply(change);
      expect(editor.value, '// a two');
    });

    testInput('replaces nothing', 'cafe', (editor, context, system, delegate) {
      editor.position = const Position(1, 5);
      context.update();
      final change = system.type('é', start: 3, end: 4);
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), 'the '),
      ]);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'the cafe');
      expect(delegate.calls, isEmpty);
      expect(system.state, (
        text: 'the cafe',
        selectionStart: 8,
        selectionEnd: 8,
      ));
    });

    testInput('keeps the order of keys and letters', 'tie', (
      editor,
      context,
      system,
      _,
    ) {
      // A program for Vietnamese: Backspace, which is a command, and then a text
      editor.position = const Position(1, 4);
      context.update();
      for (final (backspaces, text) in [(1, 'ê'), (0, 'n'), (2, 'ến')]) {
        for (var i = 0; i < backspaces; i++) {
          final Position(:lineNumber, :column) = editor.position;
          editor.model.applyEdits([
            SingleEditOperation.replace(
              Range(lineNumber, column - 1, lineNumber, column),
              '',
            ),
          ]);
          context.update();
        }
        context.apply(system.type(text));
      }
      expect(editor.value, 'tiến');
      expect(editor.position, const Position(1, 5));
    });
  });
}
