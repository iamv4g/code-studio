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

  /// The time for the editor, in milliseconds.
  int time = 0;

  void send(TextInputState state) {
    this.state = state;
    sentCount++;
    sentLength += state.text.length;
  }

  /// Moves the cursor and changes no text.
  TextInputChange move(int cursor) {
    state = (text: state.text, selectionStart: cursor, selectionEnd: cursor);
    return .new(
      oldText: state.text,
      start: 0,
      end: 0,
      text: '',
      selectionStart: cursor,
      selectionEnd: cursor,
    );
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

/// How the Telex of macOS types some words, as recorded from Flutter's engine. It
/// composes nothing: a letter that changes the word replaces what is before the
/// cursor, of which the number tells how much.
const _kWords = <String, List<Object>>{
  'tiếng': ['t', 'i', 'e', (3, 'tiê'), 'n', (4, 'tiến'), 'g'],
  'Việt': ['V', 'i', 'e', (3, 'Viê'), (3, 'Việ'), 't'],
  'có': ['c', 'o', (2, 'có')],
  'đường': ['d', (1, 'đ'), 'u', 'o', (3, 'đươ'), 'n', 'g', (5, 'đường')],
  'nghiêng': ['n', 'g', 'h', 'i', 'e', (5, 'nghiê'), 'n', 'g'],
  'thuở': ['t', 'h', 'u', 'o', (4, 'thuơ'), (4, 'thuở')],
  'ấy': ['a', (1, 'â'), 'y', (2, 'ấy')],
  'nguyễn': ['n', 'g', 'u', 'y', 'e', (5, 'nguyê'), 'n', (6, 'nguyễn')],
  'được': ['d', 'u', (2, 'đu'), 'o', (3, 'đươ'), (3, 'đượ'), 'c'],
  'trường': ['t', 'r', 'u', 'o', (4, 'trươ'), 'n', 'g', (6, 'trường')],
  'người': ['n', 'g', 'u', 'o', (4, 'ngươ'), 'i', (5, 'người')],
  'rồi': ['r', 'o', (2, 'rô'), 'i', (3, 'rồi')],
  // The mark is taken back.
  'as': ['a', (1, 'á'), (1, 'as')],
};

extension on _System {
  /// Types the words of [text] with [context] as Telex does, and all between them
  /// letter by letter.
  void telex(EditContext context, String text) {
    for (final match in RegExp(
      r'\p{L}+|\P{L}',
      unicode: true,
    ).allMatches(text)) {
      final word = match[0]!;
      for (final it in _kWords[word] ?? word.split('')) {
        change(context, it);
      }
    }
  }

  void change(EditContext context, Object change) =>
      context.apply(switch (change) {
        (final int count, final String text) => type(
          text,
          start: state.selectionEnd - count,
          end: state.selectionEnd,
        ),
        _ => type(change as String),
      });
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
          now: () => system.time,
        )..update();
        body(editor, context, system, delegate);
      },
    ),
  );

  group('Telex', () {
    late OperatingSystem previous;
    setUp(() {
      previous = operatingSystem;
      operatingSystem = .macintosh;
    });
    tearDown(() => operatingSystem = previous);

    for (final text in [
      'đường nghiêng thuở ấy',
      'nguyễn được trường người',
      'tiếng Việt có, as',
      'được\nrồi',
    ]) {
      testInput('types "$text" and sends nothing back', '', (
        editor,
        context,
        system,
        _,
      ) {
        system.telex(context, text);
        expect(editor.value, text);
        expect(system.state.selectionEnd, system.state.text.length);
        expect(system.sentCount, text.contains('\n') ? 2 : 1);
      });
    }

    testInput('is undone and done again by words', '', (
      editor,
      context,
      system,
      _,
    ) {
      system.telex(context, 'tiếng Việt có');
      for (final text in ['tiếng Việt', 'tiếng', '']) {
        editor.model.undo();
        context.update();
        expect(editor.value, text);
      }
      for (final text in ['tiếng', 'tiếng Việt']) {
        editor.model.redo();
        context.update();
        expect(editor.value, text);
      }
      system.telex(context, ' ấy');
      expect(editor.value, 'tiếng Việt ấy');
    });

    for (final (place, first, second, text) in [
      (
        'in another line',
        const Selection(1, 4, 1, 4),
        const Selection(2, 1, 2, 1),
        'onetiếng Việt two\ntiếng Việtthree',
      ),
      (
        'behind the first one',
        const Selection(1, 1, 1, 1),
        const Selection(1, 8, 1, 8),
        'tiếng Việtone twotiếng Việt\nthree',
      ),
      (
        'in front of the first one',
        const Selection(1, 8, 1, 8),
        const Selection(1, 1, 1, 1),
        'tiếng Việtone twotiếng Việt\nthree',
      ),
    ]) {
      testInput('types at a second cursor $place', 'one two\nthree', (
        editor,
        context,
        system,
        _,
      ) {
        editor.selections = [first, second];
        context.update();
        system.telex(context, 'tiếng Việt');
        expect(editor.value, text);
      });
    }

    for (final selected in ['one', 'tone', 'tiếng']) {
      testInput('types over the selected "$selected"', '$selected two', (
        editor,
        context,
        system,
        _,
      ) {
        editor.selection = Selection(1, 1, 1, selected.length + 1);
        context.update();
        system.telex(context, 'tiếng');
        expect(editor.value, 'tiếng two');
        editor.model.undo();
        expect(editor.value, '$selected two');
      });
    }

    testInput(
      'types between brackets that are closed by themselves',
      '',
      configuration: const LanguageConfiguration(
        autoClosingPairs: [AutoClosingPairConditional(open: '(', close: ')')],
      ),
      (editor, context, system, _) {
        system.telex(context, '(tiếng');
        expect(editor.value, '(tiếng)');
        system.telex(context, ')');
        expect(editor.value, '(tiếng)');
        expect(editor.position, const Position(1, 8));
      },
    );

    testInput('knows only the letters since the last Backspace', '', (
      editor,
      context,
      system,
      _,
    ) {
      system.telex(context, 'Tii');
      editor.model.applyEdits([
        const SingleEditOperation.delete(Range(1, 3, 1, 4)),
      ]);
      context.update();
      for (final it in ['e', (1, 'ê'), 'n', (2, 'ến'), 'g']) {
        system.change(context, it);
      }
      expect(editor.value, 'Tiếng');
    });
  });

  group('two spaces behind a word', () {
    late OperatingSystem previous;
    setUp(() => previous = operatingSystem);
    tearDown(() => operatingSystem = previous);

    testInput('are no full stop on macOS', 'x\ny', (
      editor,
      context,
      system,
      _,
    ) {
      operatingSystem = .macintosh;
      editor.selections = const [Selection(1, 2, 1, 2), Selection(2, 2, 2, 2)];
      context.update();
      system
        ..change(context, ' ')
        ..change(context, (1, '. '));
      expect(editor.value, 'x  \ny  ');
      // The system hears of it, and goes on from there.
      expect(system.state, (text: 'x  ', selectionStart: 3, selectionEnd: 3));
      system.change(context, '=');
      expect(editor.value, 'x  =\ny  =');
    });

    testInput('are none when the second comes late', 'x', (
      editor,
      context,
      system,
      _,
    ) {
      operatingSystem = .macintosh;
      editor.position = const Position(1, 2);
      context.update();
      system.change(context, ' ');
      final late = system.type('. ', start: 1, end: 2);
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), '-'),
      ]);
      context
        ..update()
        ..apply(late);
      expect(editor.value, '-x  ');
    });

    for (final (name, text, selection, result) in [
      ('selected', 'a b', const Selection(1, 2, 1, 3), 'a. b'),
      ('in what is selected', 'a b', const Selection(1, 1, 1, 4), 'a. b'),
      ('away from the cursor', 'a b c', const Selection(1, 6, 1, 6), 'a. b c'),
      (
        'in a long selection',
        'a b\n' * 3000,
        const Selection(1, 1, 3000, 1),
        'a b\n' * 3000,
      ),
    ]) {
      testInput('are not meant when the space is $name', text, (
        editor,
        context,
        system,
        _,
      ) {
        operatingSystem = .macintosh;
        editor.selection = selection;
        context
          ..update()
          ..apply(system.type('. ', start: 1, end: 2));
        expect(editor.value, result);
      });
    }

    testInput('are what the system says for another text or system', 'x y', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 3);
      context.update();
      operatingSystem = .linux;
      system.change(context, (1, '. '));
      expect(editor.value, 'x. y');
      operatingSystem = .macintosh;
      // Another text in the place of the space, or the same one in that of a sign
      system.change(context, (1, '-'));
      expect(editor.value, 'x.-y');
      system.change(context, (1, '. '));
      expect(editor.value, 'x.. y');
      system.change(context, (1, '! '));
      expect(editor.value, 'x..! y');
      // The cursor is not behind it.
      context.apply(system.type('. ', start: 4, end: 5, cursor: 5));
      expect(editor.value, 'x..!. y');
    });
  });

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

    // Of a line the system gets 2048 characters before the cursor and not one more.
    for (final (column, shown) in [(2049, 2048), (2050, 1024)]) {
      testInput('has $shown characters before column $column', 'x' * 5000, (
        editor,
        context,
        system,
        _,
      ) {
        editor.position = Position(1, column);
        context
          ..reset()
          ..update();
        expect(system.state.selectionStart, shown);
      });
    }

    testInput('stays where it is while the cursor moves in it', 'x' * 100000, (
      editor,
      context,
      system,
      _,
    ) {
      // How far the cursor moves, and what is then before and after it
      for (final (distance, before, after) in [
        (10, 1034, 1014),
        (-10, 1014, 1034),
        (-768, 256, 1792),
        (-769, 1024, 1793),
        (768, 1792, 256),
        (769, 1793, 1024),
        (1024, 2048, 1024),
        (1025, 1024, 1024),
      ]) {
        editor.position = const Position(1, 50001);
        context
          ..reset()
          ..update();
        editor.position = Position(1, 50001 + distance);
        context.update();
        expect(system.state, (
          text: 'x' * (before + after),
          selectionStart: before,
          selectionEnd: before,
        ), reason: 'after $distance');
      }
    });

    for (final (length, value) in [
      (2048, '${'x' * 5}y${'x' * 4994}'),
      (2049, 'x' * 5000),
    ]) {
      testInput('has all or the ends of $length selected', 'x' * 5000, (
        editor,
        context,
        system,
        _,
      ) {
        editor.selection = Selection(1, length + 1, 1, 1);
        context
          ..reset()
          ..update();
        expect(system.state.selectionEnd, 2048);
        // Where that is in the text is only known if the system has all of it.
        context.apply(system.type('y', start: 5, end: 6));
        expect(editor.value, value);
      });
    }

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
      final count = system.sentCount;
      context.apply(system.type('a'));
      expect(editor.value, 'a');
      expect(system.state, (text: 'a', selectionStart: 1, selectionEnd: 1));
      expect(system.sentCount, count);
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

    for (final (column, start, end, text, cursor, expected, newColumn) in [
      // Dictation and the list of accents replace a word that the cursor has left.
      (8, 0, 3, 'ONE', 7, 'ONE two', 8),
      (8, 0, 3, 'O', 1, 'O two', 2),
      (8, 0, 4, '', 3, 'two', 4),
      (1, 4, 7, 'TWO', 7, 'one TWO', 8),
      (1, 4, 7, 'TWO', 0, 'one TWO', 1),
      (1, 3, 7, '', 0, 'one', 1),
      (4, 5, 6, 'ww', 7, 'one twwo', 8),
      (4, 5, 5, 'x', 6, 'one txwo', 7),
    ]) {
      testInput(
        'away from the cursor leaves what is between: $start to $end is "$text"',
        'one two',
        (editor, context, system, _) {
          editor.position = Position(1, column);
          context.update();
          final count = system.sentCount;
          context.apply(
            system.type(text, start: start, end: end, cursor: cursor),
          );
          expect(editor.value, expected);
          expect(editor.position, Position(1, newColumn));
          expect(system.sentCount, count);
        },
      );
    }

    testInput('that Flutter shortens at the cursor', 'baaa a', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 4);
      context
        ..update()
        // "ab" in the place of the last "a"
        ..apply(system.type('b', start: 4));
      expect(editor.value, 'baaab a');
    });

    testInput('of a letter that was typed over the same letter', 'cafe', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 4, 1, 5);
      context.update();
      system.type('e');
      context
        ..apply(
          const TextInputChange(
            oldText: 'cafe',
            start: 4,
            end: 4,
            text: '',
            selectionStart: 4,
            selectionEnd: 4,
          ),
        )
        ..apply(system.type('é', start: 3, end: 4));
      expect(editor.value, 'café');
    });

    testInput('in the middle of a long selection changes nothing', 'x' * 9000, (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 1, 1, 9001);
      context
        ..update()
        ..apply(system.type('y', start: 5, end: 6));
      expect(editor.value, 'x' * 9000);
      expect(system.state.text, 'x' * 2048);
      context.apply(system.type('', start: 0, cursor: 2048));
      expect(editor.value, 'x' * 9000);
      expect(system.state.selectionEnd, 2048);
      // From its begin, and up to its end
      context.apply(system.type('', start: 0, end: 5));
      expect(editor.value, 'x' * 9000);
      context.apply(system.type('', start: 5, end: 2048, cursor: 0));
      expect(editor.value, 'x' * 9000);
      context.apply(system.type('y'));
      expect(editor.value, 'y');
    });

    testInput('beyond a long selection changes no other place', 'x\n' * 9000, (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [
        Selection(1, 2, 8000, 1),
        Selection(9000, 2, 9000, 2),
      ];
      context
        ..update()
        ..apply(system.type('y', start: 0, end: 2049));
      expect(editor.value, 'x\n' * 9000);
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

    testInput('that selects from the cursor on moves it behind that', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      system.state = (text: 'abc', selectionStart: 0, selectionEnd: 2);
      context.apply(
        const TextInputChange(
          oldText: 'abc',
          start: 0,
          end: 0,
          text: '',
          selectionStart: 0,
          selectionEnd: 2,
        ),
      );
      expect(editor.selection, const Selection(1, 3, 1, 3));
      expect(system.state, (text: 'abc', selectionStart: 2, selectionEnd: 2));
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

    testInput('is also the same letter in the middle', 'cafe', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 4, 1, 5);
      context.update();
      context
        ..apply(system.move(4))
        ..apply(system.type('x'));
      expect(editor.value, 'cafex');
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

  // The engine does not say what it has done, and tells the whole new text.
  group('a change on Linux', () {
    setUp(() {
      final previous = operatingSystem;
      operatingSystem = .linux;
      addTearDown(() => operatingSystem = previous);
    });

    TextInputChange tell(
      _System system,
      TextInputState state, [
      int start = 0,
    ]) {
      final oldText = system.state.text;
      system.state = state;
      return .new(
        oldText: oldText,
        start: start,
        end: start,
        text: state.text,
        selectionStart: state.selectionStart,
        selectionEnd: state.selectionEnd,
      );
    }

    testInput('deletes before the cursor', 'let tie b', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 8);
      context
        ..update()
        ..apply(
          tell(system, (text: 'let ti b', selectionStart: 6, selectionEnd: 6)),
        )
        ..apply(system.type('ê'));
      expect(editor.value, 'let tiê b');
      expect(editor.position, const Position(1, 8));
    });

    testInput('deletes late, when the cursor is further left', 'let tie b', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 8);
      context.update();
      final changes = [
        tell(system, (text: 'let ti b', selectionStart: 6, selectionEnd: 6)),
        system.type('ê'),
      ];
      editor.position = const Position(1, 3);
      context.update();
      changes.forEach(context.apply);
      expect(editor.value, 'let tiê b');
    });

    testInput('deletes behind the cursor', 'abc', (editor, context, system, _) {
      context.apply(
        tell(system, (text: 'bc', selectionStart: 0, selectionEnd: 0)),
      );
      expect(editor.value, 'bc');
    });

    testInput('deletes the same at each cursor', 'baa\nxyz', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [Selection(1, 2, 1, 2), Selection(2, 2, 2, 2)];
      context
        ..update()
        ..apply(tell(system, (text: 'ba', selectionStart: 1, selectionEnd: 1)));
      expect(editor.value, 'ba\nxz');
    });

    testInput('deletes the whole line', 'abc', (editor, context, system, _) {
      editor.position = const Position(1, 4);
      context.update();
      system.time += 1001;
      context.apply(
        tell(system, (text: '', selectionStart: 0, selectionEnd: 0)),
      );
      expect(editor.value, '');
    });

    // Another change names its place, and means it.
    for (final (start, column, value) in [(0, 2, 'bc'), (1, 2, 'ac')]) {
      testInput('is a deletion of what it names, at $start', 'abc', (
        editor,
        context,
        system,
        _,
      ) {
        editor.position = Position(1, column);
        context
          ..update()
          ..apply(system.type('', start: start, end: start + 1));
        expect(editor.value, value);
      });
    }

    testInput('is a text like the line, typed at its begin', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 4);
      context.update();
      system.time += 1001;
      context.apply(system.type('abc', start: 0));
      expect(editor.value, 'abcabc');
    });

    testInput('is Home or End, for which the editor has commands', 'one two', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 3);
      context.update();
      for (final (cursor, start) in [(7, 2), (0, 2)]) {
        context.apply(
          tell(system, (
            text: 'one two',
            selectionStart: cursor,
            selectionEnd: cursor,
          ), start),
        );
        expect(editor.value, 'one two');
        expect(editor.position, const Position(1, 3));
        expect(system.state.selectionEnd, 2);
      }
    });

    testInput('is End with a whole line selected', 'one\ntwo', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [Selection(2, 1, 2, 4), Selection(1, 1, 1, 4)];
      context.update();
      context.apply(system.move(3));
      expect(editor.value, 'one\ntwo');
      expect(system.state.selectionStart, 0);
      expect(system.state.selectionEnd, 3);
    });

    for (final (name, text) in [('a', 'one'), ('a short', 'a')]) {
      testInput('is Home with $name line selected', text, (
        editor,
        context,
        system,
        _,
      ) {
        final selection = Selection(1, 1, 1, text.length + 1);
        editor.selection = selection;
        context
          ..update()
          ..apply(system.move(0));
        expect(editor.value, text);
        expect(editor.selection, selection);
      });
    }

    testInput('is the only letter of a line typed over itself', 'a', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 1, 1, 2);
      context
        ..update()
        ..apply(system.move(1))
        ..apply(system.type('x'));
      expect(editor.value, 'ax');
    });

    for (final line in ['abc def', 'a']) {
      testInput('is a move to where the cursor is behind "$line"', line, (
        editor,
        context,
        system,
        _,
      ) {
        editor.position = Position(1, line.length + 1);
        context
          ..update()
          // The engine sends it when a composition ends.
          ..apply(system.move(line.length))
          ..apply(system.type('x'));
        expect(editor.value, '${line}x');
      });
    }

    for (final (line, before, now, word, value) in const [
      ('abc def', 8, 1, 'abc', 'abcabc def'),
      ('abcd', 3, 1, 'ad', 'adabcd'),
    ]) {
      testInput('is the word "$word" at the begin of "$line"', line, (
        editor,
        context,
        system,
        _,
      ) {
        for (final column in [before, now]) {
          editor.position = Position(1, column);
          context.update();
        }
        context.apply(system.type(word));
        expect(editor.value, value);
      });
    }

    testInput('deletes late, and not next to the cursor', 'abcde', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 2);
      context.update();
      final change = tell(system, (
        text: 'abde',
        selectionStart: 1,
        selectionEnd: 1,
      ));
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'abde');
    });

    testInput('is no deletion when nothing has changed', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      context.apply(system.move(0));
      expect(editor.value, 'abc');
    });

    testInput('is typed late, though it looks like a deletion', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      final change = system.type('ab');
      editor.position = const Position(1, 2);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'aabbc');
    });

    testInput('is Home with the first word selected', 'one two', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 1, 1, 4);
      context.update();
      // Home, of which Flutter leaves out the common begin
      context.apply(system.type(' two', start: 3, cursor: 0));
      expect(editor.value, 'one two');
      expect(editor.selection, const Selection(1, 1, 1, 4));
    });

    testInput('deletes at the end of the line', 'let tie', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 8);
      context
        ..update()
        ..apply(
          tell(system, (text: 'let ti', selectionStart: 6, selectionEnd: 6)),
        )
        ..apply(system.type('ê'));
      expect(editor.value, 'let tiê');
    });

    testInput('deletes the only letter of a line', 'a', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 2);
      context.update();
      context
        ..apply(tell(system, (text: '', selectionStart: 0, selectionEnd: 0)))
        ..apply(system.type('á'));
      expect(editor.value, 'á');
    });

    for (final (letter, line) in [
      ('/', '/'),
      ('a', 'abc'),
      (' ', ' '),
      ('😀', '😀'),
    ]) {
      testInput('is "$letter" typed before "$line"', line, (
        editor,
        context,
        system,
        _,
      ) {
        context.apply(system.type(letter));
        expect(editor.value, '$letter$line');
        expect(system.state.text, '$letter$line');
      });
    }

    testInput('is End at the begin of a line', 'one two', (
      editor,
      context,
      system,
      _,
    ) {
      context.apply(system.type('one two'));
      expect(editor.value, 'one two');
      editor.selection = const Selection(1, 1, 1, 4);
      context
        ..update()
        ..apply(system.type(' two', start: 3));
      expect(editor.value, 'one two');
      expect(editor.selection, const Selection(1, 1, 1, 4));
    });

    for (final (line, before, now, letter, value) in const [
      ('()', Selection(1, 1, 1, 2), Selection(1, 2, 1, 2), ')', '()x)'),
      ('abc', Selection(1, 1, 1, 3), Selection(1, 3, 1, 3), 'c', 'abcxc'),
    ]) {
      testInput('is "$letter" in "$line" and not End from before', line, (
        editor,
        context,
        system,
        _,
      ) {
        editor.selection = before;
        context.update();
        editor.selection = now;
        context
          ..update()
          ..apply(system.type(letter))
          ..apply(system.type('x'));
        expect(editor.value, value);
      });
    }

    testInput('is a letter over itself after more was selected', 'ab', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 1, 1, 3);
      context.update();
      editor.selection = const Selection(1, 2, 1, 3);
      context
        ..update()
        ..apply(system.move(2))
        ..apply(system.type('x'));
      expect(editor.value, 'abx');
    });

    testInput('is a late End', 'one two', (editor, context, system, _) {
      editor.position = const Position(1, 3);
      context.update();
      final change = system.type('one two', cursor: 7);
      editor.position = const Position(1, 1);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'one two');
      expect(system.state.text, 'one two');
    });

    testInput('is End for a text that has changed since', 'one two', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 3);
      context.update();
      final change = system.type('one two', cursor: 7);
      editor.model.setValue('other');
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'other');
      expect(system.state.text, 'other');
    });

    testInput('is a letter that is typed late at the begin', 'abc def ghi', (
      editor,
      context,
      system,
      _,
    ) {
      final change = system.type('a');
      editor.position = const Position(1, 5);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'abc adef ghi');
    });

    testInput('is a late move to the begin', 'abc def', (
      editor,
      context,
      system,
      _,
    ) {
      final change = system.move(0);
      for (final column in [5, 8]) {
        editor.position = Position(1, column);
        context
          ..update()
          ..apply(change);
        expect(editor.value, 'abc def');
      }
    });

    testInput('is a move from the middle to the begin', 'abc def', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 5);
      context.update();
      system.time += 1001;
      context.apply(system.move(0));
      expect(editor.value, 'abc def');
      expect(editor.position, const Position(1, 1));
    });

    testInput('is no deletion on another system', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      operatingSystem = .macintosh;
      final change = system.type('ab');
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'abcab');
    });

    testInput('deletes behind the cursor, not next to it', 'abcde', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 2);
      context
        ..update()
        ..apply(
          tell(system, (text: 'abde', selectionStart: 1, selectionEnd: 1)),
        );
      expect(editor.value, 'abde');
      expect(editor.position, const Position(1, 2));
      expect(system.state.selectionEnd, 1);
    });

    testInput('deletes nothing in a text that is another one now', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 4);
      context.update();
      final change = tell(system, (
        text: 'ab',
        selectionStart: 2,
        selectionEnd: 2,
      ));
      editor.model.setValue('other');
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'other');
      // The state is not known any more, only its form is.
      context.reset();
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'other');
    });

    testInput('is a text that is typed', 'one', (editor, context, system, _) {
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.type('one'))
        ..apply(system.type('e'));
      expect(editor.value, 'oneonee');
    });
  });

  // The system has not heard yet of what a program or a key has changed.
  group('a change that comes late', () {
    testInput('is an accent for a letter that was selected before', 'cafe', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 4, 1, 5);
      context.update();
      editor.position = const Position(1, 5);
      context
        ..update()
        ..apply(system.type('é', start: 3, end: 4));
      expect(editor.value, 'café');
    });

    testInput('is typed over what was selected two states ago', 'one two', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 1, 1, 4);
      context.update();
      final change = system.type('a');
      for (final column in [4, 8]) {
        editor.position = Position(1, column);
        context.update();
      }
      context.apply(change);
      expect(editor.value, 'one twoa');
    });

    testInput('is typed over what is selected now', 'one two', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 1, 1, 4);
      context.update();
      final change = system.type('a');
      editor.selection = const Selection(1, 4, 1, 8);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'onea');
    });

    for (final (wait, value) in [(1000, 'one twoa'), (1001, 'a two')]) {
      testInput('comes $wait ms after another state', 'one two', (
        editor,
        context,
        system,
        _,
      ) {
        editor.selection = const Selection(1, 1, 1, 4);
        context.update();
        // How long the state was there says nothing.
        system.time += 5000;
        final change = system.type('a');
        editor.position = const Position(1, 8);
        context.update();
        system.time += wait;
        context.apply(change);
        expect(editor.value, value);
      });
    }

    testInput('is not late when nothing else came', 'one two', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 1, 1, 4);
      context.update();
      system.time += 5000;
      context
        ..apply(system.move(3))
        ..apply(system.type('x'));
      expect(editor.value, 'onex two');
    });

    testInput('replaces what a program has moved', ' one two', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 2, 1, 5);
      context.update();
      system.time += 5000;
      final change = system.type('a');
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: '// '),
      ]);
      context
        ..update()
        ..apply(change);
      expect(editor.value, '//  a two');
    });

    testInput('is a line typed over itself, but on Linux', 'one', (
      editor,
      context,
      system,
      _,
    ) {
      final previous = operatingSystem;
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = previous);
      editor.selection = const Selection(1, 1, 1, 4);
      context
        ..update()
        ..apply(system.move(3));
      expect(editor.selection, const Selection(1, 4, 1, 4));
    });

    testInput('only moves the cursor in a long selection', 'x\n' * 9000, (
      editor,
      context,
      system,
      _,
    ) {
      final previous = operatingSystem;
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = previous);
      const selection = Selection(1, 2, 9001, 1);
      editor.selection = selection;
      context.update();
      context.apply(system.move(system.state.selectionEnd));
      expect(editor.value, 'x\n' * 9000);
      expect(editor.selection, selection);
    });

    testInput('is late for each state by its own time', 'one two', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 1, 1, 4);
      context.update();
      final change = system.type('a');
      for (final column in [8, 7]) {
        editor.position = Position(1, column);
        context.update();
        system.time += 600;
      }
      context.apply(change);
      // It is no typing any more, but a replacement as an input method makes it.
      expect(editor.value, 'a two');
    });

    testInput(
      'leaves a long selection alone when it is elsewhere',
      'x\n' * 9000,
      (editor, context, system, _) {
        const selection = Selection(1, 2, 9001, 1);
        editor.selection = selection;
        context
          ..update()
          ..apply(system.type('a', start: 0));
        expect(editor.value, 'x\n' * 9000);
        expect(editor.selection, selection);
      },
    );

    testInput('is followed by more, with the same letters', 'aa', (
      editor,
      context,
      system,
      _,
    ) {
      // On Linux it can also be a deletion, which is more likely there.
      final previous = operatingSystem;
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = previous);
      final changes = [system.type('a'), system.type('b')];
      editor.position = const Position(1, 3);
      context.update();
      changes.forEach(context.apply);
      expect(editor.value, 'aaab');
    });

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

    testInput('types also after many moves of the cursor', 'one two', (
      editor,
      context,
      system,
      _,
    ) {
      final change = system.type('a');
      for (var column = 2; column <= 8; column++) {
        editor.position = Position(1, column);
        context.update();
      }
      context.apply(change);
      expect(editor.value, 'one twoa');
      expect(system.state.text, 'one twoa');
    });

    for (final (count, value) in [(7, 'on two'), (8, 'one two')]) {
      testInput('is known or not after $count more states', 'one two', (
        editor,
        context,
        system,
        _,
      ) {
        editor.selection = const Selection(1, 1, 1, 4);
        context.update();
        final change = system.type('on');
        for (var i = 0; i < count; i++) {
          editor.position = Position(1, 5 + i % 2);
          context.update();
        }
        editor.selection = const Selection(1, 1, 1, 4);
        context.apply(change);
        expect(editor.value, value);
      });
    }

    testInput('types also when its state is forgotten', 'one', (
      editor,
      context,
      system,
      _,
    ) {
      final change = system.type('a');
      for (var i = 0; i < 20; i++) {
        editor.model.applyEdits([
          SingleEditOperation.insert(const Position(1, 1), '$i,'),
        ]);
        context.update();
      }
      final value = editor.value;
      context.apply(change);
      expect(editor.value, '${value.substring(0, value.length - 3)}aone');
    });

    testInput('types what begins what was selected', 'to be', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 1, 1, 3);
      context.update();
      system.type('t');
      editor.position = const Position(1, 6);
      context
        ..update()
        ..apply(
          const TextInputChange(
            oldText: 'to be',
            start: 1,
            end: 2,
            text: '',
            selectionStart: 1,
            selectionEnd: 1,
          ),
        );
      expect(editor.value, 'to bet');
      expect(system.state.text, 'to bet');
    });

    testInput('gives the system its text again', 'one', (
      editor,
      context,
      system,
      _,
    ) {
      // Another letter in the place of the one that the system has
      final change = system.type('a');
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), 'b'),
      ]);
      editor.position = const Position(1, 1);
      context
        ..update()
        ..apply(change);
      expect(system.state.text, editor.value);
      expect(system.state.selectionEnd, editor.position.column - 1);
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
