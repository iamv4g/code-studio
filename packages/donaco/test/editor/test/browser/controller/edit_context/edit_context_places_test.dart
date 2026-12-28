import 'dart:collection';
import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/edit_context.dart';
import 'package:donaco/src/editor/browser/view/view_controller.dart';
import 'package:donaco/src/editor/common/cursor/cursor_type_edit_operations.dart'
    show ReplacedText;
import 'package:test/test.dart';

import '../../test_code_editor.dart';

/// How many times each kind is tried. 6000 were tried when this was written.
const _kRuns = 150;

/// A letter that can be told from each other one. [change] is the number of the
/// change of the system that typed it, or 0.
class _Letter(final String text, final int change);

extension on List<_Letter> {
  String get text => map((letter) => letter.text).join();

  /// Puts [text] in the place of the letters between [start] and [end], and leaves
  /// what both have in common at the ends. Gives the letters that went.
  List<_Letter> replace(int start, int end, String text, int change) {
    var from = 0;
    while (start < end &&
        from < text.length &&
        this[start].text == text[from]) {
      start++;
      from++;
    }
    var to = text.length;
    while (start < end && from < to && this[end - 1].text == text[to - 1]) {
      end--;
      to--;
    }
    final removed = sublist(start, end);
    replaceRange(start, end, [
      for (final letter in text.substring(from, to).split(''))
        _Letter(letter, change),
    ]);
    return removed;
  }
}

/// What the system has done and the editor has not heard of yet.
typedef _Message = ({
  int number,
  String kind,
  TextInputChange change,

  /// The letters that it has taken from its text.
  List<_Letter> removed,

  /// Whether each cursor has to get the text.
  bool isTyping,
});

typedef _Kind = ({
  String name,

  /// Whether the editor and the system hear of each other some time later.
  bool isLate,
  bool hasDictation,
  bool hasProgram,
  bool hasComposition,
  int cursorCount,

  /// Whether the system has the whole page, for a screen reader.
  bool hasPage,
});

