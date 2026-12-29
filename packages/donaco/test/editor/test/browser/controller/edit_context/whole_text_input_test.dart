import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/strings.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/edit_context.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/whole_text_input.dart';
import 'package:donaco/src/editor/browser/view/view_controller.dart';
import 'package:donaco/src/editor/common/cursor/cursor_type_edit_operations.dart'
    show ReplacedText;
import 'package:test/test.dart';

import '../../test_code_editor.dart';

/// Reads a text in which `|` is the cursor, or the begin and the end of a selection.
TextInputState _read(String marked) {
  final [before, ...middle, after] = marked.split('|');
  final selected = middle.join();
  return (
    text: '$before$selected$after',
    selectionStart: before.length,
    selectionEnd: before.length + selected.length,
  );
}

class _Delegate(final TestCodeEditor _editor) implements ICommandDelegate {
  static const _source = 'keyboard';

  @override
  void type(String text) => _editor.viewModel.type(text, _source);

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
    source: _source,
  );

  @override
  void startComposition() => _editor.viewModel.startComposition();

  @override
  void endComposition() => _editor.viewModel.endComposition(_source);

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// [offset], or the one before it if that is within a character of two halves.
int _between(String text, int offset) =>
    offset < text.length && isLowSurrogate(text.codeUnitAt(offset))
    ? offset - 1
    : offset;

/// The browsers whose events differ at the end of a composition. Safari takes the
/// text out and puts another one in without saying that it is composed, and Firefox
/// changes the text only when the composition is over.
enum _Browser { chrome, safari, firefox }

/// The text field of a browser, with an editor that has the same text. It says only
/// what its text is, and what is composed.
class _Field(
  final TestCodeEditor _editor, {

  /// Without a page it has the lines of the selection, as without a screen reader.
  bool hasPage = true,
}) {
  final _input = WholeTextInput();
  late final EditContext _context;
  final List<void Function()> _later = [];

  late TextInputState state;

  /// The whole text as it has to be, and where [state] begins in it.
  late String text = _editor.value;
  int _start = 0;

  OffsetRange? composing;
  int stopCount = 0;

  this {
    _context = EditContext(
      _editor.viewModel,
      _Delegate(_editor),
      send: (state) {
        this.state = state;
        composing = null;
        _findStart();
        _input.replace(state);
      },
      stopInputMethod: () {
        stopCount++;
        composing = null;
        _context.update();
      },
      runLater: _later.add,
      linesPerPage: () => hasPage ? 500 : null,
      isInBrowser: true,
    )..update();
  }

  void _findStart() => _start =
      _editor.model.getOffsetAt(_editor.selection.startPosition) -
      state.selectionStart;

  /// The editor has done something of its own.
  void update() {
    text = _editor.value;
    _context.update();
    // A line can have gone up or down without another text.
    _findStart();
  }

  /// The browser moves the cursor itself.
  void move(int cursor) {
    state = (text: state.text, selectionStart: cursor, selectionEnd: cursor);
    _context.apply(_input.changeTo(state));
  }

  void _change(int start, int end, String text, int cursor, [int? cursorEnd]) {
    _input.startInput();
    this.text = this.text.replaceRange(_start + start, _start + end, text);
    state = (
      text: state.text.replaceRange(start, end, text),
      selectionStart: start + cursor,
      selectionEnd: start + (cursorEnd ?? cursor),
    );
    _context.apply(_input.changeTo(state));
  }

  void replace(int start, int end, String text) =>
      _change(start, end, text, text.length);

  void type(String text) =>
      _change(state.selectionStart, state.selectionEnd, text, text.length);

  void delete({required bool isForward}) {
    final (:text, :selectionStart, :selectionEnd) = state;
    if (selectionStart == selectionEnd) {
      isForward && selectionEnd < text.length
          ? _change(
              selectionEnd,
              getCharContainingOffset(text, selectionEnd).endOffset,
              '',
              0,
            )
          : _change(
              _between(text, math.max(selectionStart - 1, 0)),
              selectionStart,
              '',
              0,
            );
    } else {
      _change(selectionStart, selectionEnd, '', 0);
    }
  }

  void compose(String text, int cursor, [int? cursorEnd]) {
    final OffsetRange(:start, :endExclusive) =
        composing ?? OffsetRange(state.selectionStart, state.selectionEnd);
    composing = .ofStartAndLength(start, text.length);
    _input.compose(text);
    _change(start, endExclusive, text, cursor, cursorEnd);
  }

  /// Composes what stands before the cursor.
  void composeAgain(String text) {
    final end = state.selectionEnd;
    composing = OffsetRange(end - text.length, end);
    _input
      ..compose(text)
      ..startInput();
    _context.apply(_input.changeTo(state));
  }

  /// Commits as [browser] tells that.
  void commit(String text, [_Browser browser = .chrome]) {
    void end() {
      composing = null;
      if (_input.endComposition() case final change?) {
        _context.apply(change);
      }
    }

    final OffsetRange(:start, :endExclusive) = composing!;
    switch (browser) {
      case .chrome:
        compose(text, text.length);
        end();
      case .safari:
        _change(start, endExclusive, '', 0);
        _change(start, start, text, text.length);
        end();
      case .firefox:
        _input.compose(text);
        end();
        _change(start, endExclusive, text, text.length);
    }
    for (final callback in [..._later]) {
      callback();
    }
    _later.clear();
  }
}

