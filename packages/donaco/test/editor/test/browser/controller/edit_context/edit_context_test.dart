import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/edit_context.dart';
import 'package:donaco/src/editor/browser/view/view_controller.dart';
import 'package:donaco/src/editor/common/cursor/cursor_type_edit_operations.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:test/test.dart';

import '../../test_code_editor.dart';

/// Types into an editor, and writes down how.
class _Delegate(final TestCodeEditor _editor) implements ICommandDelegate {
  final List<Object> calls = [];

  /// What a listener to the end of a composition does.
  void Function()? whenEnded;

  @override
  void startComposition() {
    calls.add('start');
    _editor.viewModel.startComposition();
  }

  @override
  void endComposition() {
    calls.add('end');
    _editor.viewModel.endComposition('keyboard');
    whenEnded?.call();
  }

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
    ReplacedText? replaced,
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
      replaced: replaced,
      source: 'keyboard',
    );
  }

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Events(final List<ViewEvent> _events) extends ViewEventHandler {
  @override
  void handleEvents(List<ViewEvent> events) => _events.addAll(events);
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

  /// Replaces what is between [start] and [end], and selects something else.
  TextInputChange replace(
    int start,
    int end,
    String text,
    int selectionStart,
    int selectionEnd,
  ) {
    final oldText = state.text;
    state = (
      text: oldText.replaceRange(start, end, text),
      selectionStart: selectionStart,
      selectionEnd: selectionEnd,
    );
    return .new(
      oldText: oldText,
      start: start,
      end: end,
      text: text,
      selectionStart: selectionStart,
      selectionEnd: selectionEnd,
    );
  }

  /// How often the input method was stopped.
  int stopCount = 0;
  void stop() => stopCount++;

  final List<void Function()> _later = [];
  void runLater(void Function() callback) => _later.add(callback);

  /// Tells no more of the last key.
  void settle() {
    final callbacks = _later.toList();
    _later.clear();
    for (final callback in callbacks) {
      callback();
    }
  }

  OffsetRange? _composing;

  /// Composes [text] in the place of what is composed or selected. The cursor is
  /// behind [cursor] characters of it, or [selected] is selected. It can begin
  /// [over] other characters.
  TextInputChange compose(
    String text, {
    int? cursor,
    OffsetRange? selected,
    OffsetRange? over,
  }) {
    final old = state;
    final OffsetRange(:start, :endExclusive) =
        over ?? _composing ?? OffsetRange(old.selectionStart, old.selectionEnd);
    final part = selected ?? OffsetRange.emptyAt(cursor ?? text.length);
    state = (
      text: old.text.replaceRange(start, endExclusive, text),
      selectionStart: start + part.start,
      selectionEnd: start + part.endExclusive,
    );
    // On Windows and Linux the selection goes, and that is not told.
    final isBegin = over == null && _composing == null;
    final end = isBegin && operatingSystem != .macintosh ? start : endExclusive;
    // The engine for Linux does not tell that nothing is composed yet.
    _composing = operatingSystem == .linux && text.isEmpty
        ? null
        : OffsetRange.ofStartAndLength(start, text.length);
    // The engine for macOS names only the part that was chosen.
    final (from, to) =
        operatingSystem == .macintosh &&
            over == null &&
            old.selectionStart < old.selectionEnd
        ? (old.selectionStart, old.selectionEnd)
        : (start, end);
    // Flutter names nothing when the text stays the same.
    final isSame = old.text.replaceRange(from, to, text) == old.text;
    return .new(
      oldText: old.text,
      start: isSame ? 0 : from,
      end: isSame ? 0 : to,
      text: isSame ? '' : text,
      selectionStart: state.selectionStart,
      selectionEnd: state.selectionEnd,
      composing: _composing,
    );
  }

  /// Ends what is composed with [text], or leaves it as it is.
  TextInputChange commit([String? text]) {
    // The engine for macOS names all of it then.
    if (_composing case OffsetRange(:final start) when text != null) {
      state = (text: state.text, selectionStart: start, selectionEnd: start);
    }
    final change = text == null ? null : compose(text);
    final old = state;
    final end = _composing!.endExclusive;
    _composing = null;
    state = (text: old.text, selectionStart: end, selectionEnd: end);
    return .new(
      oldText: change?.oldText ?? old.text,
      start: change?.start ?? 0,
      end: change?.end ?? 0,
      text: change?.text ?? '',
      selectionStart: end,
      selectionEnd: end,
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

TextInputChange _tell(_System system, TextInputState state, [int start = 0]) {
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
  void telex(EditContext context, String text) =>
      telexChanges(text).forEach(context.apply);

  /// What Telex tells for [text], each change when it is asked for.
  Iterable<TextInputChange> telexChanges(String text) sync* {
    for (final match in RegExp(
      r'\p{L}+|\P{L}',
      unicode: true,
    ).allMatches(text)) {
      final word = match[0]!;
      for (final it in _kWords[word] ?? word.split('')) {
        yield make(it);
      }
    }
  }

  void change(EditContext context, Object change) =>
      context.apply(make(change));

  /// The change of [change], a letter or how much a text replaces and the text.
  TextInputChange make(Object change) => switch (change) {
    (final int count, final String text) => type(
      text,
      start: state.selectionEnd - count,
      end: state.selectionEnd,
    ),
    _ => type(change as String),
  };
}

/// Composes some texts at several cursors, of which the first is the first one in
/// its line. Each has to get the same, in the place of what is selected there.
void _composeAtRandom(
  math.Random random, {
  required int? linesPerPage,
  required String reason,
}) {
  const line = 'one two three four';
  T choose<T>(List<T> values) => values[random.nextInt(values.length)];
  withTestCodeEditor('$line\n$line', (editor) {
    final places = <(int, int)>[
      for (var column = 1; column < 18; column += 6)
        for (final number in [1, 2])
          if (number == 1 && column == 1 || random.nextInt(3) == 0)
            (number, column + random.nextInt(3)),
    ];
    final selections = [
      for (final (number, column) in places)
        switch (column + random.nextInt(3)) {
          final end when random.nextBool() => Selection(
            number,
            column,
            number,
            end,
          ),
          final end => Selection(number, end, number, column),
        },
    ];
    final last = choose(['xin', 'đời', 'か', 'tiếng']);
    final lines = [line, line];
    for (final Selection(:startLineNumber, :startColumn, :endColumn)
        in selections.reversed) {
      lines[startLineNumber - 1] = lines[startLineNumber - 1].replaceRange(
        startColumn - 1,
        endColumn - 1,
        last,
      );
    }

    final system = _System();
    late final EditContext context;
    context = EditContext(
      isInBrowser: false,
      editor.viewModel,
      _Delegate(editor),
      send: system.send,
      stopInputMethod: () {
        system.stop();
        context.update();
      },
      runLater: system.runLater,
      linesPerPage: () => linesPerPage,
    );
    editor.selections = selections;
    context.update();
    for (var i = random.nextInt(4); i >= 0; i--) {
      final text = choose(['d', 'x', 'đo', 'xi', last]);
      final start = random.nextInt(text.length + 1);
      context.apply(
        random.nextInt(3) == 0
            ? system.compose(
                text,
                selected: OffsetRange(
                  start,
                  start + random.nextInt(text.length + 1 - start),
                ),
              )
            : system.compose(text, cursor: start),
      );
    }
    context.apply(system.commit(last));
    expect(editor.value, lines.join('\n'), reason: '$reason, $selections');
    expect(system.stopCount, 0, reason: reason);
  });
}

void main() {
  void testWith(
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
    int? linesPerPage,
    bool isInBrowser = false,
  }) => test(
    name,
    () => withTestCodeEditor(
      text,
      options: options,
      configuration: configuration,
      (editor) {
        final system = _System();
        final delegate = _Delegate(editor);
        late final EditContext context;
        context = EditContext(
          editor.viewModel,
          delegate,
          send: system.send,
          now: () => system.time,
          stopInputMethod: () {
            system.stop();
            context.update();
          },
          runLater: system.runLater,
          linesPerPage: () => linesPerPage,
          isInBrowser: isInBrowser,
        )..update();
        body(editor, context, system, delegate);
      },
    ),
  );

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

    /// Whether it is the same with a page for a screen reader.
    bool alsoWithPage = true,
  }) {
    for (final linesPerPage in [null, if (alsoWithPage) 500]) {
      testWith(
        linesPerPage == null ? name : '$name, with a page',
        text,
        body,
        options: options,
        configuration: configuration,
        linesPerPage: linesPerPage,
      );
    }
  }

  for (final linesPerPage in [null, 500]) {
    final piece = linesPerPage == null ? 'a line' : 'a page';

    testWith(
      'a browser only moves the cursor out of a selection, with $piece',
      'one\ntwo',
      (editor, context, system, delegate) {
        editor.selections = const [
          Selection(1, 1, 1, 4),
          Selection(2, 1, 2, 4),
        ];
        context
          ..update()
          ..apply(system.move(3));
        expect(editor.value, 'one\ntwo');
        expect(delegate.calls, isEmpty);
      },
      linesPerPage: linesPerPage,
      isInBrowser: true,
    );

    // The cursor has just been where these changes end.
    testWith(
      'a change in a browser is not late, with $piece',
      'one\ntwo',
      (editor, context, system, _) {
        editor.position = const Position(1, 4);
        context.update();
        editor.position = const Position(1, 3);
        context
          ..update()
          ..apply(system.type('xy', start: 2, end: 3));
        expect(editor.value, 'onxy\ntwo');
        expect(editor.position, const Position(1, 5));
        // The system has it already.
        expect(system.sentCount, 3);
      },
      linesPerPage: linesPerPage,
      isInBrowser: true,
    );
  }

  testWith(
    'a browser deletes a line break at once',
    'one\ntwo',
    (editor, context, system, _) {
      editor.position = const Position(2, 1);
      context.update();
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.type('', start: 3, end: 4));
      expect(editor.value, 'onetwo');
      expect(editor.position, const Position(1, 4));
    },
    linesPerPage: 500,
    isInBrowser: true,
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
        final hasAll = system.state.text == text;
        expect(system.sentCount, hasAll ? 1 : 2);
      });

      testInput('types "$text" in one go and sends no more back', '', (
        editor,
        context,
        system,
        _,
      ) {
        // The editor hears of the first letter when the last one is typed.
        system.telexChanges(text).toList().forEach(context.apply);
        if (text.contains('\n')) {
          // The mark of the new line is lost, see input.md. Each letter behind the
          // Enter was made for another text, and is answered.
          expect(editor.value, 'được\nroi');
          expect(system.sentCount, 7);
          return;
        }
        expect(editor.value, text);
        expect(system.state.selectionEnd, system.state.text.length);
        expect(system.sentCount, 1);
      }, alsoWithPage: !text.contains('\n'));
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

    testInput('changes no other word at a cursor that came later', '\nyk', (
      editor,
      context,
      system,
      _,
    ) {
      system.telex(context, 'du');
      editor.selections = const [Selection(1, 3, 1, 3), Selection(2, 3, 2, 3)];
      context.update();
      system
        ..change(context, (2, 'đu'))
        ..change(context, 'o');
      expect(editor.value, 'đuo\nyko');
    });

    testInput('sends nothing back though the system is behind', 'one', (
      editor,
      context,
      system,
      _,
    ) {
      // Typed before the system has the line of the click
      final late = [
        for (final it in ['t', 'i', 'e']) system.type(it),
      ];
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(late[0]);
      expect(system.sentCount, 3);
      late.skip(1).forEach(context.apply);
      expect(editor.value, 'onetie');
      expect(system.state.text, 'onetie');
      final sentCount = system.sentCount;
      system.telex(context, ' tiếng Việt');
      expect(editor.value, 'onetie tiếng Việt');
      expect(system.sentCount, sentCount);
    });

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

  // Unless the user has turned that off, macOS puts a full stop in the place of the
  // first space.
  group('two spaces behind a word are a full stop on macOS', () {
    late OperatingSystem previous;
    setUp(() {
      previous = operatingSystem;
      operatingSystem = .macintosh;
    });
    tearDown(() => operatingSystem = previous);

    testInput('at each cursor', 'x\ny', (editor, context, system, _) {
      editor.selections = const [Selection(1, 2, 1, 2), Selection(2, 2, 2, 2)];
      context.update();
      final sentCount = system.sentCount;
      system
        ..change(context, ' ')
        ..change(context, (1, '. '))
        ..change(context, 'z');
      expect(editor.value, 'x. z\ny. z');
      // The system knows all of it.
      expect(system.sentCount, sentCount);
      expect(system.state, (text: 'x. z', selectionStart: 4, selectionEnd: 4));
    }, alsoWithPage: false);

    testInput('only where the first space is', 'x \nyk', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [Selection(1, 3, 1, 3), Selection(2, 3, 2, 3)];
      context.update();
      final sentCount = system.sentCount;
      system
        ..change(context, (1, '. '))
        ..change(context, 'z');
      expect(editor.value, 'x. z\nyk z');
      expect(system.sentCount, sentCount);
    }, alsoWithPage: false);

    testInput('with a second cursor in the same line', 'x y', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [Selection(1, 4, 1, 4), Selection(1, 2, 1, 2)];
      context.update();
      system
        ..change(context, ' ')
        ..change(context, (1, '. '))
        ..change(context, 'z');
      expect(editor.value, 'x. z y. z');
      expect(system.state.text, editor.value);
    });

    testInput('and are undone and done again', '', (
      editor,
      context,
      system,
      _,
    ) {
      for (final it in ['o', 'n', 'e', ' ', (1, '. ')]) {
        system.change(context, it);
      }
      expect(editor.value, 'one. ');
      final undone = <String>[];
      while (editor.value.isNotEmpty && undone.length < 9) {
        editor.model.undo();
        context.update();
        undone.add(editor.value);
        expect(system.state.text, editor.value);
      }
      // The first space is in the same step, as before any word.
      expect(undone, ['one', '']);
      for (final text in ['one', 'one. ']) {
        editor.model.redo();
        context.update();
        expect(editor.value, text);
      }
      system.change(context, 'T');
      expect(editor.value, 'one. T');
    });

    testInput('also behind a word of Telex', '', (editor, context, system, _) {
      system
        ..telex(context, 'có ')
        ..change(context, (1, '. '))
        ..telex(context, 'được');
      expect(editor.value, 'có. được');
      expect(system.sentCount, 1);
    });

    testInput('and nothing when the second comes late', 'x', (
      editor,
      context,
      system,
      _,
    ) {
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
      // As with every replacement, no other character is taken for the space.
      expect(editor.value, '-x ');
      expect(system.state.text, '-x ');
    });

    // As dictation does it.
    for (final (name, text, selection, result) in [
      ('right before the cursor', 'a b', const Selection(1, 3, 1, 3), 'a. b'),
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
      testInput('or one that is dictated for a space $name', text, (
        editor,
        context,
        system,
        _,
      ) {
        editor.selection = selection;
        context
          ..update()
          ..apply(system.type('. ', start: 1, end: 2));
        expect(editor.value, result);
        if (text.length < 9) {
          expect(system.state.text, result);
        }
      });
    }

    testInput('also while an input method composes them', 'x', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 2);
      context
        ..update()
        ..apply(system.compose(' '))
        ..apply(system.compose('. '));
      expect(editor.value, 'x. ');
      context.apply(system.commit());
      expect(editor.value, 'x. ');
    });

    testInput('and right behind a composition', 'x', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 2);
      context
        ..update()
        ..apply(system.compose('y'))
        ..apply(system.commit())
        ..apply(system.type(' '))
        ..apply(system.type('. ', start: 2, end: 3));
      system.settle();
      expect(editor.value, 'xy. ');
      expect(system.state, (text: 'xy. ', selectionStart: 4, selectionEnd: 4));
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
    }, alsoWithPage: false);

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
    }, alsoWithPage: false);

    testInput('is that of the first cursor', 'one\ntwo', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [Selection(2, 2, 2, 2), Selection(1, 1, 1, 1)];
      context.update();
      expect(system.state.text, 'two');
    }, alsoWithPage: false);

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
    }, alsoWithPage: false);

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
      }, alsoWithPage: false);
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
    }, alsoWithPage: false);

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
      }, alsoWithPage: false);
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
    }, alsoWithPage: false);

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
    }, alsoWithPage: false);

    testInput('Enter begins a line', 'one two', (editor, context, system, _) {
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.type('\n'));
      expect(editor.value, 'one\n two');
      expect(system.state, (text: ' two', selectionStart: 0, selectionEnd: 0));
    }, alsoWithPage: false);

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

    for (final (second, value) in [
      ('foo bar', 'dog bar'),
      ('abcdefg', 'abcdefg'),
      ('bar', 'bar'),
    ]) {
      testInput(
        'before the cursor, with a second one behind "$second"',
        'foo bar\n$second',
        (editor, context, system, _) {
          editor.selections = [
            const Selection(1, 8, 1, 8),
            Selection(2, second.length + 1, 2, second.length + 1),
          ];
          context
            ..update()
            ..apply(system.type('dog', start: 0, end: 3, cursor: 7));
          expect(editor.value, 'dog bar\n$value');
        },
      );
    }

    testInput('moves a cursor behind it that has other text', 'cafe xyz', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [Selection(1, 5, 1, 5), Selection(1, 8, 1, 9)];
      context.update();
      system
        ..change(context, (4, 'coffee'))
        ..change(context, '!');
      expect(editor.value, 'coffee! xy!');
    });

    for (final (start, end) in [(0, 2), (1, 3)]) {
      testInput('from $start to $end of a selection changes nothing', 'abcd', (
        editor,
        context,
        system,
        delegate,
      ) {
        editor.selection = const Selection(1, 2, 1, 3);
        context
          ..update()
          ..apply(system.type('x', start: start, end: end));
        expect(editor.value, 'abcd');
        expect(delegate.calls, isEmpty);
        // The page names its place, see input.md.
      }, alsoWithPage: false);
    }

    for (final (text, value) in [('xy', 'a. \nbk'), (' ', 'a. \nbk ')]) {
      testInput('of "$text" by a full stop at two cursors', 'a$text\nbk', (
        editor,
        context,
        system,
        _,
      ) {
        final previous = operatingSystem;
        operatingSystem = .macintosh;
        addTearDown(() => operatingSystem = previous);
        final column = text.length + 2;
        editor.selections = [
          Selection(1, column, 1, column),
          const Selection(2, 3, 2, 3),
        ];
        context.update();
        system.change(context, (text.length, '. '));
        expect(editor.value, value);
      });
    }

    testInput('of a space by a letter types none at another cursor', 'a \nbk', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [Selection(1, 3, 1, 3), Selection(2, 3, 2, 3)];
      context.update();
      system.change(context, (1, 'e'));
      expect(editor.value, 'ae\nbk');
    });

    testInput(
      'beyond the selection changes nothing at any cursor',
      'abcd\nabcd',
      (editor, context, system, _) {
        editor.selections = const [
          Selection(1, 2, 1, 3),
          Selection(2, 2, 2, 2),
        ];
        context
          ..update()
          ..apply(system.type('x', start: 0, end: 3));
        expect(editor.value, 'abcd\nabcd');
        expect(system.state.text, 'abcd');
      },
      alsoWithPage: false,
    );

    testInput('of a part of the selection leaves other text', 'abcd\nabxd', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [Selection(1, 1, 1, 5), Selection(2, 1, 2, 5)];
      context
        ..update()
        ..apply(system.type('x', start: 1, end: 2));
      expect(editor.value, 'axcd\nabxd');
    });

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
    }, alsoWithPage: false);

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
    }, alsoWithPage: false);

    // As if somebody had typed all that the system has of the selection.
    for (final (name, change) in [
      ('behind', (_System it, int end) => it.type('Q', start: end, end: end)),
      ('at the end of', (_System it, int end) => it.type('', start: end - 1)),
    ]) {
      testInput('$name a long selection changes nothing', 'ab\n' * 9000, (
        editor,
        context,
        system,
        _,
      ) {
        const selection = Selection(1, 2, 8999, 2);
        editor.selection = selection;
        context
          ..update()
          ..apply(change(system, system.state.selectionEnd));
        expect(editor.value, 'ab\n' * 9000);
        expect(editor.selection, selection);
        context.apply(system.type('Q'));
        expect(editor.value, 'aQb\nab\n');
      });
    }

    testInput('of nothing moves the cursor', 'abcdef', (
      editor,
      context,
      system,
      delegate,
    ) {
      final previous = operatingSystem;
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = previous);
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.type('', start: 0, cursor: 1));
      expect(editor.position, const Position(1, 2));
      expect(editor.value, 'abcdef');
      context.apply(system.type('', start: 1));
      expect(delegate.calls, [('', 0, 0, -2)]);
    }, alsoWithPage: false);

    testInput('that selects from the cursor on moves it behind that', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      final previous = operatingSystem;
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = previous);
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
    }, alsoWithPage: false);

    testInput('of nothing types nothing that was selected before', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      final previous = operatingSystem;
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = previous);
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
          _tell(system, (text: 'let ti b', selectionStart: 6, selectionEnd: 6)),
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
        _tell(system, (text: 'let ti b', selectionStart: 6, selectionEnd: 6)),
        system.type('ê'),
      ];
      editor.position = const Position(1, 3);
      context.update();
      changes.forEach(context.apply);
      expect(editor.value, 'let tiê b');
    });

    testInput('deletes behind the cursor', 'abc', (editor, context, system, _) {
      context.apply(
        _tell(system, (text: 'bc', selectionStart: 0, selectionEnd: 0)),
      );
      expect(editor.value, 'bc');
    });

    for (final (second, expected) in [('xaa', 'xa'), ('xyz', 'xyz')]) {
      testInput(
        'deletes only the same at a cursor in "$second"',
        'baa\n$second',
        (editor, context, system, _) {
          editor.selections = const [
            Selection(1, 2, 1, 2),
            Selection(2, 2, 2, 2),
          ];
          context
            ..update()
            ..apply(
              _tell(system, (text: 'ba', selectionStart: 1, selectionEnd: 1)),
            );
          expect(editor.value, 'ba\n$expected');
        },
        alsoWithPage: false,
      );
    }

    testInput('deletes the whole line', 'abc', (editor, context, system, _) {
      editor.position = const Position(1, 4);
      context.update();
      system.time += 1001;
      context.apply(
        _tell(system, (text: '', selectionStart: 0, selectionEnd: 0)),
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
          _tell(system, (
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
    }, alsoWithPage: false);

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
      final change = _tell(system, (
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
          _tell(system, (text: 'let ti', selectionStart: 6, selectionEnd: 6)),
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
        ..apply(_tell(system, (text: '', selectionStart: 0, selectionEnd: 0)))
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

    testInput('is a move that nobody asked for', 'abc def', (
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
      expect(editor.position, const Position(1, 5));
      expect(system.state.selectionEnd, 4);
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

    testInput('deletes right behind each cursor', 'xaab\nxac', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [Selection(1, 2, 1, 2), Selection(2, 2, 2, 2)];
      context
        ..update()
        ..apply(
          _tell(system, (
            text: system.state.text.replaceFirst('a', ''),
            selectionStart: 1,
            selectionEnd: 1,
          )),
        );
      expect(editor.value, 'xab\nxc');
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
          _tell(system, (text: 'abde', selectionStart: 1, selectionEnd: 1)),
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
      final change = _tell(system, (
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

    testInput('is a letter over the same letter on Linux too', 'cafe', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 4, 1, 5);
      context
        ..update()
        ..apply(system.move(4));
      expect(editor.value, 'cafe');
      expect(editor.selection, const Selection(1, 5, 1, 5));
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
    }, alsoWithPage: false);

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
    }, alsoWithPage: false);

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

    testInput('replaces what it names and not what is there now', 'owwabc', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 3);
      context.update();
      final change = system.type('ơ', start: 1, end: 2);
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(change);
      // The letter before the cursor is another w.
      expect(editor.value, 'oơwabc');
      expect(system.state.text, 'oơwabc');
    });

    for (final (before, column, cursor) in [
      ('in front of', 2, 2),
      ('in', 4, 4),
      ('behind', 9, 8),
    ]) {
      testInput(
        'leaves the cursor $before the word where the user has put it',
        ' xtiens x',
        (editor, context, system, _) {
          editor.position = const Position(1, 7);
          context.update();
          final change = system.type('ế', start: 4, end: 6);
          editor.position = Position(1, column);
          context
            ..update()
            ..apply(change);
          expect(editor.value, ' xtiếs x');
          expect(editor.position, Position(1, cursor));
          expect(system.state, (
            text: ' xtiếs x',
            selectionStart: cursor - 1,
            selectionEnd: cursor - 1,
          ));
        },
      );
    }

    testInput('leaves the cursor in the text that it replaces', 'xtiens', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 7);
      context.update();
      final change = system.type('tiến', start: 1, end: 6);
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'xtiến');
      expect(editor.position, const Position(1, 4));
    });

    testInput(
      'is told back when the system has the older text for a while',
      'xtiens',
      (editor, context, system, _) {
        editor.position = const Position(1, 7);
        context.update();
        final change = system.type('tiến', start: 1, end: 6);
        editor.position = const Position(1, 6);
        context.update();
        final sentCount = system.sentCount;
        // Just this text is there now, but the last state comes to the system after it.
        context.apply(change);
        expect(editor.value, 'xtiến');
        expect(editor.position, const Position(1, 6));
        expect(system.sentCount, sentCount + 1);
      },
    );

    testInput('is a letter behind a text rather than all of it again', 'to x', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 3);
      context.update();
      final change = system.type('b');
      editor.selection = const Selection(1, 1, 1, 3);
      context.update();
      editor.position = const Position(1, 5);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'to xb');
    });

    testInput(
      'finds its line though the state before it is forgotten',
      '(abc x',
      (editor, context, system, _) {
        system.time = 5000;
        editor.position = const Position(1, 1);
        context.update();
        system.time += 1001;
        editor.position = const Position(1, 5);
        context.update();
        final change = system.type('abâ', start: 1, end: 4);
        system.time += 1001;
        editor.model.applyEdits([
          SingleEditOperation.insert(const Position(1, 1), '-\n'),
        ]);
        editor.position = const Position(2, 7);
        context
          ..update()
          ..apply(change);
        expect(editor.value, '-\n(abâ x');
      },
    );

    for (final (wait, count) in [(1000, 3), (1001, 1)]) {
      testInput('has $count lines to look at after $wait ms', 'a\nb\nc\nd', (
        editor,
        context,
        system,
        _,
      ) {
        int followed() => editor.model.getAllDecorations().length;
        context.reset();
        final before = followed();
        system.time = 5000;
        for (var line = 1; line <= 3; line++) {
          editor.position = Position(line, 1);
          context.update();
        }
        expect(followed(), before + 3);
        system.time += wait;
        editor.position = const Position(4, 1);
        context.update();
        expect(followed(), before + count + 1);
      });
    }

    testInput(
      'finds its line behind an Enter at two cursors',
      'a\nb\nc\nxy z',
      (editor, context, system, _) {
        // The other cursor takes out two lines, and each one puts in one.
        editor.selections = const [
          Selection(4, 3, 4, 3),
          Selection(1, 1, 3, 1),
        ];
        context
          ..update()
          ..apply(system.type('\n'))
          ..apply(system.type('e'));
        final change = system.make((1, 'ê'));
        editor.position = const Position(4, 4);
        context
          ..update()
          ..apply(change);
        expect(editor.value, '\nec\nxy\nê z');
      },
    );

    for (final isEnded in [false, true]) {
      testInput(
        'takes nothing that a program wrote '
            '${isEnded ? 'right behind' : 'during'} a composition',
        'ab',
        (editor, context, system, _) {
          editor.position = const Position(1, 3);
          context
            ..update()
            ..apply(system.compose('c'));
          if (isEnded) {
            context.apply(system.commit());
          }
          editor.model.applyEdits(const [
            SingleEditOperation.replace(Range(1, 2, 1, 3), 'x'),
          ]);
          context
            ..update()
            ..apply(
              isEnded
                  ? system.type('d', start: 1, end: 3)
                  : system.compose('d', over: OffsetRange(1, 3)),
            );
          expect(editor.value, 'axc');
        },
      );
    }

    /// Types an f and a mark for it that comes when the cursor has moved on, for
    /// which the editor has to know the line of the f.
    void typeLate(
      TestCodeEditor editor,
      EditContext context,
      _System system,
      Position next,
    ) {
      context
        ..update()
        ..apply(system.type('f'));
      final change = system.make((1, 'g'));
      editor.position = next;
      context
        ..update()
        ..apply(change);
    }

    testInput('finds its line in the same text behind a move', 'xy', (
      editor,
      context,
      system,
      _,
    ) {
      final previous = operatingSystem;
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = previous);
      context
        ..update()
        ..apply(system.move(1));
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), 'xy\n'),
      ]);
      editor.position = const Position(1, 2);
      typeLate(editor, context, system, const Position(1, 4));
      expect(editor.value, 'xgy\nxy');
    });

    testInput('finds its line in the same text behind an edit', 'xy', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 2);
      context
        ..update()
        ..apply(system.type('e'));
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), 'xey\n'),
      ]);
      editor.position = const Position(1, 3);
      typeLate(editor, context, system, const Position(1, 5));
      expect(editor.value, 'xegy\nxey');
    });

    testInput(
      'is not made in the same text elsewhere behind another late change',
      'xy\nq\nxafy',
      (editor, context, system, _) {
        editor.position = const Position(2, 2);
        context.update();
        final change = system.type('a');
        editor.position = const Position(1, 2);
        context
          ..update()
          ..apply(change);
        expect(editor.value, 'xay\nq\nxafy');
        typeLate(editor, context, system, const Position(3, 5));
        expect(editor.value, 'xafy\nq\nxafy');
      },
    );

    for (final isTypedAgain in [false, true]) {
      testInput(
        'finds its line in the same text when another cursor takes out lines'
            '${isTypedAgain ? ' and a letter comes twice' : ''}',
        'a\nb\nc\nxy\n\nxey',
        (editor, context, system, _) {
          editor.selections = const [
            Selection(4, 2, 4, 2),
            Selection(1, 1, 3, 1),
          ];
          context
            ..update()
            ..apply(system.type('e'));
          expect(editor.value, 'ec\nxey\n\nxey');
          if (isTypedAgain) {
            context.apply(system.make((1, 'e')));
          }
          editor.position = const Position(4, 3);
          typeLate(editor, context, system, const Position(4, 5));
          expect(editor.value, 'ec\nxey\n\nxegy');
        },
      );
    }

    testInput('is for the cursor behind what it replaces', ' x', (
      editor,
      context,
      system,
      _,
    ) {
      // It also begins where the cursor is now.
      editor.position = const Position(1, 2);
      context.update();
      final change = system.type('. ', start: 0, end: 1);
      editor.position = const Position(1, 1);
      context
        ..update()
        ..apply(change);
      expect(editor.value, '. x');
      expect(editor.position, const Position(1, 1));
    });

    for (final os in [OperatingSystem.macintosh, OperatingSystem.linux]) {
      testInput('is made though a line came above (${os.name})', '(abc x', (
        editor,
        context,
        system,
        _,
      ) {
        final previous = operatingSystem;
        operatingSystem = os;
        addTearDown(() => operatingSystem = previous);
        editor.position = const Position(1, 5);
        context.update();
        final changes = [
          if (os == .linux) ...[
            // The engine tells all that is left.
            const TextInputChange(
              oldText: '(abc x',
              start: 0,
              end: 0,
              text: '( x',
              selectionStart: 1,
              selectionEnd: 1,
            ),
            const TextInputChange(
              oldText: '( x',
              start: 1,
              end: 1,
              text: 'abâ',
              selectionStart: 4,
              selectionEnd: 4,
            ),
          ] else
            system.type('abâ', start: 1, end: 4),
        ];
        editor.model.applyEdits([
          SingleEditOperation.insert(const Position(1, 1), '-\n(abc x\n'),
        ]);
        editor.position = const Position(3, 7);
        context.update();
        changes.forEach(context.apply);
        expect(editor.value, '-\n(abc x\n(abâ x');
      });
    }

    testInput('follows nothing when the system has no text any more', 'one', (
      editor,
      context,
      system,
      _,
    ) {
      int count() => editor.model.getAllDecorations().length;
      final before = count();
      for (var column = 1; column < 5; column++) {
        editor.position = Position(1, column);
        context.update();
      }
      context
        ..apply(system.compose('e'))
        ..apply(system.commit())
        ..reset();
      expect(count(), before - 1);
    });

    testInput('replaces nothing in a line with the same text', 'cafe\ncafe', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 5);
      context.update();
      final change = system.type('é', start: 3, end: 4);
      editor.position = const Position(2, 1);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'cafe\ncafe');
    });

    testInput('types once what looks like the whole line', 'x', (
      editor,
      context,
      system,
      _,
    ) {
      final previous = operatingSystem;
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = previous);
      editor.selection = const Selection(1, 1, 1, 2);
      context.update();
      editor.position = const Position(1, 2);
      context
        ..update()
        ..apply(system.type('x'));
      expect(editor.value, 'xx');
      expect(system.state, (text: 'xx', selectionStart: 2, selectionEnd: 2));
    });

    testInput('types all letters over what was selected', 'one two', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 1, 1, 4);
      context.update();
      final changes = [system.type('a'), system.type('b'), system.type('c')];
      editor.position = const Position(1, 8);
      context.update();
      changes.forEach(context.apply);
      expect(editor.value, 'one twoabc');
      expect(system.state.text, 'one twoabc');
    });

    for (final (count, value) in [(15, 'on two'), (16, 'one two')]) {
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

  group('composition', () {
    /// What the model shows as composed.
    List<String> marked(TestCodeEditor editor) => [
      for (final it in editor.model.getAllDecorations())
        if (it.options.inlineClassName == kCompositionClassName)
          editor.model.getValueInRange(it.range),
    ];

    /// What it shows as the part that is chosen now.
    List<String> chosen(TestCodeEditor editor) => [
      for (final it in editor.model.getAllDecorations())
        if (it.options.inlineClassName == kChosenCompositionClassName)
          editor.model.getValueInRange(it.range),
    ];

    testInput('types what the input method shows', 'a b', (
      editor,
      context,
      system,
      delegate,
    ) {
      editor.position = const Position(1, 3);
      context.update();
      // Telex: tieengs
      for (final text in ['t', 'ti', 'tie', 'tiê', 'tiên', 'tiêng', 'tiếng']) {
        context.apply(system.compose(text));
        expect(editor.value, 'a ${text}b');
        expect(marked(editor), [text]);
        expect(context.isComposing, isTrue);
      }
      context.apply(system.commit());
      expect(editor.value, 'a tiếngb');
      expect(editor.position, const Position(1, 8));
      expect(marked(editor), isEmpty);
      expect(context.isComposing, isFalse);
      expect(delegate.calls, [
        'start', 't', ('ti', 1, 0, 0), ('tie', 2, 0, 0), ('tiê', 3, 0, 0), //
        ('tiên', 3, 0, 0), ('tiêng', 4, 0, 0), ('tiếng', 5, 0, 0), 'end',
      ]);
      expect(system.sentCount, 2);
      expect(system.stopCount, 0);
    });

    testInput('is one step to undo', 'a', (editor, context, system, _) {
      for (final text in ['t', 'ti', 'tí']) {
        context.apply(system.compose(text));
      }
      context.apply(system.commit('tí'));
      editor.model.undo();
      expect(editor.value, 'a');
    });

    testInput('takes the place of the selection', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 2, 1, 3);
      context
        ..update()
        ..apply(system.compose('k'))
        ..apply(system.compose('か'))
        ..apply(system.commit('下'));
      expect(editor.value, 'a下c');
    });

    testInput(
      'takes the place of each selection where its cursor is not',
      'abc',
      (editor, context, system, _) {
        editor.selections = const [
          Selection(1, 1, 1, 1),
          Selection(1, 2, 1, 3),
        ];
        context
          ..update()
          ..apply(system.compose('d e', cursor: 0));
        expect(editor.value, 'd ead ec');
        expect(editor.selections, const [
          Selection(1, 1, 1, 1),
          Selection(1, 5, 1, 5),
        ]);
        context
          ..apply(system.compose('d', selected: OffsetRange(0, 1)))
          ..apply(system.compose('đờ', cursor: 0))
          ..apply(system.commit('đời'));
        expect(editor.value, 'đờiađờic');
        expect(system.stopCount, 0);
        editor.model.undo();
        expect(editor.value, 'abc');
      },
    );

    // The input method moves its cursor in the text without another change.
    for (final cursors in [
      [0],
      [0, 3],
      [3, 1],
      [2, 1, 3],
    ]) {
      testInput(
        'has the cursor behind it after undo and redo, when it was at $cursors',
        'ab ab',
        (editor, context, system, _) {
          editor.selections = const [
            Selection(1, 2, 1, 2),
            Selection(1, 5, 1, 5),
          ];
          context.update();
          for (final cursor in cursors) {
            context.apply(system.compose('xin', cursor: cursor));
          }
          context.apply(system.commit('xin'));
          const after = [Selection(1, 5, 1, 5), Selection(1, 11, 1, 11)];
          expect(editor.selections, after);
          editor.model.undo();
          expect(editor.value, 'ab ab');
          editor.model.redo();
          expect(editor.value, 'axinb axinb');
          expect(editor.selections, after);
          expect(system.stopCount, 0);
        },
      );
    }

    testInput(
      'changes nothing when it only marks a text that is there',
      'cafe\nwxyz',
      (editor, context, system, _) {
        editor.selection = const Selection(1, 5, 1, 5);
        context
          ..update()
          ..apply(system.type('Z'));
        editor.model.undo();
        editor.selections = const [
          Selection(1, 3, 1, 3),
          Selection(2, 3, 2, 3),
        ];
        void expectSame(int column) {
          expect(editor.value, 'cafe\nwxyz');
          expect(editor.selections, [
            Selection(1, column, 1, column),
            Selection(2, column, 2, column),
          ]);
          expect(editor.model.canRedo, isTrue);
        }

        context
          ..update()
          ..apply(system.compose('cafe', over: OffsetRange(0, 4), cursor: 2));
        expectSame(3);
        context.apply(system.compose('cafe', cursor: 1));
        expectSame(2);
        context.apply(system.compose('cafe', cursor: 3));
        expectSame(4);
        context.apply(system.commit('cafe'));
        expectSame(5);
        editor.model.redo();
        expect(editor.value, 'cafeZ\nwxyz');
      },
    );

    testInput(
      'changes nothing when it marks a text at once after another one',
      'cafe\nwxyz',
      (editor, context, system, _) {
        editor.selections = const [
          Selection(1, 5, 1, 5),
          Selection(2, 5, 2, 5),
        ];
        // Without `settle`, so that it is still the same key.
        context
          ..update()
          ..apply(system.compose('é'))
          ..apply(system.commit('é'))
          ..apply(system.compose('cafe', over: OffsetRange(0, 4), cursor: 2))
          ..apply(system.compose('cafe', cursor: 1));
        expect(editor.value, 'cafeé\nwxyzé');
      },
    );

    testInput(
      'has the cursor after redo where it ended, also not behind it',
      'ab',
      (editor, context, system, _) {
        editor.selection = const Selection(1, 2, 1, 2);
        context
          ..update()
          ..apply(system.compose('xin'))
          // It composes no more after this.
          ..apply(system.move(2));
        expect(editor.selection, const Selection(1, 3, 1, 3));
        editor.model
          ..undo()
          ..redo();
        expect(editor.value, 'axinb');
        expect(editor.selection, const Selection(1, 3, 1, 3));
      },
    );

    testInput(
      'changes no read-only text at a selection',
      'abc',
      options: EditorOptions(readOnly: true),
      (editor, context, system, _) {
        const selections = [Selection(1, 1, 1, 1), Selection(1, 2, 1, 3)];
        editor.selections = selections;
        context
          ..update()
          ..apply(system.compose('d', cursor: 0));
        expect(editor.value, 'abc');
        expect(editor.selections, selections);
      },
    );

    for (final system in OperatingSystem.values) {
      test('is the same at each cursor on ${system.name}', () {
        final previous = operatingSystem;
        operatingSystem = system;
        addTearDown(() => operatingSystem = previous);
        for (var seed = 0; seed < 300; seed++) {
          for (final linesPerPage in [null, 500]) {
            _composeAtRandom(
              math.Random(seed),
              linesPerPage: linesPerPage,
              reason: 'seed $seed, $linesPerPage lines',
            );
          }
        }
      });
    }

    for (final begin in [true, false]) {
      testInput(
        'takes the place of a long selection${begin ? ', begun without text' : ''}',
        'x\n' * 9000,
        (editor, context, system, _) {
          editor.selection = const Selection(1, 1, 9001, 1);
          context.update();
          if (begin) {
            // The engine for Windows tells the begin alone.
            context.apply(
              .new(
                oldText: system.state.text,
                start: 0,
                end: 0,
                text: '',
                selectionStart: system.state.selectionStart,
                selectionEnd: system.state.selectionEnd,
                composing: OffsetRange(0, 0),
              ),
            );
          }
          context
            ..apply(system.compose('d'))
            ..apply(system.compose('đ'))
            ..apply(system.commit());
          expect(editor.value, 'đ');
          expect(system.stopCount, 0);
        },
      );
    }

    testInput('over a selection goes on where its cursor is not', 'a bc d', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 3, 1, 5);
      context
        ..update()
        ..apply(system.compose('(', cursor: 0));
      expect(editor.position, const Position(1, 4));
      context.apply(system.compose('(a'));
      expect(editor.value, 'a (a d');
      expect(system.stopCount, 0);
    });

    for (final cursor in [1, 5]) {
      testInput(
        'scrolls to its end when it ends with the cursor at $cursor',
        'a' * 200,
        options: EditorOptions(wordWrap: .off),
        (editor, context, system, _) {
          final events = <ViewEvent>[];
          final handler = _Events(events);
          editor.viewModel.addViewEventHandler(handler);
          context.apply(system.compose('tiếng', cursor: cursor));
          events.clear();
          context.apply(system.commit());
          expect(editor.position, const Position(1, 6));
          expect(events.whereType<ViewRevealRangeRequestEvent>(), [
            isA<ViewRevealRangeRequestEvent>().having(
              (event) => event.revealsHorizontally,
              'revealsHorizontally',
              isTrue,
            ),
          ]);
          editor.viewModel.removeViewEventHandler(handler);
          handler.dispose();
        },
      );
    }

    testInput(
      'does not scroll when only the cursor moves',
      'a' * 200,
      (editor, context, system, _) {
        // It is left where it is, as in upstream.
        final previous = operatingSystem;
        operatingSystem = .macintosh;
        addTearDown(() => operatingSystem = previous);
        context
          ..apply(system.compose('tiếng'))
          ..apply(system.commit());
        system.settle();
        final events = <ViewEvent>[];
        final handler = _Events(events);
        editor.viewModel.addViewEventHandler(handler);
        context.apply(system.move(2));
        expect(editor.position, const Position(1, 3));
        expect(events.whereType<ViewRevealRangeRequestEvent>(), isEmpty);
        editor.viewModel.removeViewEventHandler(handler);
        handler.dispose();
      },
      options: EditorOptions(wordWrap: .off),
      alsoWithPage: false,
    );

    testInput('is over when the connection goes before the last message', 'x', (
      editor,
      context,
      system,
      _,
    ) {
      context
        ..apply(system.compose('a'))
        ..apply(system.commit())
        ..reset();
      final count = system.sentCount;
      system.settle();
      expect(system.sentCount, count);
    });

    // The engine for Linux tells all of the text when characters are deleted.
    TextInputChange delete(_System system, String text, int cursor) {
      final oldText = system.state.text;
      system.state = (text: text, selectionStart: cursor, selectionEnd: cursor);
      return .new(
        oldText: oldText,
        start: 0,
        end: 0,
        text: text,
        selectionStart: cursor,
        selectionEnd: cursor,
      );
    }

    testInput('is followed by more of the same key', 'one', (
      editor,
      context,
      system,
      _,
    ) {
      context
        ..apply(system.compose('a'))
        ..apply(system.commit());
      // The system does not know of this yet.
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), '-'),
      ]);
      context.apply(system.type('b'));
      expect(editor.value, '-abone');
      context.apply(delete(system, 'aone', 1));
      expect(editor.value, '-aone');
      system.settle();
      expect(system.state, (text: '-aone', selectionStart: 2, selectionEnd: 2));
    });

    testInput('is followed by a click, and a letter there', 'abc\nxyz', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.compose('é'))
        ..apply(system.commit());
      final sentCount = system.sentCount;
      editor.position = const Position(2, 1);
      context.update();
      // The system hears of it at once.
      expect(system.sentCount, sentCount + 1);
      expect(system.state, (text: 'xyz', selectionStart: 0, selectionEnd: 0));
      context.apply(system.type('w'));
      expect(editor.value, 'abcé\nwxyz');
      system.settle();
      expect(system.sentCount, sentCount + 1);
    }, alsoWithPage: false);

    testInput('is followed by an edit at the cursor', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.compose('é'))
        ..apply(system.commit());
      final sentCount = system.sentCount;
      editor.viewModel.type('-', 'keyboard');
      context.update();
      expect(system.sentCount, sentCount);
      system.settle();
      expect(system.state.text, 'abcé-');
    });

    testInput('is followed by a selection up to the cursor', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.compose('é'))
        ..apply(system.commit());
      editor.selection = const Selection(1, 1, 1, 5);
      context.update();
      expect(system.state, (text: 'abcé', selectionStart: 0, selectionEnd: 4));
      context.apply(system.type('w'));
      expect(editor.value, 'w');
    });

    testInput('is followed by an edit in front of it', 'abc', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 4);
      context
        ..update()
        ..apply(system.compose('é'))
        ..apply(system.commit());
      final sentCount = system.sentCount;
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), '- '),
      ]);
      context.update();
      // More of the same key can come, and the cursor is where the text is.
      expect(system.sentCount, sentCount);
      context.apply(system.type('s'));
      system.settle();
      expect(editor.value, '- abcés');
      expect(system.state.text, '- abcés');
    });

    for (final (name, next) in [
      (
        'a move of the system',
        (EditContext it, _System of) => it.apply(of.move(1)),
      ),
      (
        'a look at the editor',
        (EditContext it, _System of) {
          it.update();
          expect(of.state.text, 'two');
        },
      ),
    ]) {
      testInput('is followed by another whole text and $name', 'one', (
        editor,
        context,
        system,
        _,
      ) {
        context
          ..apply(system.compose('e'))
          ..apply(system.commit('ê'));
        editor.model.setValue('two');
        next(context, system);
        system.settle();
        expect(system.state, (text: 'two', selectionStart: 0, selectionEnd: 0));
        context.apply(system.type('x'));
        expect(editor.value, 'xtwo');
      });
    }

    testInput('is over for a text that comes late', 'one', (
      editor,
      context,
      system,
      _,
    ) {
      final late = system.type('a');
      system.state = (text: 'one', selectionStart: 0, selectionEnd: 0);
      context
        ..apply(system.compose('x'))
        ..apply(late);
      system.settle();
      expect(context.isComposing, isFalse);
      expect(editor.value, 'xaone');
      expect(system.state.text, 'xaone');
    });

    testInput('is followed by a move and what counts from there', 'one', (
      editor,
      context,
      system,
      _,
    ) {
      context
        ..apply(system.compose('a'))
        ..apply(system.commit())
        ..apply(system.move(3))
        ..apply(delete(system, 'aoe', 2));
      expect(editor.value, 'aone');
      system.settle();
      expect(system.state, (text: 'aone', selectionStart: 1, selectionEnd: 1));
    });

    testInput('of which a part up to the end of the line is chosen', '', (
      editor,
      context,
      system,
      _,
    ) {
      final previous = operatingSystem;
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = previous);
      context
        ..apply(system.compose('tieng', selected: OffsetRange(3, 5)))
        ..apply(
          // The engine names only the part that was chosen.
          TextInputChange(
            oldText: 'tieng',
            start: 3,
            end: 5,
            text: 'tiengs',
            selectionStart: 6,
            selectionEnd: 6,
            composing: OffsetRange(0, 6),
          ),
        );
      expect(editor.value, 'tiengs');
    });

    testInput('an accent takes the place of the letter before', 'cafe x', (
      editor,
      context,
      system,
      _,
    ) {
      // The list of macOS opens while a key is held down.
      editor.position = const Position(1, 5);
      context.update();
      for (final accent in ['è', 'é', 'e', 'ê']) {
        final TextInputChange(:oldText) = system.type(accent, start: 3, end: 4);
        context.apply(
          .new(
            oldText: oldText,
            start: 3,
            end: 4,
            text: accent,
            selectionStart: 4,
            selectionEnd: 4,
            composing: OffsetRange(3, 4),
          ),
        );
        expect(editor.value, 'caf$accent x');
      }
      context.apply(
        TextInputChange(
          oldText: system.state.text,
          start: 0,
          end: 0,
          text: '',
          selectionStart: 4,
          selectionEnd: 4,
        ),
      );
      expect(editor.value, 'cafê x');
      expect(editor.position, const Position(1, 5));
      expect(system.stopCount, 0);
    });

    testInput('goes at each cursor', 'a\nb', (editor, context, system, _) {
      editor.selections = const [Selection(1, 2, 1, 2), Selection(2, 2, 2, 2)];
      context
        ..update()
        ..apply(system.compose('o'))
        ..apply(system.compose('ô'))
        ..apply(system.commit());
      expect(editor.value, 'aô\nbô');
    });

    testInput('with the cursor inside', 'xy', (editor, context, system, _) {
      editor.position = const Position(1, 2);
      context
        ..update()
        ..apply(system.compose('abc', cursor: 1));
      expect(editor.value, 'xabcy');
      expect(editor.position, const Position(1, 3));
      context.apply(system.compose('aXbc', cursor: 2));
      expect(editor.value, 'xaXbcy');
      expect(editor.position, const Position(1, 4));
      expect(marked(editor), ['aXbc']);
      context.apply(system.commit());
      expect(editor.position, const Position(1, 6));
      expect(system.stopCount, 0);
    });

    testInput('with a part selected', 'xy', (editor, context, system, _) {
      // Japanese, which chooses one word after the other
      editor.position = const Position(1, 2);
      context
        ..update()
        ..apply(system.compose('わたしは'))
        ..apply(system.compose('私は', selected: OffsetRange(0, 1)));
      expect(editor.value, 'x私はy');
      expect(editor.selection, const Selection(1, 4, 1, 4));
      context
        ..apply(system.compose('私は', selected: OffsetRange(1, 2)))
        ..apply(system.compose('渡しは', selected: OffsetRange(0, 2)));
      expect(editor.value, 'x渡しはy');
      expect(marked(editor), ['渡しは']);
      expect(chosen(editor), ['渡し']);
      context.apply(system.commit('私は'));
      expect(editor.value, 'x私はy');
      expect(chosen(editor), isEmpty);
      expect(system.stopCount, 0);
    });

    testInput('with a part of the same text selected', 'x', (
      editor,
      context,
      system,
      _,
    ) {
      context
        ..apply(system.compose('かれは'))
        ..apply(system.compose('かれは', selected: OffsetRange(0, 2)));
      expect(editor.value, 'かれはx');
      expect(editor.position, const Position(1, 4));
      expect(chosen(editor), ['かれ']);
      context.apply(system.compose('彼は', selected: OffsetRange(0, 1)));
      expect(editor.value, '彼はx');
      expect(system.stopCount, 0);
    });

    testInput('of the same text over the selection', 'one', (
      editor,
      context,
      system,
      _,
    ) {
      final previous = operatingSystem;
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = previous);
      editor.selection = const Selection(1, 1, 1, 3);
      context
        ..update()
        ..apply(system.compose('on', selected: OffsetRange(0, 1)));
      expect(editor.value, 'one');
      expect(editor.selection, const Selection(1, 3, 1, 3));
      context.apply(system.compose('o'));
      expect(editor.value, 'oe');
      context
        ..apply(system.commit())
        ..apply(system.type('', start: 0, end: 1));
      system.settle();
      editor.selection = const Selection(1, 1, 1, 2);
      context
        ..update()
        ..apply(system.compose('e', cursor: 0));
      expect(editor.value, 'e');
      expect(editor.selection, const Selection(1, 2, 1, 2));
      expect(system.stopCount, 0);
    });

    for (final os in OperatingSystem.values) {
      testInput(
        'over a selection, with the cursor before it (${os.name})',
        'aaa b',
        (editor, context, system, _) {
          final previous = operatingSystem;
          operatingSystem = os;
          addTearDown(() => operatingSystem = previous);
          editor.selection = const Selection(1, 1, 1, 4);
          context
            ..update()
            ..apply(system.compose('ab', cursor: 0));
          expect(editor.value, 'ab b');
          expect(marked(editor), ['ab']);
          expect(system.stopCount, 0);
        },
      );

      testInput(
        'of one syllable after the other at two cursors in a line (${os.name})',
        'xy',
        (editor, context, system, _) {
          final previous = operatingSystem;
          operatingSystem = os;
          addTearDown(() => operatingSystem = previous);
          editor.selections = const [
            Selection(1, 2, 1, 2),
            Selection(1, 1, 1, 1),
          ];
          context.update();
          final count = system.sentCount;
          // One key ends the first and begins the second.
          for (final change in [
            system.compose('한'),
            system.commit('한'),
            system.compose('ㄱ'),
          ]) {
            context.apply(change);
          }
          expect(system.sentCount, count);
          system.settle();
          expect(editor.value, '한ㄱx한ㄱy');
          expect(system.sentCount, count);
          context
            ..apply(system.compose('글'))
            ..apply(system.commit());
          system.settle();
          expect(editor.value, '한글x한글y');
          expect(system.state.text, '한글x한글y');
          expect(system.stopCount, 0);
        },
      );
    }

    testInput('tells the view when it begins and ends', 'x', (
      editor,
      context,
      system,
      _,
    ) {
      final events = <ViewEvent>[];
      final handler = _Events(events);
      editor.viewModel.addViewEventHandler(handler);
      context
        ..apply(system.compose('a'))
        ..apply(system.compose('ab'));
      expect(events.whereType<ViewCompositionStartEvent>(), hasLength(1));
      expect(events.whereType<ViewCompositionEndEvent>(), isEmpty);
      context.apply(system.commit());
      expect(events.whereType<ViewCompositionEndEvent>(), hasLength(1));
      editor.viewModel.removeViewEventHandler(handler);
      handler.dispose();
    });

    for (final (start, end, value) in [
      (1, 4, 'xécy'),
      (0, 2, 'éobcy'),
      (2, 4, 'xaécy'),
    ]) {
      testInput('and a change from $start to $end, further than it', 'xabcy', (
        editor,
        context,
        system,
        _,
      ) {
        editor.position = const Position(1, 3);
        context
          ..update()
          ..apply(system.compose('o'))
          ..apply(
            TextInputChange(
              oldText: 'xaobcy',
              start: start,
              end: end,
              text: 'é',
              selectionStart: start + 1,
              selectionEnd: start + 1,
              composing: OffsetRange(start, start + 1),
            ),
          );
        expect(editor.value, value);
        expect(marked(editor), ['é']);
        expect(system.stopCount, 0);
      });
    }

    testInput('of which nothing is left goes on', 'x', (
      editor,
      context,
      system,
      _,
    ) {
      final previous = operatingSystem;
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = previous);
      context
        ..apply(system.compose('a'))
        ..apply(system.compose(''));
      expect(editor.value, 'x');
      expect(context.isComposing, isTrue);
      context
        ..apply(system.compose('b'))
        ..apply(system.commit());
      expect(editor.value, 'bx');
      expect(system.stopCount, 0);
    });

    testInput('of which nothing is left begins again on Linux', 'x', (
      editor,
      context,
      system,
      _,
    ) {
      final count = system.sentCount;
      context
        ..apply(system.compose('a'))
        ..apply(system.compose(''));
      system.settle();
      expect(editor.value, 'x');
      context
        ..apply(system.compose('b'))
        ..apply(system.commit());
      system.settle();
      expect(editor.value, 'bx');
      expect(system.stopCount, 0);
      expect(system.sentCount, count);
    });

    testInput(
      'closes no bracket until it ends',
      'a',
      (editor, context, system, _) {
        editor.position = const Position(1, 2);
        context
          ..update()
          ..apply(system.compose('('));
        expect(editor.value, 'a(');
        context.apply(system.commit());
        expect(editor.value, 'a()');
        system.settle();
        expect(system.state, (text: 'a()', selectionStart: 2, selectionEnd: 2));
      },
      configuration: const LanguageConfiguration(
        brackets: [(open: '(', close: ')')],
      ),
    );

    group('when something else happens', () {
      testInput('a program can change the text around it', 'one\ntwo', (
        editor,
        context,
        system,
        _,
      ) {
        editor.position = const Position(2, 4);
        context
          ..update()
          ..apply(system.compose('ti'));
        final count = system.sentCount;
        editor.model.applyEdits([
          SingleEditOperation.insert(const Position(1, 1), 'zero\n'),
          SingleEditOperation.insert(const Position(2, 1), '// '),
        ]);
        context
          ..update()
          ..apply(system.compose('tí'));
        expect(editor.value, 'zero\none\n// twotí');
        expect(system.sentCount, count);
        expect(system.stopCount, 0);
        context.apply(system.commit());
        system.settle();
        expect(system.state, (
          text: '// twotí',
          selectionStart: 8,
          selectionEnd: 8,
        ));
      }, alsoWithPage: false);

      for (final (name, happen) in <(String, void Function(TestCodeEditor))>[
        ('the cursor goes away', (it) => it.position = const Position(1, 1)),
        ('the text is changed', (it) => it.model.setValue('other')),
        (
          'something is selected',
          (it) => it.selection = const Selection(1, 1, 1, 3),
        ),
      ]) {
        testInput('it ends when $name', 'one two', (
          editor,
          context,
          system,
          delegate,
        ) {
          editor.position = const Position(1, 8);
          context
            ..update()
            ..apply(system.compose('ti'));
          happen(editor);
          final value = editor.value;
          context.update();
          expect(system.stopCount, 1);
          expect(context.isComposing, isFalse);
          expect(delegate.calls.last, 'end');
          expect(marked(editor), isEmpty);
          expect(editor.value, value);
          expect(system.state.text, value);
        });
      }

      for (final (name, text, happen)
          in <(String, String, void Function(TestCodeEditor))>[
            (
              'the cursor goes to the same place of another line',
              'one\ntwo',
              (it) => it.position = const Position(2, 3),
            ),
            (
              'a letter of it is another one',
              'one',
              (it) {
                it.model.applyEdits([
                  const SingleEditOperation(
                    range: Range(1, 1, 1, 2),
                    text: 'x',
                  ),
                ]);
              },
            ),
          ]) {
        testInput('it ends when $name', text, (editor, context, system, _) {
          context.apply(system.compose('ti'));
          happen(editor);
          context.update();
          expect(system.stopCount, 1);
          expect(context.isComposing, isFalse);
        });
      }

      testInput('it ends when the one before has just ended', 'one two', (
        editor,
        context,
        system,
        _,
      ) {
        for (final change in [
          system.compose('한'),
          system.commit('한'),
          system.compose('ㄱ'),
        ]) {
          context.apply(change);
        }
        editor.position = const Position(1, 6);
        context.update();
        expect(system.stopCount, 1);
        expect(system.state, (
          text: '한ㄱone two',
          selectionStart: 5,
          selectionEnd: 5,
        ));
      });

      testInput('it ends without a text when the cursor goes away', 'one', (
        editor,
        context,
        system,
        _,
      ) {
        final previous = operatingSystem;
        operatingSystem = .macintosh;
        addTearDown(() => operatingSystem = previous);
        context
          ..apply(system.compose('t'))
          ..apply(system.compose(''))
          ..update();
        expect(system.stopCount, 0);
        editor.position = const Position(1, 3);
        context.update();
        expect(system.stopCount, 1);
      });

      testInput('the middle of a long selection stays unknown', 'x\n' * 9000, (
        editor,
        context,
        system,
        _,
      ) {
        const selection = Selection(1, 2, 9001, 1);
        editor.selection = selection;
        context
          ..update()
          // It begins on Windows, with no text yet.
          ..apply(
            TextInputChange(
              oldText: system.state.text,
              start: 0,
              end: 0,
              text: '',
              selectionStart: system.state.selectionStart,
              selectionEnd: system.state.selectionEnd,
              composing: OffsetRange(1, 1),
            ),
          )
          ..apply(system.type('a', start: 1));
        expect(editor.value, 'x\n' * 9000);
        expect(editor.selection, selection);
        // From its begin, in the middle, and up to its end. With the cursor
        // behind the last one it would stand for all of the selection.
        for (final (start, end) in [(1, 5), (5, 6), (5, 2049)]) {
          system.settle();
          expect(system.state.selectionEnd, 2049);
          final over = OffsetRange(start, end);
          context.apply(system.compose('a', over: over, cursor: 0));
          expect(editor.value, 'x\n' * 9000);
          expect(editor.selection, selection);
        }
      }, alsoWithPage: false);

      testInput('it ends in a read-only editor', 'one', (
        editor,
        context,
        system,
        _,
      ) {
        context.apply(system.compose('t'));
        expect(editor.value, 'one');
        expect(system.stopCount, 1);
        expect(system.state.text, 'one');
      }, options: EditorOptions(readOnly: true));

      testInput('what comes late is typed, and it ends', 'one', (
        editor,
        context,
        system,
        _,
      ) {
        final change = system.compose('t');
        editor.model.applyEdits([
          SingleEditOperation.insert(const Position(1, 1), 'zero '),
        ]);
        context
          ..update()
          ..apply(change);
        expect(editor.value, 'zero tone');
        expect(system.stopCount, 1);
      });

      testInput('it ends with the connection', 'one', (
        editor,
        context,
        system,
        delegate,
      ) {
        context
          ..apply(system.compose('t'))
          ..reset();
        expect(editor.value, 'tone');
        expect(delegate.calls.last, 'end');
        expect(marked(editor), isEmpty);
      });
    });

    group('that an engine does not tell in full', () {
      void testOn(
        OperatingSystem os,
        String name,
        String text,
        void Function(
          TestCodeEditor editor,
          EditContext context,
          _System system,
        )
        body,
      ) => testInput('$name (${os.name})', text, (editor, context, system, _) {
        final previous = operatingSystem;
        operatingSystem = os;
        addTearDown(() => operatingSystem = previous);
        body(editor, context, system);
      });

      for (final os in OperatingSystem.values) {
        for (final (name, selected) in [
          ('the cursor before it', OffsetRange.emptyAt(0)),
          ('all of it chosen', OffsetRange(0, 1)),
        ]) {
          testOn(os, 'over a long selection, with $name', 'x\n' * 3000, (
            editor,
            context,
            system,
          ) {
            editor.selection = .fromRange(editor.model.fullModelRange, .ltr);
            context
              ..update()
              ..apply(system.compose('´', selected: selected));
            expect(editor.value, '´');
            expect(system.stopCount, 0);
            context.apply(system.compose('é'));
            expect(editor.value, 'é');
            expect(editor.selection, const Selection(1, 2, 1, 2));
          });
        }
      }

      TextInputChange change(
        _System system, {
        required int start,
        int? end,
        String text = '',
        required TextInputState state,
        OffsetRange? composing,
      }) {
        final oldText = system.state.text;
        system.state = state;
        return .new(
          oldText: oldText,
          start: start,
          end: end ?? start,
          text: text,
          selectionStart: state.selectionStart,
          selectionEnd: state.selectionEnd,
          composing: composing,
        );
      }

      for (final os in <OperatingSystem>[.windows, .linux]) {
        testOn(os, 'the selection goes when it begins', 'abc', (
          TestCodeEditor editor,
          EditContext context,
          _System system,
        ) {
          editor.selection = const Selection(1, 2, 1, 3);
          context.update();
          if (os == .windows) {
            context.apply(
              change(
                system,
                start: 0,
                state: system.state,
                composing: OffsetRange(1, 1),
              ),
            );
            expect(system.stopCount, 0);
          }
          context.apply(
            change(
              system,
              start: 1,
              text: 'k',
              state: (text: 'akc', selectionStart: 2, selectionEnd: 2),
              composing: OffsetRange(1, 2),
            ),
          );
          expect(editor.value, 'akc');
          expect(system.stopCount, 0);
        });
      }

      testOn(.windows, 'the next syllable begins without an end', 'x', (
        TestCodeEditor editor,
        EditContext context,
        _System system,
      ) {
        // Korean: 한 and then 글
        context
          ..apply(system.compose('한'))
          ..apply(
            change(
              system,
              start: 1,
              text: 'ㄱ',
              state: (text: '한ㄱx', selectionStart: 2, selectionEnd: 2),
              composing: OffsetRange(1, 2),
            ),
          )
          ..apply(
            change(
              system,
              start: 1,
              end: 2,
              text: '글',
              state: (text: '한글x', selectionStart: 2, selectionEnd: 2),
              composing: OffsetRange(1, 2),
            ),
          );
        expect(editor.value, '한글x');
        expect(marked(editor), ['글']);
        expect(system.stopCount, 0);
      });

      testOn(.macintosh, 'only the choice of a part ends', '', (
        TestCodeEditor editor,
        EditContext context,
        _System system,
      ) {
        context
          ..apply(system.compose('私は', selected: OffsetRange(1, 2)))
          ..apply(
            change(
              system,
              start: 0,
              state: (text: '私は', selectionStart: 2, selectionEnd: 2),
              composing: OffsetRange(0, 2),
            ),
          );
        expect(editor.value, '私は');
        expect(marked(editor), ['私は']);
        expect(chosen(editor), isEmpty);
        expect(editor.position, const Position(1, 3));
        expect(system.stopCount, 0);
      });

      testOn(.macintosh, 'only the selected part is named', 'x', (
        TestCodeEditor editor,
        EditContext context,
        _System system,
      ) {
        context
          ..apply(system.compose('私は', selected: OffsetRange(0, 1)))
          ..apply(
            change(
              system,
              start: 0,
              end: 1,
              text: '渡しは',
              state: (text: '渡しはx', selectionStart: 0, selectionEnd: 2),
              composing: OffsetRange(0, 3),
            ),
          );
        expect(editor.value, '渡しはx');
        // The same as what was selected: nothing is named.
        context.apply(
          change(
            system,
            start: 0,
            state: (text: '渡しx', selectionStart: 2, selectionEnd: 2),
            composing: OffsetRange(0, 2),
          ),
        );
        expect(editor.value, '渡しx');
        expect(system.stopCount, 0);
      });

      testOn(.linux, 'where the cursor is, once more at the end', 'say ', (
        TestCodeEditor editor,
        EditContext context,
        _System system,
      ) {
        editor.position = const Position(1, 5);
        context
          ..update()
          ..apply(system.compose('hi'))
          ..apply(system.commit('hi'))
          ..apply(system.move(6))
          ..apply(system.move(6));
        expect(editor.value, 'say hi');
        // A command that came in between
        final change = system.move(6);
        editor.position = const Position(1, 1);
        system.settle();
        context.apply(change);
        expect(editor.value, 'say hi');
        expect(editor.position, const Position(1, 1));
        expect(system.state.selectionEnd, 0);
      });

      testOn(
        .linux,
        'characters that are deleted before the cursor',
        'a tie b',
        (TestCodeEditor editor, EditContext context, _System system) {
          editor.position = const Position(1, 6);
          context
            ..update()
            ..apply(
              change(
                system,
                start: 0,
                text: 'a ti b',
                state: (text: 'a ti b', selectionStart: 4, selectionEnd: 4),
              ),
            );
          expect(editor.value, 'a ti b');
          expect(editor.position, const Position(1, 5));
          context.apply(system.type('ê'));
          expect(editor.value, 'a tiê b');
        },
      );
    });
  });

  testWith(
    'a letter over an old selection comes during a composition',
    'to x',
    (editor, context, system, _) {
      editor.selection = const Selection(1, 1, 1, 3);
      context.update();
      // The "t" of "to" stays, so the system names only the "o".
      final late = system.type('', start: 1, end: 2);
      editor.position = const Position(1, 5);
      context
        ..update()
        ..apply(system.compose('é'))
        ..apply(late);
      expect(editor.value, 'to xét');
    },
  );

  group('a long line', () {
    late OperatingSystem previous;
    setUp(() {
      previous = operatingSystem;
      operatingSystem = .macintosh;
    });
    tearDown(() => operatingSystem = previous);

    testWith('takes a late accent behind a letter', 'abc ' * 1000, (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 3001);
      context
        ..update()
        ..apply(system.type('e'));
      expect(system.state.text.length, lessThan(3000));
      final end = system.state.selectionEnd;
      final late = system.type('é', start: end - 1, end: end);
      editor.position = const Position(1, 3004);
      context
        ..update()
        ..apply(late);
      expect(editor.value, '${'abc ' * 750}é${'abc ' * 250}');
      expect(editor.position, const Position(1, 3004));
    });

    testWith('is replaced by the begin of it', 'x${'abc ' * 1000}y', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 2, 1, 4002);
      context.update();
      final TextInputState(:text, :selectionStart, :selectionEnd) =
          system.state;
      // The system has as much of the begin as of the end.
      final gap = (selectionStart + selectionEnd) ~/ 2;
      expect(selectionEnd, lessThan(4001));
      // The begin stays, so the system names only the rest.
      context.apply(system.type('', start: gap, end: selectionEnd));
      expect(editor.value, 'x${text.substring(selectionStart, gap)}y');
    });

    testWith('gets nothing behind the cursor of the system', 'abc ' * 1000, (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 2, 1, 4000);
      context.update();
      final end = system.state.selectionEnd;
      context
        ..apply(system.move(end))
        ..apply(system.type('d', start: end));
      expect(editor.value, 'abc ' * 1000);
    });
  });

  group('a page for a screen reader', () {
    late OperatingSystem previous;
    setUp(() {
      previous = operatingSystem;
      operatingSystem = .macintosh;
    });
    tearDown(() => operatingSystem = previous);

    void testPage(
      String name,
      String text,
      void Function(
        TestCodeEditor editor,
        EditContext context,
        _System system,
        _Delegate delegate,
      )
      body, {
      int linesPerPage = 500,
      EditorOptions? options,
      LanguageConfiguration? configuration,
      bool isInBrowser = false,
    }) => testWith(
      name,
      text,
      body,
      linesPerPage: linesPerPage,
      options: options,
      configuration: configuration,
      isInBrowser: isInBrowser,
    );

    /// Selects from [start] to [end], as the system does for a screen reader.
    void select(EditContext context, _System system, int start, int end) {
      final text = system.state.text;
      system.state = (text: text, selectionStart: start, selectionEnd: end);
      context.apply(
        .new(
          oldText: text,
          start: 0,
          end: 0,
          text: '',
          selectionStart: start,
          selectionEnd: end,
        ),
      );
    }

    testPage('has the lines around the cursor', 'a\nb\nc\nd\ne', (
      editor,
      context,
      system,
      _,
    ) {
      expect(system.state, (
        text: 'a\nb\n',
        selectionStart: 0,
        selectionEnd: 0,
      ));
      editor.selection = const Selection(4, 2, 3, 1);
      context.update();
      expect(system.state, (
        text: 'c\nd\n',
        selectionStart: 0,
        selectionEnd: 3,
      ));
    }, linesPerPage: 2);

    test('comes and goes with the reader', () {
      withTestCodeEditor('one\ntwo', (editor) {
        final system = _System();
        int? linesPerPage;
        final context = EditContext(
          isInBrowser: false,
          editor.viewModel,
          _Delegate(editor),
          send: system.send,
          stopInputMethod: system.stop,
          runLater: system.runLater,
          linesPerPage: () => linesPerPage,
        )..update();
        for (final (lines, text) in [(10, 'one\ntwo'), (null, 'one')]) {
          linesPerPage = lines;
          context.update();
          expect(system.state.text, text);
        }
      });
    });

    testPage('follows a reader that moves the cursor', 'one\r\ntwo\r\nthree', (
      editor,
      context,
      system,
      delegate,
    ) {
      final reasons = <CursorChangeReason>{};
      final listener = editor.viewModel.onEvent.listen((event) {
        if (event is CursorStateChangedEvent) {
          reasons.add(event.reason);
        }
      });
      for (final (offset, position) in const [
        (9, Position(3, 2)),
        (4, Position(2, 1)),
        (6, Position(2, 3)),
        (0, Position(1, 1)),
      ]) {
        context.apply(system.move(offset));
        expect(editor.selection, Selection.fromPositions(position));
        expect(system.state.selectionEnd, offset);
      }
      expect(system.sentCount, 1);
      expect(editor.value, 'one\r\ntwo\r\nthree');
      listener.dispose();
      expect(reasons, {CursorChangeReason.explicit});
    }, isInBrowser: true);

    testPage('does not follow the engine for Linux', 'one\ntwo', (
      editor,
      context,
      system,
      _,
    ) {
      // There a reader moves the cursor without the text input.
      operatingSystem = .linux;
      context.apply(system.move(5));
      expect(editor.selection, const Selection(1, 1, 1, 1));
      expect(system.state.selectionEnd, 0);
    });

    testPage('shows where a reader has moved to', 'one\n' * 100, (
      editor,
      context,
      system,
      _,
    ) {
      final events = <ViewEvent>[];
      final handler = _Events(events);
      editor.viewModel.addViewEventHandler(handler);
      addTearDown(handler.dispose);
      context.apply(system.move(200));
      expect(events.whereType<ViewRevealRangeRequestEvent>(), hasLength(1));
      events.clear();
      select(context, system, 0, 300);
      expect(
        events
            .whereType<ViewRevealRangeRequestEvent>()
            .single
            .revealsHorizontally,
        isTrue,
      );
      editor.viewModel.removeViewEventHandler(handler);
    }, isInBrowser: true);

    testPage('follows a reader that selects', 'one\ntwo\nthree', (
      editor,
      context,
      system,
      _,
    ) {
      select(context, system, 1, 9);
      expect(editor.selection, const Selection(1, 2, 3, 2));
      select(context, system, 1, 3);
      expect(editor.selection, const Selection(1, 2, 1, 4));
      select(context, system, 0, 3);
      expect(editor.selection, const Selection(1, 1, 1, 4));
      // Within the line
      context.apply(system.move(2));
      expect(editor.selection, const Selection(1, 3, 1, 3));
      select(context, system, 2, 3);
      expect(editor.selection, const Selection(1, 3, 1, 4));
      expect(system.sentCount, 1);
    }, isInBrowser: true);

    testPage('leaves one cursor when a reader moves it', 'one\ntwo', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [Selection(1, 1, 1, 1), Selection(1, 3, 1, 3)];
      context
        ..update()
        ..apply(system.move(5));
      expect(editor.selections, const [Selection(2, 2, 2, 2)]);
    }, isInBrowser: true);

    testPage('takes a text for another line', 'one\ntwo\nthree', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(3, 6);
      context
        ..update()
        ..apply(system.type('zwei', start: 4, end: 7));
      expect(editor.value, 'one\nzwei\nthree');
      expect(editor.selection, const Selection(2, 5, 2, 5));
      expect(system.state, (
        text: 'one\nzwei\nthree',
        selectionStart: 8,
        selectionEnd: 8,
      ));
      // Behind the cursor, over the end of a line
      context.apply(system.type('+', start: 8, end: 9));
      expect(editor.value, 'one\nzwei+three');
      editor.position = const Position(1, 1);
      context
        ..update()
        ..apply(system.type('X', start: 5, end: 6));
      expect(editor.value, 'one\nzXei+three');
    });

    testPage('deletes in another line, in one step', 'one\ntwo\nthree', (
      editor,
      context,
      system,
      delegate,
    ) {
      editor.position = const Position(3, 6);
      context
        ..update()
        ..apply(system.type('', start: 3, end: 7));
      expect(editor.value, 'one\nthree');
      expect(editor.selection, const Selection(1, 4, 1, 4));
      expect(system.state.text, 'one\nthree');
      expect(delegate.calls, isEmpty);
      editor.model.undo();
      expect(editor.value, 'one\ntwo\nthree');
      expect(editor.selection, const Selection(3, 6, 3, 6));
    });

    testPage('changes another line in one step', 'one\ntwo', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(2, 4);
      context.update();
      for (final letter in ['a', 'b']) {
        context.apply(system.type(letter));
      }
      context.apply(system.type('uno dos tres', start: 0, end: 3));
      expect(editor.value, 'uno dos tres\ntwoab');
      context.apply(system.type('c'));
      for (final value in ['uno dos tres\ntwoab', 'one\ntwoab', 'one\ntwo']) {
        editor.model.undo();
        expect(editor.value, value);
      }
    });

    for (final (name, change, value, position) in [
      (
        'replaces',
        (_System it) => it.type('X', start: 0, end: 3),
        'X\ntwo\nthreeé',
        const Position(1, 2),
      ),
      (
        'deletes',
        (_System it) => it.type('', start: 3, end: 7),
        'one\nthreeé',
        const Position(1, 4),
      ),
      (
        'moves',
        (_System it) => it.move(5),
        'one\ntwo\nthreeé',
        const Position(2, 2),
      ),
    ]) {
      testPage(
        '$name in another line right behind a composition',
        'one\ntwo\nthree',
        (editor, context, system, _) {
          editor.position = const Position(3, 6);
          context
            ..update()
            ..apply(system.compose('e'))
            ..apply(system.compose('é'))
            ..apply(system.commit())
            ..apply(change(system));
          expect(editor.value, value);
          expect(editor.position, position);
          system.settle();
          expect(system.state.text, value);
        },
      );
    }

    group('changes nothing when the cursor has gone', () {
      for (final (name, change, text) in [
        (
          'before an accent',
          (_System it) => it.type('é', start: 2, end: 3),
          'one\ntwo',
        ),
        (
          'before a composition',
          (_System it) => it.compose('é', over: OffsetRange(2, 3)),
          'one\ntwo',
        ),
        (
          'before a second space',
          (_System it) => it.type('. ', start: 3, end: 4),
          'one \ntwo',
        ),
      ]) {
        testPage(name, text, (editor, context, system, _) {
          editor.position = Position(1, text.indexOf('\n') + 1);
          context.update();
          final late = change(system);
          editor.position = const Position(2, 1);
          context
            ..update()
            ..apply(late);
          expect(editor.value, text);
          expect(context.isComposing, isFalse);
          expect(system.state.text, editor.value);
        });
      }
    });

    testPage('takes a change where the cursor was long ago', 'one\ntwo', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 4);
      context.update();
      editor.position = const Position(2, 1);
      context.update();
      system.time += 1001;
      context.apply(system.type('é', start: 2, end: 3));
      expect(editor.value, 'oné\ntwo');
    });

    testPage(
      'only moves the cursor in a text to read',
      'one\ntwo',
      (editor, context, system, _) {
        for (final (offset, position) in const [
          (2, Position(1, 3)),
          (5, Position(2, 2)),
        ]) {
          context.apply(system.move(offset));
          expect(editor.position, position);
        }
        for (final change in [
          () => system.type('X', start: 0, end: 3),
          () => system.type('', start: 0, end: 3),
        ]) {
          context.apply(change());
          expect(editor.value, 'one\ntwo');
          expect(editor.position, const Position(2, 2));
          expect(system.state.text, 'one\ntwo');
        }
      },
      options: EditorOptions(readOnly: true),
      isInBrowser: true,
    );

    testPage('leaves a selection as it is', 'x\n  a\n    b\nq', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(2, 1, 3, 6);
      context
        ..update()
        ..apply(system.move(system.state.selectionEnd));
      expect(editor.value, 'x\n  a\n    b\nq');
      expect(editor.selection, const Selection(3, 6, 3, 6));
    }, isInBrowser: true);

    testPage('goes into folded lines', 'one\ntwo\nthree\nfour', (
      editor,
      context,
      system,
      _,
    ) {
      editor.viewModel.setHiddenAreas([const Range(2, 1, 3, 1)]);
      context
        ..update()
        ..apply(system.move(5));
      expect(editor.position, const Position(2, 2));
      expect(system.state.text, 'one\ntwo\nthree\nfour');
      expect(system.state.selectionEnd, 5);
      context.apply(system.type('o', start: 4, end: 5));
      expect(editor.value, 'one\nowo\nthree\nfour');
      context.apply(system.move(15));
      expect(editor.position, const Position(4, 2));
    }, isInBrowser: true);

    test('is the text, wherever a change is', () {
      final random = math.Random(1);
      T choose<T>(List<T> values) => values[random.nextInt(values.length)];
      var changeCount = 0;
      for (var i = 0; i < 1500; i++) {
        final eol = choose(['\n', '\r\n']);
        final lines = [
          for (var n = 1 + random.nextInt(8); n > 0; n--)
            choose(['', 'ab', 'a😀b', 'one two three four five', 'x']),
        ];
        withTestCodeEditor(
          lines.join(eol),
          options: EditorOptions(
            wordWrap: .wordWrapColumn,
            wordWrapColumn: choose([9, 80]),
          ),
          (editor) {
            var linesPerPage = 500;
            final system = _System();
            final context = EditContext(
              editor.viewModel,
              _Delegate(editor),
              send: system.send,
              stopInputMethod: system.stop,
              runLater: system.runLater,
              linesPerPage: () => linesPerPage,
              isInBrowser: true,
              now: () => i,
            );
            final model = editor.model;
            if (lines.length > 3 && random.nextBool()) {
              editor.viewModel.setHiddenAreas([const Range(2, 1, 3, 1)]);
            }
            String all() => model.getValue(eol: .lf);
            int offsetOf(Position position) => model.getValueLengthInRange(
              .fromPositions(const Position(1, 1), position),
              .lf,
            );
            Position place() => model.validatePosition(
              Position(
                1 + random.nextInt(model.lineCount),
                1 + random.nextInt(25),
              ),
            );
            for (var step = 0; step < 4; step++) {
              linesPerPage = choose([500, 3]);
              editor.selection = .fromPositions(
                place(),
                random.nextBool() ? place() : null,
              );
              context
                ..reset()
                ..update();
              final (:text, :selectionStart, selectionEnd: _) = system.state;
              if (text.contains('…')) {
                continue;
              }
              final before = all();
              final base =
                  offsetOf(editor.selection.startPosition) - selectionStart;
              expect(before.substring(base, base + text.length), text);
              int at() {
                final offset = random.nextInt(text.length + 1);
                // Not in a character.
                return offset > 0 && text.startsWith('\ude00', offset)
                    ? offset - 1
                    : offset;
              }

              final (a, b) = (at(), at());
              final (start, end) = (math.min(a, b), math.max(a, b));
              final reason =
                  '$i, $step: $before, $start to $end in ${system.state}';
              if (random.nextBool()) {
                select(context, system, start, end);
                expect(all(), before, reason: reason);
                expect(
                  offsetOf(editor.selection.startPosition),
                  base + start,
                  reason: reason,
                );
                expect(
                  offsetOf(editor.selection.endPosition),
                  base + end,
                  reason: reason,
                );
              } else {
                // What only deletes what is selected does nothing.
                final typed = choose(['', 'X', 'YZ']);
                final isSelection =
                    start == selectionStart && end == system.state.selectionEnd;
                if (typed.isEmpty && isSelection) {
                  continue;
                }
                context.apply(system.type(typed, start: start, end: end));
                changeCount++;
                expect(
                  all(),
                  before.replaceRange(base + start, base + end, typed),
                  reason: reason,
                );
              }
            }
          },
        );
      }
      expect(changeCount, greaterThan(1000));
    });

    // The page is only cut anew when the system tells no more of the key.
    for (final (name, position, meanwhile)
        in <(String, Position, void Function(TestCodeEditor editor))>[
          (
            'the cursor has gone up',
            const Position(4, 2),
            (editor) => editor.selection = const Selection(1, 1, 1, 1),
          ),
          (
            'the cursor has gone down',
            const Position(2, 2),
            (editor) => editor.selection = const Selection(4, 1, 4, 1),
          ),
          (
            'a program has added a line',
            const Position(4, 2),
            (editor) => editor.model.applyEdits([
              SingleEditOperation.insert(const Position(3, 1), 'new\n'),
            ]),
          ),
          (
            'another cursor has typed too',
            const Position(4, 2),
            (editor) => editor.model.applyEdits([
              SingleEditOperation.insert(const Position(1, 1), 'é'),
            ]),
          ),
        ]) {
      testPage(
        'changes only what is meant when $name behind a composition',
        'a\nb\nc\nd',
        (editor, context, system, _) {
          editor.selection = .fromPositions(position);
          context
            ..update()
            ..apply(system.compose('é'))
            ..apply(system.commit());
          meanwhile(editor);
          final before = editor.value;
          final isSame = before == system.state.text;
          context.apply(system.type('X', start: 0, end: 1));
          if (isSame) {
            expect(editor.value, before.replaceRange(0, 1, 'X'));
            return;
          }
          expect(editor.value, before);
          system.settle();
          expect(system.state.text, before);
          context.apply(system.type('X', start: 0, end: 1));
          expect(editor.value, before.replaceRange(0, 1, 'X'));
        },
      );
    }

    for (final (name, text, selections, configuration) in [
      (
        'a bracket',
        '(a',
        const [Selection(1, 1, 1, 2)],
        const LanguageConfiguration(
          autoClosingPairs: [AutoClosingPairConditional(open: '(', close: ')')],
        ),
      ),
      (
        'two words',
        'one\ntwo',
        const [Selection(1, 1, 1, 4), Selection(2, 1, 2, 4)],
        null,
      ),
      ('a line break', '  one\ntwo', const [Selection(1, 6, 2, 1)], null),
    ]) {
      testPage(
        'types nothing when a reader leaves $name that is selected',
        text,
        configuration: configuration,
        isInBrowser: true,
        (editor, context, system, delegate) {
          editor.selections = selections;
          context
            ..update()
            ..apply(system.move(system.state.selectionEnd));
          expect(editor.value, text);
          expect(editor.selections, [
            Selection.fromPositions(selections.first.endPosition),
          ]);
          expect(delegate.calls, isEmpty);
        },
      );
    }

    testPage('follows a browser on Linux', 'one\ntwo', (
      editor,
      context,
      system,
      _,
    ) {
      operatingSystem = .linux;
      context.apply(system.move(5));
      expect(editor.selection, const Selection(2, 2, 2, 2));
      select(context, system, 4, 7);
      expect(editor.selection, const Selection(2, 1, 2, 4));
      // The begin of the text is no sign for something else.
      context
        ..apply(system.move(0))
        ..apply(system.type('one\ntwo'));
      expect(editor.value, 'one\ntwoone\ntwo');
    }, isInBrowser: true);

    testPage('takes a late accent when another line has changed', 'ca\nx\ny', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 3);
      context
        ..update()
        ..apply(system.type('f'))
        ..apply(system.type('e'));
      final late = system.type('é', start: 3, end: 4);
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(3, 1), '-'),
      ]);
      context
        ..update()
        ..apply(late);
      expect(editor.value, 'café\nx\n-y');
      expect(editor.position, const Position(1, 5));
      expect(system.state.text, editor.value);
    });

    testPage('takes no late accent when its line has changed', 'cafe\nx', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 5);
      context.update();
      final late = system.type('é', start: 3, end: 4);
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), '-'),
      ]);
      context
        ..update()
        ..apply(late);
      expect(editor.value, '-cafe\nx');
    });

    testPage('takes the marks of Telex though an Enter comes late too', '', (
      editor,
      context,
      system,
      _,
    ) {
      final sentCount = system.sentCount;
      system.telexChanges('được\nrồi').toList().forEach(context.apply);
      expect(editor.value, 'được\nrồi');
      expect(system.sentCount, sentCount);
    });

    for (final (cursor, text, value) in [
      (9, 'the', 'the/x/end!'),
      (4, 'the', 'the/!x/end'),
      (4, 'th', 'th/x!/end'),
      (5, 'them', 'them/!x/end'),
    ]) {
      testPage(
        'has the cursor at $cursor behind "$text" in another line',
        'teh\nx\nend',
        (editor, context, system, _) {
          editor.position = const Position(3, 4);
          context
            ..update()
            ..apply(system.type(text, start: 0, end: 3, cursor: cursor))
            // On its way before the editor hears of the other one.
            ..apply(system.type('!'));
          expect(editor.value, value.replaceAll('/', '\n'));
          expect(system.state.text, editor.value);
        },
      );
    }

    testPage(
      'has the selection of the system in front of a change',
      'ab\nteh',
      (editor, context, system, _) {
        editor.position = const Position(1, 1);
        context.update();
        final state = (text: 'ab\nthe', selectionStart: 0, selectionEnd: 1);
        system.state = state;
        context.apply(
          const TextInputChange(
            oldText: 'ab\nteh',
            start: 3,
            end: 6,
            text: 'the',
            selectionStart: 0,
            selectionEnd: 1,
          ),
        );
        expect(editor.value, 'ab\nthe');
        expect(editor.selection, const Selection(1, 1, 1, 2));
        expect(system.state, state);
        editor.model.undo();
        expect(editor.value, 'ab\nteh');
      },
    );

    testPage('takes no late accent in a line with the same text', 'ba\nx\nba', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(1, 3);
      context.update();
      final late = system.type('á', start: 1, end: 2);
      editor.position = const Position(3, 1);
      context.update();
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(2, 1), '-'),
      ]);
      context
        ..update()
        ..apply(late);
      expect(editor.value, 'ba\n-x\nba');
    });

    testPage(
      'types a late text at the cursor if its line has changed',
      'one\ntwo\nthree',
      (editor, context, system, _) {
        editor.position = const Position(3, 6);
        context.update();
        // An input method can begin so, with its cursor in front of what it writes.
        final late = system.type(' ka', cursor: system.state.selectionEnd);
        editor.model.applyEdits([
          SingleEditOperation.insert(const Position(2, 1), '-'),
        ]);
        context
          ..update()
          ..apply(late);
        expect(editor.value, 'one\n-two\nthree ka');
      },
    );

    testPage(
      'takes nothing that Linux deletes late in a line with the same text',
      'ba\nx\nba',
      (editor, context, system, _) {
        operatingSystem = .linux;
        editor.position = const Position(3, 3);
        context.update();
        final changes = [
          system.move(7),
          _tell(system, (text: 'ba\nx\nb', selectionStart: 6, selectionEnd: 6)),
          system.type('á'),
        ];
        editor.position = const Position(1, 3);
        context.update();
        editor.model.applyEdits([
          SingleEditOperation.insert(const Position(2, 1), '-'),
        ]);
        context.update();
        changes.forEach(context.apply);
        // The letter goes to the cursor.
        expect(editor.value, 'baá\n-x\nba');
      },
    );

    testPage(
      'has a letter once that Linux deletes and writes again',
      'one\ntwo',
      (editor, context, system, _) {
        operatingSystem = .linux;
        editor.selections = const [
          Selection(1, 4, 1, 4),
          Selection(2, 4, 2, 4),
        ];
        context.update();
        final before = system.state;
        final changes = [
          system.type('e'),
          system.move(4),
          _tell(system, before),
          system.type('ê'),
          system.move(4),
          system.type('x'),
        ];
        changes.forEach(context.apply);
        expect(editor.value, 'oneêx\ntwoêx');
      },
    );

    testPage(
      'types a letter behind a move out of a long selection',
      'x\n' * 60000,
      (editor, context, system, _) {
        editor.selection = const Selection(2, 1, 59000, 1);
        context.update();
        final changes = [
          system.move(system.state.selectionEnd),
          system.type('a'),
        ];
        changes.forEach(context.apply);
        expect(editor.model.getLineContent(59000), 'ax');
        expect(editor.position, const Position(59000, 2));
      },
      isInBrowser: true,
    );

    testPage(
      'shows the cursor and not a change that is elsewhere, also in redo',
      'teh\n${'x\n' * 400}end',
      (editor, context, system, _) {
        editor.position = const Position(402, 4);
        context.update();
        final events = <ViewEvent>[];
        final handler = _Events(events);
        editor.viewModel.addViewEventHandler(handler);
        addTearDown(handler.dispose);
        context.apply(
          system.type(
            'the',
            start: 0,
            end: 3,
            cursor: system.state.text.length,
          ),
        );
        expect(editor.model.getLineContent(1), 'the');
        expect(editor.position, const Position(402, 4));
        expect([
          for (final it in events.whereType<ViewRevealRangeRequestEvent>())
            it.range.startLineNumber,
        ], everyElement(402));
        editor.model
          ..undo()
          ..redo();
        expect(editor.model.getLineContent(1), 'the');
        expect(editor.position, const Position(402, 4));
      },
    );

    testPage(
      'takes a late accent where the page begins within a wrapped line',
      '${'word ' * 30}cafe\nx',
      (editor, context, system, _) {
        editor.position = const Position(1, 155);
        context.update();
        final end = system.state.selectionEnd;
        expect(system.state.text, isNot(startsWith('word ' * 30)));
        final late = system.type('é', start: end - 1, end: end);
        editor.model.applyEdits([
          SingleEditOperation.insert(const Position(2, 1), '-'),
        ]);
        context
          ..update()
          ..apply(late);
        expect(editor.value, '${'word ' * 30}café\n-x');
      },
      linesPerPage: 3,
      options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 20),
    );

    for (final (name, isBefore) in [('at', false), ('before', true)]) {
      testPage(
        'has the cursor $name the begin of a page within a line',
        '${'word ' * 30}cafe\nx',
        (editor, context, system, _) {
          editor.position = const Position(1, 155);
          context.update();
          final end = system.state.selectionEnd;
          final late = system.type('é', start: end - 1, end: end);
          editor.model.applyEdits([
            SingleEditOperation.insert(const Position(2, 1), '-'),
          ]);
          final begin = Position(1, 155 - end);
          if (isBefore) {
            context.update();
            editor.position = begin.delta(0, -1);
          } else {
            editor.position = begin;
            context.update();
          }
          context.apply(late);
          expect(editor.value, '${'word ' * 30}caf${isBefore ? 'e' : 'é'}\n-x');
        },
        linesPerPage: 3,
        options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 20),
      );
    }

    testPage(
      'loses a move when the text is another one behind a composition',
      'one\ntwo',
      (editor, context, system, delegate) {
        editor.position = const Position(1, 4);
        context
          ..update()
          ..apply(system.compose('é'));
        delegate.whenEnded = () => editor.model.setValue('new');
        context.apply(system.move(6));
        expect(editor.value, 'new');
        expect(system.state.text, 'new');
      },
      isInBrowser: true,
    );

    testPage('takes words of Telex that come late at two cursors', '\nx', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selections = const [Selection(1, 1, 1, 1), Selection(2, 2, 2, 2)];
      context.update();
      final before = system.state;
      final changes = [
        system.type('t'),
        system.type('i'),
        system.type('e'),
        system.type('tiê', start: 0, end: 3),
        system.type('n'),
      ];
      expect(before.text, '\nx');
      changes.forEach(context.apply);
      expect(editor.value, 'tiên\nxtiên');
      expect(system.state.text, 'tiên\nxtiên');
    });

    testPage('has a new line in the place of a line break', '  one\ntwo', (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 6, 2, 1);
      context
        ..update()
        // The text is the same, so the system names only the cursor.
        ..apply(system.move(6));
      // With the indentation, so it was typed.
      expect(editor.value, '  one\n  two');
      expect(editor.position, const Position(2, 3));
    });

    for (final (name, change, value, position)
        in <
          (String, TextInputChange Function(_System system), String, Position)
        >[
          (
            'a move',
            (system) => system.move(7),
            'oneé\ntwo\nthree',
            const Position(2, 3),
          ),
          (
            'a move up',
            (system) => system.move(1),
            'oneé\ntwo\nthree',
            const Position(1, 2),
          ),
          (
            'a change',
            (system) => system.type('X', start: 5, end: 8),
            'oneé\nX\nthree',
            const Position(2, 2),
          ),
        ]) {
      testPage('$name to another place ends a composition', 'one\ntwo\nthree', (
        editor,
        context,
        system,
        delegate,
      ) {
        editor.selection = const Selection(1, 4, 1, 4);
        context
          ..update()
          ..apply(system.compose('é'))
          ..apply(change(system));
        expect(editor.value, value);
        expect(editor.position, position);
        expect(context.isComposing, isFalse);
      });
    }

    for (final (name, text, selection, change, value)
        in <
          (
            String,
            String,
            Selection,
            TextInputChange Function(_System system),
            String,
          )
        >[
          (
            'around a word',
            'one xy\nz',
            const Selection(1, 1, 1, 4),
            (system) => system.type('Q', start: 2, end: 5),
            '"one" Qz',
          ),
          (
            'in front of a space',
            'one  xy\nz',
            const Selection(1, 5, 1, 5),
            (system) => system.type('Q', start: 6, end: 9),
            'one "" Qz',
          ),
        ]) {
      testPage(
        'changes what is meant when a composed quote is closed $name',
        text,
        (editor, context, system, _) {
          editor.selection = selection;
          context
            ..update()
            ..apply(system.compose('"'))
            ..apply(change(system));
          expect(editor.value, value);
          expect(context.isComposing, isFalse);
        },
        configuration: const LanguageConfiguration(
          autoClosingPairs: [AutoClosingPairConditional(open: '"', close: '"')],
          surroundingPairs: [AutoClosingPair(open: '"', close: '"')],
        ),
      );
    }

    testPage(
      'closes a composed quote before the cursor goes',
      'one \n\nthree',
      (editor, context, system, _) {
        editor.selection = const Selection(1, 5, 1, 5);
        context
          ..update()
          ..apply(system.compose('"'))
          ..apply(system.move(6));
        expect(editor.value, 'one ""\n\nthree');
        expect(editor.position, const Position(2, 1));
      },
      configuration: const LanguageConfiguration(
        autoClosingPairs: [AutoClosingPairConditional(open: '"', close: '"')],
      ),
    );

    testPage(
      'deletes behind the cursor, where another was before',
      'one\ntwo',
      (editor, context, system, _) {
        editor.selection = const Selection(1, 4, 2, 1);
        context.update();
        system.time += 100;
        editor.selection = const Selection(2, 1, 2, 1);
        context
          ..update()
          ..apply(system.type('', start: 3, end: 4));
        expect(editor.value, 'onetwo');
      },
    );

    testPage('changes nothing by a text that is old', 'one\ntwo', (
      editor,
      context,
      system,
      _,
    ) {
      final change = system.type('', start: 4, end: 7);
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), 'zero\n'),
      ]);
      context
        ..update()
        ..apply(change);
      expect(editor.value, 'zero\none\ntwo');
      expect(system.state.text, 'zero\none\ntwo');
    });

    testPage('knows the other end of a long selection', 'ab\n' * 9, (
      editor,
      context,
      system,
      _,
    ) {
      editor.selection = const Selection(1, 2, 8, 2);
      context.update();
      expect(system.state, (
        text: 'ab\nab\n…ab\nab\n',
        selectionStart: 1,
        selectionEnd: 11,
      ));
      select(context, system, 8, 11);
      expect(editor.selection, const Selection(7, 2, 8, 2));
    }, linesPerPage: 2);

    testPage(
      'has a limit, and stays the same for most letters',
      '${'x' * 60000}|${'y' * 60000}',
      (editor, context, system, _) {
        editor.position = const Position(1, 60001);
        context.update();
        final (:text, :selectionStart, :selectionEnd) = system.state;
        // Half of it is the step in which the limit moves.
        expect(selectionStart, inInclusiveRange(12500, 25000));
        expect(selectionEnd, selectionStart);
        expect(text.length - selectionEnd, inInclusiveRange(12500, 25000));
        expect(text[selectionStart], '|');
        final count = system.sentCount;
        for (var i = 0; i < 100; i++) {
          context.apply(system.type('z'));
        }
        expect(system.sentCount, count);
        expect(editor.selection, const Selection(1, 60101, 1, 60101));
        context.apply(system.move(selectionStart - 100));
        expect(system.sentCount, count);
        expect(editor.selection, const Selection(1, 59901, 1, 59901));
        // At the limit, and one behind it
        for (final (cursor, length) in [(62500, 25000), (62501, 12501)]) {
          editor.position = Position(1, cursor + 1);
          context.update();
          expect(system.state.selectionStart, length);
        }
      },
    );

    // The next ones come late, as a program has changed another line.
    void lateTest(
      String name,
      String text,
      TextInputChange Function(_System system) change,
      String value, {
      required Position from,
      Selection? to,
      Selection? selection,
      LanguageConfiguration? configuration,
    }) => testPage(name, text, (editor, context, system, _) {
      editor.position = from;
      context.update();
      final late = change(system);
      if (to != null) {
        editor.selection = to;
        context.update();
      }
      editor.model.applyEdits([
        SingleEditOperation.insert(Position(editor.model.lineCount, 1), '-'),
      ]);
      context
        ..update()
        ..apply(late);
      expect(editor.value, value);
      if (selection != null) {
        expect(editor.selection, selection);
      }
    }, configuration: configuration);

    lateTest(
      'has the cursor of a late accent in a line that is not the first',
      'x\nca\ny',
      (system) => system.type('á', start: 3, end: 4, cursor: 3),
      'x\ncá\n-y',
      from: const Position(2, 3),
      selection: const Selection(2, 2, 2, 2),
    );
    lateTest(
      'leaves the cursor where the user has moved it in the line',
      'ca fe\nx',
      (system) => system.type('á', start: 1, end: 2),
      'cá fe\n-x',
      from: const Position(1, 3),
      to: const Selection(1, 6, 1, 6),
      selection: const Selection(1, 6, 1, 6),
    );
    lateTest(
      'takes a late change of what is selected now as no typing',
      'a"\nx',
      (system) => system.type('', start: 0, end: 1),
      '"\n-x',
      from: const Position(1, 2),
      to: const Selection(1, 1, 1, 3),
      configuration: const LanguageConfiguration(
        surroundingPairs: [AutoClosingPair(open: '"', close: '"')],
      ),
    );
    lateTest(
      'does not move late',
      'one\ntwo',
      (system) => system.move(2),
      'one\n-two',
      from: const Position(1, 1),
      selection: const Selection(1, 1, 1, 1),
    );
    lateTest(
      'changes nothing late in the line where no cursor was',
      'one two\nx',
      (system) => system.type('ONE', start: 0, end: 3),
      'one two\n-x',
      from: const Position(1, 8),
      selection: const Selection(1, 8, 1, 8),
    );

    for (final system in <OperatingSystem>[.macintosh, .windows]) {
      testPage(
        'takes a late accent where a reader has moved to on ${system.name}',
        'one\ntwo\nx',
        (editor, context, sender, _) {
          operatingSystem = system;
          context.apply(sender.move(7));
          final late = sender.type('ó', start: 6, end: 7);
          editor.model.applyEdits([
            SingleEditOperation.insert(const Position(3, 1), '-'),
          ]);
          context
            ..update()
            ..apply(late);
          expect(editor.value, 'one\ntwó\n-x');
        },
      );
    }

    testPage('takes a late accent where a text went to', 'one\ntwx\nx', (
      editor,
      context,
      system,
      _,
    ) {
      context.apply(system.type('o', start: 6, end: 7));
      final late = system.type('ó', start: 6, end: 7);
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(3, 1), '-'),
      ]);
      context
        ..update()
        ..apply(late);
      expect(editor.value, 'one\ntwó\n-x');
    });

    testPage(
      'takes no late accent when something else is selected',
      'ab c\nxy',
      (editor, context, system, _) {
        editor.position = const Position(1, 3);
        context.update();
        final late = system.type('ß', start: 1, end: 2);
        // It begins in the same line.
        editor.selection = const Selection(1, 4, 2, 2);
        context
          ..update()
          ..apply(late);
        expect(editor.value, 'ab c\nxy');
        expect(editor.selection, const Selection(1, 4, 2, 2));
      },
    );

    for (final (name, change, value, selection) in [
      (
        'begins with the change',
        (_System it) => it.replace(0, 3, 'uno', 0, 5),
        'uno\nteh\nxy',
        const Selection(1, 1, 2, 2),
      ),
      (
        'is behind the change',
        (_System it) => it.replace(4, 7, 'the', 9, 9),
        'one\nthe\nxy',
        const Selection(3, 2, 3, 2),
      ),
      (
        'is in front of the new text',
        (_System it) => it.replace(4, 7, 'the', 4, 4),
        'one\nthe\nxy',
        const Selection(2, 4, 2, 4),
      ),
    ]) {
      testPage('has a selection of the system that $name', 'one\nteh\nxy', (
        editor,
        context,
        system,
        _,
      ) {
        editor.position = const Position(3, 3);
        context
          ..update()
          ..apply(change(system));
        expect(editor.value, value);
        expect(editor.selection, selection);
      });
    }

    testPage('keeps a change of a program out of its step', 'one\ntwo', (
      editor,
      context,
      system,
      _,
    ) {
      editor.position = const Position(2, 4);
      context
        ..update()
        ..apply(system.type('uno', start: 0, end: 3));
      editor.model
        ..pushEditOperations(null, [
          SingleEditOperation.insert(const Position(2, 1), '-'),
        ], null)
        ..undo();
      expect(editor.value, 'uno\ntwo');
    });
  });

  // What upstream has recorded of input methods in browsers, in
  // textAreaInput.test.ts: what they do, and the text and the cursor at the end. Its
  // events of the browser have no counterpart.
  group('TextAreaInput', () {
    void testRecording(
      String name,
      OperatingSystem system,
      List<TextInputChange> Function(_System system) record,
      String value,
      int cursor,
    ) => testInput(name, 'aaaa', (editor, context, input, _) {
      final previous = operatingSystem;
      operatingSystem = system;
      addTearDown(() => operatingSystem = previous);
      editor.position = const Position(1, 3);
      context.update();
      final sentCount = input.sentCount;
      final changes = record(input);
      final hasComposition = changes.any((it) => it.composing != null);
      var wasComposing = false;
      for (final change in changes) {
        context.apply(change);
        wasComposing |= context.isComposing;
      }
      input.settle();
      expect(editor.value, value);
      expect(
        editor.selection,
        Selection.fromPositions(editor.model.getPositionAt(cursor)),
      );
      expect(wasComposing, hasComposition);
      expect(context.isComposing, isFalse);
      // Nothing disturbed the input method. Only another line is a new state, unless
      // the system has a page with both.
      final isOther = value.contains('\n') && !input.state.text.contains('\n');
      expect(input.sentCount, sentCount + (isOther ? 1 : 0));
      expect(input.stopCount, 0);
    });

    testRecording(
      'macOS - Chrome - Korean using 2-Set Korean (1)',
      .macintosh,
      (it) => [
        for (final text in ['ㅇ', '아', '악', '아']) it.compose(text),
        it.commit(),
        it.compose('가'),
        it.commit(),
      ],
      'aa아가aa',
      4,
    );

    testRecording(
      'macOS - Chrome - Korean using 2-Set Korean (2)',
      .macintosh,
      (it) => [
        for (final text in ['ㅂ', '벼', '병']) it.compose(text),
        it.commit(),
      ],
      'aa병aa',
      3,
    );

    testRecording(
      'macOS - Chrome - Japanese using Hiragana (Google)',
      .macintosh,
      (it) => [
        for (final text in ['ｓ', 'せ', 'せｎ', 'せん', 'せんｓ', 'せんせ', 'せんせい'])
          it.compose(text),
        it.commit('せんせい'),
      ],
      'aaせんせいaa',
      6,
    );

    testRecording(
      'macOS - Chrome - Chinese using Pinyin - Traditional',
      .macintosh,
      (it) => [
        for (final text in ['x', 'xu', '需']) it.compose(text),
        it.commit(),
      ],
      'aa需aa',
      3,
    );

    testRecording(
      'macOS - Chrome - long press with arrow keys',
      .macintosh,
      (it) => [
        it.type('o'),
        it.compose('ô', over: OffsetRange(2, 3), selected: OffsetRange(0, 1)),
        it.compose('ö', selected: OffsetRange(0, 1)),
        it.commit('ö'),
      ],
      'aaöaa',
      3,
    );

    testRecording(
      'macOS - Chrome - pressing quotes on US Intl',
      .macintosh,
      (it) => [
        it.compose("'"),
        it.commit("'"),
        it.compose("'"),
        it.commit("';"),
      ],
      "aa'';aa",
      5,
    );

    testRecording(
      'macOS - Chrome - inserting emoji using ctrl+cmd+space',
      .macintosh,
      (it) => [it.type('🥳')],
      'aa🥳aa',
      4,
    );

    testRecording(
      'macOS - Firefox - long press with mouse',
      .macintosh,
      (it) => [it.type('e'), it.type('è', start: 2, end: 3)],
      'aaèaa',
      3,
    );

    testRecording(
      'macOS - Firefox - inserting emojis',
      .macintosh,
      (it) => [it.type('😍')],
      'aa😍aa',
      4,
    );

    testRecording(
      'macOS - Safari - Chinese - issue #119469',
      .macintosh,
      (it) => [
        it.compose('f', selected: OffsetRange(0, 1)),
        it.commit('f'),
        it.type('\n'),
      ],
      'aaf\naa',
      4,
    );

    testRecording(
      'Windows - Chrome - Japanese using Hiragana',
      .windows,
      (it) => [
        for (final text in ['ｓ', 'せ', 'せｎ', 'せん', 'せんｓ', 'せんせ', 'せんせい'])
          it.compose(text),
        it.commit('せんせい'),
      ],
      'aaせんせいaa',
      6,
    );

    testRecording(
      'Windows 11 - Chrome - Japanese using Hiragana',
      .windows,
      (it) => [
        for (final text in ['ｓ', 'せ', 'せｎ', 'せん', 'せんｓ', 'せんせ', 'せんせい'])
          it.compose(text),
        it.commit('せんせい'),
      ],
      'aaせんせいaa',
      6,
    );

    testRecording(
      'Windows - Chrome - Korean (1)',
      .windows,
      (it) => [
        for (final text in ['ㅇ', '아', '악', '아']) it.compose(text),
        it.commit(),
        it.compose('가'),
        it.commit(),
      ],
      'aa아가aa',
      4,
    );

    testRecording(
      'Windows 11 - Chrome - Korean (1)',
      .windows,
      (it) => [
        for (final text in ['ㅇ', '아', '악', '아']) it.compose(text),
        it.commit(),
        it.compose('가'),
        it.commit(),
        it.type('', start: 3, end: 4),
        it.type('가'),
      ],
      'aa아가aa',
      4,
    );

    testRecording(
      'Windows - Chrome - Korean (2)',
      .windows,
      (it) => [
        for (final text in ['ㅎ', '하', '한', '한']) it.compose(text),
        it.commit(),
        for (final text in ['ㄱ', '그', '글']) it.compose(text),
        it.commit('글'),
        it.type(' '),
      ],
      'aa한글 aa',
      5,
    );

    testRecording(
      'Windows 11 - Chrome - Korean (2)',
      .windows,
      (it) => [
        for (final text in ['ㅎ', '하', '한', '한']) it.compose(text),
        it.commit(),
        for (final text in ['ㄱ', '그', '글']) it.compose(text),
        it.commit(),
        it.type('', start: 3, end: 4),
        it.type('글'),
      ],
      'aa한글aa',
      4,
    );

    testRecording(
      'Windows - Chrome - Chinese',
      .windows,
      (it) => [
        for (final text in ['n', 'ni', '你']) it.compose(text),
        it.commit(),
        for (final text in ['h', 'ha', 'hao', '好']) it.compose(text),
        it.commit(),
      ],
      'aa你好aa',
      4,
    );

    testRecording(
      'Windows 11 - Chrome - Chinese',
      .windows,
      (it) => [
        for (final text in ['n', 'ni', '你']) it.compose(text),
        it.commit(),
        for (final text in ['h', 'ha', 'hao', '好']) it.compose(text),
        it.commit(),
      ],
      'aa你好aa',
      4,
    );

    testRecording(
      'Linux - Chrome - Korean',
      .linux,
      (it) => [
        for (final text in ['ㄱ', '가', '각']) it.compose(text),
        it.commit(),
      ],
      'aa각aa',
      3,
    );
  });
}