/// A system with a text of its own and somebody who types. Each letter is known, so
/// that it shows when the editor takes one that the system has not named.
class _System(
  final TestCodeEditor _editor,
  final math.Random _random,
  final _Kind _kind,
) implements ICommandDelegate {
  late final EditContext _context;

  /// What has happened, for a test that fails.
  final List<String> log = [];

  /// The letters of the editor.
  late final List<_Letter> _letters;

  // ---- The system

  List<_Letter> _known = [];
  int _start = 0;
  int _end = 0;
  OffsetRange? _composing;
  bool get isComposing => _composing != null;

  final Queue<(TextInputState, List<_Letter>)> _toSystem = Queue();
  final Queue<_Message> _toEditor = Queue();
  final List<void Function()> _later = [];
  int _changeCount = 0;

  /// How often the user or a program has done something since all was heard.
  int _otherCount = 0;

  // ---- What the change that is told now has done

  final List<List<_Letter>> _removed = [];
  int _insertedLength = 0;
  int _toldChange = 0;

  void begin() {
    _letters = [
      for (final letter in _editor.value.split('')) _Letter(letter, 0),
    ];
    _editor.model.onDidChangeContent.listen((event) {
      for (final change in event.changes) {
        _insertedLength += change.text.length;
        _removed.add(
          _letters.replace(
            change.rangeOffset,
            change.rangeOffset + change.rangeLength,
            change.text,
            _toldChange,
          ),
        );
      }
    });
    _context = EditContext(
      _editor.viewModel,
      this,
      send: _send,
      now: () => 0,
      stopInputMethod: () {
        // A new connection
        _composing = null;
        _toSystem.clear();
        _toEditor.clear();
        _context.update();
        _hear();
      },
      runLater: _later.add,
      linesPerPage: () => _kind.hasPage ? 500 : null,
      isInBrowser: false,
    )..update();
    _hear();
  }

  /// The lines that the system has a text of.
  (int, int) get _shownLines => switch (_editor.selection) {
    _ when _kind.hasPage => (1, _editor.model.lineCount),
    Selection(:final startLineNumber, :final endLineNumber) => (
      startLineNumber,
      endLineNumber,
    ),
  };

  void _send(TextInputState state) {
    final (startLineNumber, endLineNumber) = _shownLines;
    final model = _editor.model;
    final letters = _letters.sublist(
      model.getOffsetAt(Position(startLineNumber, 1)),
      model.getOffsetAt(
        Position(endLineNumber, model.getLineMaxColumn(endLineNumber)),
      ),
    );
    expect(state.text, letters.text);
    _toSystem.add((state, letters));
  }

  /// The system gets a text.
  void _hear() {
    final (state, letters) = _toSystem.removeFirst();
    _known = letters;
    _start = state.selectionStart;
    _end = state.selectionEnd;
    _composing = null;
    log.add('heard "${state.text}" $_start-$_end');
  }

  /// The system changes its text, and tells it later.
  void _change(
    String kind,
    int start,
    int end,
    String text, {
    bool isComposing = false,
    bool isTyping = false,
  }) {
    final oldText = _known.text;
    // On Windows and Linux a composition takes the place of the selection, and that
    // is not told.
    final isSilent =
        isComposing && _composing == null && operatingSystem != .macintosh;
    final selected = _known.sublist(_start, _end);
    final removed = _known.replace(start, end, text, ++_changeCount);
    _start = _end = start + text.length;
    _composing = isComposing
        ? OffsetRange.ofStartAndLength(start, text.length)
        : null;
    // The engine for Linux names all that is left when it deletes something.
    final isWhole = operatingSystem == .linux && text.isEmpty && start < end;
    _tell(
      kind,
      TextInputChange(
        oldText: oldText,
        start: isWhole ? 0 : start,
        end: isWhole
            ? 0
            : isSilent
            ? start
            : end,
        text: isWhole ? _known.text : text,
        selectionStart: _start,
        selectionEnd: _start,
        composing: _composing,
      ),
      removed: [...removed, if (isTyping) ...selected],
      isTyping: isTyping,
    );
  }

  void _tell(
    String kind,
    TextInputChange change, {
    List<_Letter> removed = const [],
    bool isTyping = false,
  }) {
    final TextInputChange(:oldText, :start, :end, :text) = change;
    log.add('$kind#$_changeCount "$oldText" $start-$end="$text"');
    _toEditor.add((
      number: _changeCount,
      kind: kind,
      change: change,
      removed: removed,
      isTyping: isTyping,
    ));
  }

  /// The engine for Linux tells the cursor once more behind a text.
  void _tellCursor() {
    if (operatingSystem == .linux) {
      _tell(
        'cursor',
        TextInputChange(
          oldText: _known.text,
          start: 0,
          end: 0,
          text: '',
          selectionStart: _start,
          selectionEnd: _start,
        ),
      );
    }
  }

  // ---- The editor

  /// The text of the editor with its cursors.
  String get _shown {
    final Selection(:startLineNumber, :endLineNumber) = _editor.selection;
    return '${_editor.value.replaceAll('\n', '/')} '
        '${_editor.selections.join(' ')} of $startLineNumber-$endLineNumber';
  }

  /// The letters before and behind each cursor, or null at the ends of the text.
  List<(_Letter?, _Letter?)> get _lettersBesideCursors => [
    for (final selection in _editor.selections)
      if (_editor.model.getOffsetAt(selection.position) case final offset)
        (
          offset == 0 ? null : _letters[offset - 1],
          _letters.elementAtOrNull(offset),
        ),
  ];

  /// The editor gets a change.
  void _apply() {
    final (:number, :kind, :change, removed: named, :isTyping) = _toEditor
        .removeFirst();
    final model = _editor.model;
    final selections = _editor.selections;
    final selected = {
      for (final selection in selections)
        ..._letters.sublist(
          model.getOffsetAt(selection.startPosition),
          model.getOffsetAt(selection.endPosition),
        ),
    };
    final selectedLength = model.getValueInRange(selections.first).length;
    final besides = _lettersBesideCursors;
    _removed.clear();
    _insertedLength = 0;
    _toldChange = number;
    _context.apply(change);
    _toldChange = 0;
    log.add('  $kind#$number is told: $_shown');

    for (final letters in _removed) {
      final isSame = selections.length > 1 && letters.text == named.text;
      for (final letter in letters) {
        if (!isSame &&
            !named.contains(letter) &&
            !selected.contains(letter) &&
            // The same letter typed again: when the system has got its text back, or
            // where the editor puts it behind what is selected.
            !(letter.change != 0 &&
                named.any((other) => other.text == letter.text))) {
          fail('$kind takes "${letter.text}", which it does not name');
        }
      }
    }
    final besidesNow = _lettersBesideCursors;
    if (besidesNow.length == besides.length) {
      for (final (i, (before, after)) in besidesNow.indexed) {
        final first = selections.first.position;
        final position = selections[i].position;
        // From the change to the first cursor the line is typed again, and a cursor
        // between them has no place in that. On Linux what is typed instead of what
        // is deleted comes next.
        if ((position.lineNumber != first.lineNumber ||
                !position.isBefore(first)) &&
            kind != 'delete' &&
            before != besides[i].$1 &&
            after != besides[i].$2 &&
            before?.change != number &&
            // The same letter was there.
            !selected.contains(before) &&
            !named.contains(before)) {
          fail('$kind moves a cursor');
        }
      }
    }
    final length = change.text.length;
    if (isTyping &&
        _insertedLength != selections.length * length &&
        // Behind what is selected now, Flutter tells it as what is typed over that.
        _insertedLength != selections.length * (selectedLength + length) &&
        // Over a selection from before that ends at the cursor it is taken for an
        // accent for what stands there, and comes to the cursors behind the same.
        !(change.start < change.end &&
            selections.first.isEmpty &&
            selections.length > 1 &&
            _insertedLength > 0)) {
      fail('$kind types $_insertedLength letters');
    }
  }

  @override
  void startComposition() => _editor.viewModel.startComposition();

  @override
  void endComposition() => _editor.viewModel.endComposition('keyboard');

  @override
  void type(String text) => _editor.viewModel.type(text);

  @override
  void compositionType(
    String text, {
    required int replacePrevCharCount,
    required int replaceNextCharCount,
    required int positionDelta,
    ReplacedText? replaced,
  }) => _editor.viewModel.compositionType(
    text,
    replacePrevCharCount: replacePrevCharCount,
    replaceNextCharCount: replaceNextCharCount,
    positionDelta: positionDelta,
    replaced: replaced,
  );

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();

  // ---- What happens

  T _choose<T>(List<T> values) => values[_random.nextInt(values.length)];

  /// Lets one thing happen.
  void step() {
    if (_kind.isLate && _random.nextBool()) {
      switch (_random.nextInt(3)) {
        case 0 when _toSystem.isNotEmpty:
          _hear();
        case 1 when _toEditor.isNotEmpty:
          _apply();
        case 2:
          _settle();
      }
      return;
    }
    if (!_kind.isLate) {
      finish();
    }
    // Nobody is slower than that.
    while (_toSystem.length > 1) {
      _hear();
    }
    while (_toEditor.length > 2) {
      _apply();
    }
    if (_composing case OffsetRange(:final start, :final endExclusive)?) {
      _compose(start, endExclusive);
    } else {
      _type();
    }
  }

  void _compose(int start, int end) {
    switch (_random.nextInt(11)) {
      case < 5:
        final text = _choose(['か', 'vi', 'y']);
        _change('compose', start, end, text, isComposing: true);
      case < 9:
        _change('commit', start, end, _choose(['か', 'vin']));
        _tellCursor();
        if (_random.nextBool()) {
          // As the next syllable in Korean
          _change('compose again', _start, _start, 'z', isComposing: true);
        }
        if (!_kind.isLate) {
          while (_toEditor.isNotEmpty) {
            _apply();
          }
        }
      case 9:
        _click();
      case _ when _kind.hasProgram:
        _changeByProgram();
    }
  }

  void _type() {
    final hasSelection = _start != _end;
    switch (_random.nextInt(12)) {
      case < 3:
        _change(
          'type',
          _start,
          _end,
          _choose(['e', 'o', 'd', 'w', ' ', '\n']),
          isTyping: true,
        );
        _tellCursor();
      case < 6 when !hasSelection && operatingSystem != .windows:
        _changeWord();
      case 6
          when !hasSelection &&
              operatingSystem == .macintosh &&
              _start > 0 &&
              _known[_start - 1].text == ' ':
        _change('full stop', _start - 1, _start, '. ');
      case 7 when _kind.hasComposition:
        _change('begin', _start, _end, 'u', isComposing: true);
      case 8 when _kind.hasDictation && _known.length > 2:
        final start = _random.nextInt(_known.length - 1);
        final end = start + 1 + _random.nextInt(_known.length - start);
        // Letters that are nowhere else
        final code = 0x4e00 + _changeCount * 2;
        _change('dictate', start, end, String.fromCharCodes([code, code + 1]));
      case 9 || 10:
        _click();
      case 11 when _kind.hasProgram:
        _changeByProgram();
    }
  }

  /// A letter for Telex, which replaces what is typed of the word.
  void _changeWord() {
    var length = 0;
    while (length < _start &&
        _known[_start - length - 1].change != 0 &&
        !' \n'.contains(_known[_start - length - 1].text)) {
      length++;
    }
    if (length == 0) {
      return;
    }
    final start = _start - 1 - _random.nextInt(length);
    final word = _known.sublist(start, _start).text;
    final last = switch (word[word.length - 1]) {
      'e' => 'ê',
      'o' => 'ô',
      'd' => 'đ',
      _ => 'ư',
    };
    final text = '${word.substring(0, word.length - 1)}$last';
    if (operatingSystem == .linux) {
      if (_known.sublist(_start).text == text && start == 0) {
        return; // The engine tells the same for End.
      }
      _change('delete', start, _start, '');
      _change('type', _start, _start, text, isTyping: true);
      _tellCursor();
    } else {
      _change('change', start, _start, text);
    }
  }

  void _click() {
    _countOther();
    final model = _editor.model;
    Position place() {
      final lineNumber = 1 + _random.nextInt(model.lineCount);
      return Position(
        lineNumber,
        1 + _random.nextInt(model.getLineMaxColumn(lineNumber)),
      );
    }

    _editor.selections = [
      for (var i = _random.nextInt(_kind.cursorCount); i >= 0; i--)
        switch (place()) {
          final start when _random.nextInt(4) == 0 => .fromPositions(
            start,
            place(),
          ),
          final start => .fromPositions(start),
        },
    ];
    log.add('click: $_shown');
    _context.update();
  }

  void _changeByProgram() {
    _countOther();
    final model = _editor.model;
    final offset = _random.nextInt(_letters.length + 1);
    final length = _random.nextInt(2);
    model.applyEdits([
      SingleEditOperation.replace(
        Range.fromPositions(
          model.getPositionAt(offset),
          model.getPositionAt(offset + length),
        ),
        length == 0 ? _choose(['-', '\n', '-\n']) : '',
      ),
    ]);
    log.add('program: $_shown');
    _context.update();
  }

  /// Nobody clicks many times before the system hears of the first one.
  void _countOther() {
    if (_otherCount == 2) {
      finish();
    }
    _otherCount++;
  }

  void _settle() {
    final callbacks = _later.toList();
    _later.clear();
    for (final callback in callbacks) {
      callback();
    }
  }

  /// All that is on its way is heard.
  void finish() {
    _otherCount = 0;
    while (_toEditor.isNotEmpty || _toSystem.isNotEmpty || _later.isNotEmpty) {
      while (_toEditor.isNotEmpty) {
        _apply();
      }
      while (_toSystem.isNotEmpty) {
        _hear();
      }
      _settle();
    }
  }

  /// Whatever came late, with the next letter both have the same text. The engine
  /// for Linux can tell two things for one key, and the editor can send a text for
  /// the first one.
  void end() {
    finish();
    if (isComposing) {
      return;
    }
    if (_kind.isLate || operatingSystem == .linux) {
      _change('last', _start, _end, 'x', isTyping: true);
      finish();
    }
    final (startLineNumber, endLineNumber) = _shownLines;
    final model = _editor.model;
    expect(
      _known.text,
      [
        for (var line = startLineNumber; line <= endLineNumber; line++)
          model.getLineContent(line),
      ].join('\n'),
    );
    expect(
      _start,
      model.getOffsetAt(_editor.selection.startPosition) -
          model.getOffsetAt(Position(startLineNumber, 1)),
    );
  }
}