void main() {
  /// What is named when the text before has become the one after.
  TextInputChange find(String before, String after) =>
      (WholeTextInput()..replace(_read(before))).changeTo(_read(after));

  group('names', () {
    for (final (name, before, after, start, end, text)
        in <(String, String, String, int, int, String)>[
          ('a letter', 'on|e', 'onx|e', 2, 2, 'x'),
          ('several letters', '|one', 'abc|one', 0, 0, 'abc'),
          ('a letter before the same one', '|aab', 'a|aab', 0, 0, 'a'),
          ('a letter between the same ones', 'a|ab', 'aa|ab', 1, 1, 'a'),
          ('a letter behind the same ones', 'aa|b', 'aaa|b', 2, 2, 'a'),
          ('a text that is there twice', 'ab|ab', 'abab|ab', 2, 2, 'ab'),
          ('a line break', 'one\n|\n', 'one\n\n|\n', 4, 4, '\n'),
          ('a deletion before the cursor', 'aa|ab', 'a|ab', 1, 2, ''),
          ('a deletion behind the cursor', 'a|aab', 'a|ab', 1, 2, ''),
          ('a word before the cursor', 'x viet| y', 'x việt| y', 4, 5, 'ệ'),
          ('a longer word', 'x o| y', 'x own| y', 3, 3, 'wn'),
          ('a letter over a selection', 'a|bc|d', 'ax|d', 1, 3, 'x'),
          ('the begin of a selection', 'a|bc|d', 'ab|d', 1, 3, 'b'),
          ('the end of a selection', 'a|bc|d', 'ac|d', 1, 3, 'c'),
          ('a selection among the same letters', 'a|aa|a', 'aa|a', 1, 3, 'a'),
          ('a selection that is deleted', 'a|bc|d', 'a|d', 1, 3, ''),
          ('a change before the cursor', 'one two|', 'six two|', 0, 3, 'six'),
          ('a change behind the cursor', '|one two', '|one six', 4, 7, 'six'),
          ('a change in another line', 'aa\nb|', 'aaa\nb|', 2, 2, 'a'),
          ('all of the text', 'one|', 'two|', 0, 3, 'two'),
          ('a move of the cursor', 'o|ne', 'on|e', 0, 0, ''),
          ('what a selection has again', 'a|b|c', 'ab|c', 0, 0, ''),
          ('a whole character with its first half', '😀|', '😁|', 0, 2, '😁'),
          // The second halves of both are the same.
          ('a whole character with its second half', '😀|', '🈀|', 0, 2, '🈀'),
          ('a character beside its like', '😀|😁', '😀😁|😁', 2, 2, '😁'),
        ]) {
      test(name, () {
        final change = find(before, after);
        final (text: newText, :selectionStart, :selectionEnd) = _read(after);
        expect(change.oldText, _read(before).text);
        expect((change.start, change.end, change.text), (start, end, text));
        expect(change.newText, newText);
        expect(change.selectionStart, selectionStart);
        expect(change.selectionEnd, selectionEnd);
        expect(change.composing, isNull);
      });
    }
  });

  test('names a selected text that is typed again, but no move', () {
    final input = WholeTextInput()..replace(_read('a|b|b'));
    expect(input.changeTo(_read('ab|b')).isMove, isTrue);
    input
      ..replace(_read('a|b|b'))
      ..startInput();
    final change = input.changeTo(_read('ab|b'));
    expect((change.start, change.end, change.text), (1, 2, 'b'));
    // It counts for one change, and not for a text of the editor.
    expect(input.changeTo(_read('a|b|b')).isMove, isTrue);
    expect(input.changeTo(_read('ab|b')).isMove, isTrue);
    input.replace(_read('a|b|b'));
    expect(input.changeTo(_read('ab|b')).isMove, isTrue);
    input
      ..startInput()
      ..replace(_read('a|b|b'));
    expect(input.changeTo(_read('ab|b')).isMove, isTrue);
  });

  group('composition', () {
    /// What is named when [composed] is composed and the text is [after] then.
    void expectNamed(
      WholeTextInput input,
      String composed,
      String after, {
      required (int, int, String) named,
      required OffsetRange composing,
    }) {
      input.compose(composed);
      final change = input.changeTo(_read(after));
      expect((change.start, change.end, change.text), named);
      expect(change.newText, _read(after).text);
      expect(change.composing, composing);
    }

    test('names all that is composed each time, and its end', () {
      final input = WholeTextInput()..replace(_read('nn|n'));
      final expected = [
        ('n', 'nnn|n', (2, 2, 'n'), OffsetRange(2, 3)),
        ('nn', 'nnnn|n', (2, 3, 'nn'), OffsetRange(2, 4)),
        ('你', 'nn你|n', (2, 4, '你'), OffsetRange(2, 3)),
      ];
      for (final (composed, after, named, composing) in expected) {
        expectNamed(input, composed, after, named: named, composing: composing);
      }
      final end = input.endComposition()!;
      expect(end.isMove, isTrue);
      expect((end.oldText, end.composing), ('nn你n', null));
      expect((end.selectionStart, end.selectionEnd), (3, 3));
      expect(input.endComposition(), isNull);
      expect(input.changeTo(_read('nn你n|n')).composing, isNull);
    });

    test('takes the place of a selection', () {
      expectNamed(
        WholeTextInput()..replace(_read('a|nn|b')),
        'n',
        'an|b',
        named: (1, 3, 'n'),
        composing: OffsetRange(1, 2),
      );
    });

    test('has its cursor and what is chosen anywhere', () {
      final input = WholeTextInput()..replace(_read('a|b'));
      final expected = [
        ('xyz', 'a|xyzb', (1, 1, 'xyz')),
        ('xyz', 'axy|zb', (0, 0, '')),
        ('xuz', 'ax|u|zb', (1, 4, 'xuz')),
      ];
      for (final (composed, after, named) in expected) {
        expectNamed(
          input,
          composed,
          after,
          named: named,
          composing: OffsetRange(1, 4),
        );
      }
    });

    test('can be empty', () {
      final input = WholeTextInput()..replace(_read('a|b'));
      expectNamed(
        input,
        'x',
        'ax|b',
        named: (1, 1, 'x'),
        composing: OffsetRange(1, 2),
      );
      expectNamed(
        input,
        '',
        'a|b',
        named: (1, 2, ''),
        composing: OffsetRange(1, 1),
      );
      expect(input.endComposition()?.composing, isNull);
    });

    test('begins with a text that is there', () {
      expectNamed(
        WholeTextInput()..replace(_read('cafe| x')),
        'é',
        'café| x',
        named: (3, 4, 'é'),
        composing: OffsetRange(3, 4),
      );
      expectNamed(
        WholeTextInput()..replace(_read('x viet| y')),
        'việt',
        'x việt| y',
        named: (2, 6, 'việt'),
        composing: OffsetRange(2, 6),
      );
      expectNamed(
        WholeTextInput()..replace(_read('cafe|')),
        'café',
        'café|',
        named: (0, 4, 'café'),
        composing: OffsetRange(0, 4),
      );
      // And not with the one in front.
      expectNamed(
        WholeTextInput()..replace(_read('é e|')),
        'é',
        'é é|',
        named: (2, 3, 'é'),
        composing: OffsetRange(2, 3),
      );
    });

    test('takes up the same word again where the cursor is', () {
      // Chrome names it, and then tells the text that is the same.
      expectNamed(
        WholeTextInput()..replace(_read('viet\nviet|')),
        'viet',
        'viet\nviet|',
        named: (0, 0, ''),
        composing: OffsetRange(5, 9),
      );
      expectNamed(
        WholeTextInput()..replace(_read('viet vi|et viet')),
        'viet',
        'viet vi|et viet',
        named: (0, 0, ''),
        composing: OffsetRange(5, 9),
      );
      withTestCodeEditor('viet\nviet', (editor) {
        editor.position = const Position(2, 5);
        final field = _Field(editor)..type('x');
        editor.model.undo();
        field
          ..update()
          ..composeAgain('viet');
        expect(field.stopCount, 0);
        // Nothing is typed yet.
        expect(editor.model.canUndo, isFalse);
        expect(editor.model.canRedo, isTrue);
        field
          ..compose('việt', 4)
          ..commit('việt')
          ..type('a');
        expect(editor.value, 'viet\nviệta');
      });
    });

    test('keeps its place without being named again', () {
      final input = WholeTextInput()..replace(_read('ni|\n'));
      expectNamed(
        input,
        'ni',
        'nini|\n',
        named: (2, 2, 'ni'),
        composing: OffsetRange(2, 4),
      );
      // The same text again changes nothing, so that no change is told.
      input.compose('ni');
      final deletion = input.changeTo(_read('ni|\n'));
      expect((deletion.start, deletion.end, deletion.text), (2, 4, ''));
      expect(deletion.composing, OffsetRange(2, 2));
      final insertion = input.changeTo(_read('ni你好|\n'));
      expect((insertion.start, insertion.end, insertion.text), (2, 2, '你好'));
      expect(insertion.composing, OffsetRange(2, 4));
      // Another text elsewhere is none of it.
      final other = input.changeTo(_read('xni你好|\n'));
      expect((other.start, other.end, other.text), (0, 0, 'x'));
      expect(other.composing, isNull);
      expect(input.endComposition(), isNull);
    });

    test('begins in an empty field', () {
      expectNamed(
        WholeTextInput(),
        'x',
        'x|',
        named: (0, 0, 'x'),
        composing: OffsetRange(0, 1),
      );
    });

    test('is not guessed where the text is another one', () {
      final input = WholeTextInput()
        ..replace(_read('a|b'))
        ..compose('xyz');
      final change = input.changeTo(_read('ax|b'));
      expect((change.start, change.end, change.text), (1, 1, 'x'));
      expect(change.composing, isNull);
      expect(input.endComposition(), isNull);
    });

    test('is over with a text of the editor', () {
      final input = WholeTextInput()
        ..replace(_read('|'))
        ..compose('x')
        ..changeTo(_read('x|'))
        ..replace(_read('one|'));
      expect(input.endComposition(), isNull);
      expect(input.changeTo(_read('onex|')).composing, isNull);
    });
  });

  test('a part that is chosen on a Mac is not all of it in a browser', () {
    final previous = operatingSystem;
    operatingSystem = .macintosh;
    addTearDown(() => operatingSystem = previous);
    withTestCodeEditor('one\ntwo', (editor) {
      editor.selection = const Selection(1, 4, 1, 4);
      final field = _Field(editor)
        ..compose('abc', 0, 1)
        ..compose('Xbc', 1, 2)
        ..compose('XYc', 2, 3)
        ..compose('XYZ', 2, 3);
      expect(editor.value, 'oneXYZ\ntwo');
      field
        ..commit('XYZ')
        ..type('a');
      expect(editor.value, 'oneXYZa\ntwo');
    });
  });

  for (final hasPage in [true, false]) {
    final piece = hasPage ? 'a page' : 'a line';

    test('a move over what is selected types nothing, with $piece', () {
      withTestCodeEditor('one\ntwo', (editor) {
        editor.selections = const [
          Selection(1, 1, 1, 4),
          Selection(2, 1, 2, 4),
        ];
        _Field(editor, hasPage: hasPage).move(3);
        expect(editor.value, 'one\ntwo');
        // The same letters typed again reach the other cursor.
        editor.selections = const [
          Selection(1, 1, 1, 4),
          Selection(2, 1, 2, 4),
        ];
        _Field(editor, hasPage: hasPage).type('one');
        expect(editor.value, 'one\none');
      });
    });

    test('a change where the cursor was is not late, with $piece', () {
      withTestCodeEditor('one\ntwo', (editor) {
        editor.position = const Position(1, 4);
        final field = _Field(editor, hasPage: hasPage);
        editor.position = const Position(1, 3);
        field
          ..update()
          ..replace(2, 3, 'xy');
        expect(editor.value, 'onxy\ntwo');
        // A late change would leave it where it was.
        expect(editor.position, const Position(1, 5));
      });
    });

    for (final browser in _Browser.values) {
      test('each cursor gets the same in ${browser.name}, with $piece', () {
        for (var seed = 0; seed < 300; seed++) {
          _typeAtSeveralCursors(seed, browser, hasPage: hasPage);
        }
      });
    }

    for (final system in OperatingSystem.values) {
      test('the editor has the text on ${system.name}, with $piece', () {
        final previous = operatingSystem;
        operatingSystem = system;
        addTearDown(() => operatingSystem = previous);
        for (var seed = 0; seed < 300; seed++) {
          _typeAtRandom(seed, hasPage: hasPage);
        }
      });
    }
  }
}

/// Types, composes, deletes and moves in a field, and changes the text and the
/// cursor in the editor. Both have to have the same after each step.
void _typeAtRandom(int seed, {required bool hasPage}) {
  final random = math.Random(seed);
  // Few letters, so that many equal ones are beside each other.
  String text(int least, int most) => [
    for (var i = least + random.nextInt(most - least + 1); i > 0; i--)
      const ['a', 'a', 'b', '\n', '😀', '😁'][random.nextInt(6)],
  ].join();
  // A composed text stays in its line.
  String line(int least) => text(least, 3).replaceAll('\n', 'b');

  int placeIn(String text) => _between(text, random.nextInt(text.length + 1));

  withTestCodeEditor(text(0, 8), (editor) {
    final field = _Field(editor, hasPage: hasPage);
    final log = <String>[];
    for (var step = 0; step < 12; step++) {
      final before = field.state;
      final (:selectionStart, :selectionEnd, text: _) = before;
      final isComposing = field.composing != null;
      switch (random.nextInt(isComposing ? 3 : 7)) {
        case 0 || 1 when isComposing || random.nextBool():
          final composed = line(isComposing ? 0 : 1);
          final cursor = placeIn(composed);
          log.add('composes "$composed" at $cursor');
          field.compose(composed, cursor);
        case 2 when isComposing:
          final composed = line(0);
          log.add('commits "$composed"');
          field.commit(composed, _Browser.values[seed % 3]);
        case 0 || 1 || 2:
          final typed = text(1, 2);
          log.add('types "$typed"');
          field.type(typed);
        case 3 when selectionStart == selectionEnd:
          log.add('deletes');
          field.delete(isForward: random.nextBool());
        case 4:
          final typed = text(1, 2);
          log.add('a program adds "$typed"');
          editor.model.applyEdits([
            SingleEditOperation.insert(
              editor.model.getPositionAt(placeIn(editor.value)),
              typed,
            ),
          ]);
          field.update();
        default:
          final anchor = placeIn(editor.value);
          final cursor = placeIn(editor.value);
          log.add('selects $anchor-$cursor');
          editor.selection = Selection.fromPositions(
            editor.model.getPositionAt(anchor),
            editor.model.getPositionAt(cursor),
          );
          field.update();
      }
      final reason = 'seed $seed: $before ${log.join(', ')}';
      final TextInputState state = field.state;
      expect(editor.value, field.text, reason: reason);
      expect(field.stopCount, 0, reason: reason);
      if (field.composing == null) {
        final Selection(:startLineNumber, :endLineNumber) = editor.selection;
        final Selection(:startPosition, :endPosition) = editor.selection;
        // Where the field begins in the text.
        final start = hasPage
            ? 0
            : editor.model.getOffsetAt(Position(startLineNumber, 1));
        final end = hasPage
            ? editor.value.length
            : editor.model.getOffsetAt(
                Position(
                  endLineNumber,
                  editor.model.getLineMaxColumn(endLineNumber),
                ),
              );
        expect(state.text, editor.value.substring(start, end), reason: reason);
        expect(
          editor.model.getOffsetAt(startPosition),
          start + state.selectionStart,
          reason: reason,
        );
        expect(
          editor.model.getOffsetAt(endPosition),
          start + state.selectionEnd,
          reason: reason,
        );
      }
    }
  });
}