void main() {
  _Kind kind(
    String name, {
    bool isLate = false,
    bool hasDictation = false,
    bool hasProgram = false,
    bool hasComposition = false,
    int cursorCount = 1,
  }) => (
    name: name,
    isLate: isLate,
    hasDictation: hasDictation,
    hasProgram: hasProgram,
    hasComposition: hasComposition,
    cursorCount: cursorCount,
    hasPage: false,
  );

  for (final (system, hasPage) in [
    for (final system in OperatingSystem.values)
      for (final hasPage in [false, true]) (system, hasPage),
  ]) {
    for (final kind in [
      kind('types'),
      kind('types at cursors', cursorCount: 3),
      kind('composes', hasComposition: true),
      kind('composes at cursors', hasComposition: true, cursorCount: 3),
      if (system == .macintosh) ...[
        kind('dictates', hasDictation: true),
        kind('dictates at cursors', hasDictation: true, cursorCount: 3),
      ],
      kind('is late', isLate: true),
      kind('is late at cursors', isLate: true, cursorCount: 3),
      kind('is late with a program', isLate: true, hasProgram: true),
      kind('is late and composes', isLate: true, hasComposition: true),
      kind(
        'is late with all but dictation',
        isLate: true,
        hasProgram: true,
        hasComposition: true,
        cursorCount: 3,
      ),
    ]) {
      test(
        'takes only what ${system.name} names when it ${kind.name}${hasPage ? ', with a page' : ''}',
        () {
          final previous = operatingSystem;
          operatingSystem = system;
          addTearDown(() => operatingSystem = previous);
          for (var seed = 0; seed < _kRuns; seed++) {
            withTestCodeEditor('abc fgh\nijk mnp\nqrs', (editor) {
              final system = _System(editor, math.Random(seed), (
                name: kind.name,
                isLate: kind.isLate,
                hasDictation: kind.hasDictation,
                hasProgram: kind.hasProgram,
                hasComposition: kind.hasComposition,
                cursorCount: kind.cursorCount,
                hasPage: hasPage,
              ))..begin();
              try {
                for (var i = 0; i < 30; i++) {
                  system.step();
                }
                system.end();
              } on TestFailure catch (error) {
                fail('$error\nseed $seed:\n${system.log.join('\n')}');
              }
            });
          }
        },
      );
    }
  }
}