/// Types, composes and commits at the same place of several equal lines, with a
/// selection in each or without one. The lines have to be equal after each step.
void _typeAtSeveralCursors(
  int seed,
  _Browser browser, {
  required bool hasPage,
}) {
  final random = math.Random(seed);
  String text(int least, int most) => [
    for (var i = least + random.nextInt(most - least + 1); i > 0; i--)
      const ['a', 'a', 'b', '😀', '😁'][random.nextInt(5)],
  ].join();

  final count = 2 + random.nextInt(2);
  var line = text(0, 6);
  String all() => List.filled(count, line).join('\n');

  withTestCodeEditor(all(), (editor) {
    final field = _Field(editor, hasPage: hasPage);
    final log = <String>[];
    // What the next text takes the place of.
    var (start, end) = (0, 0);

    void select(int anchor, int cursor) {
      (start, end) = (math.min(anchor, cursor), math.max(anchor, cursor));
      editor.selections = [
        for (var i = 1; i <= count; i++)
          Selection(i, anchor + 1, i, cursor + 1),
      ];
      field.update();
    }

    select(0, 0);
    for (var step = 0; step < 12; step++) {
      final before = '$line $start-$end';
      final isComposing = field.composing != null;
      final typed = text(isComposing ? 0 : 1, 3);
      switch (random.nextInt(isComposing ? 3 : 5)) {
        case 0 || 1 when isComposing || random.nextBool():
          log.add('composes "$typed" in $before');
          field.compose(typed, typed.length);
          line = line.replaceRange(start, end, typed);
          end = start + typed.length;
        case 2 when isComposing:
          log.add('commits "$typed" in $before');
          field.commit(typed, browser);
          line = line.replaceRange(start, end, typed);
          start = end = start + typed.length;
        case 0 || 1 || 2:
          log.add('types "$typed" in $before');
          field.type(typed);
          line = line.replaceRange(start, end, typed);
          start = end = start + typed.length;
        default:
          final anchor = _between(line, random.nextInt(line.length + 1));
          final cursor = _between(line, random.nextInt(line.length + 1));
          log.add('selects $anchor-$cursor');
          select(anchor, cursor);
      }
      final reason = 'seed $seed: ${log.join(', ')}';
      expect(editor.value, all(), reason: reason);
      expect(editor.selections, hasLength(count), reason: reason);
      expect(field.stopCount, 0, reason: reason);
    }
  });
}
