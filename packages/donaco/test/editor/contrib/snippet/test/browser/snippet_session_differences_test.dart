import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/contrib/snippet/browser/snippet_session.dart';
import 'package:test/test.dart';

import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';

/// Where the session does more than upstream, or something else, see
/// `port/notes/snippet.md`.
void main() {
  late TextModel model;
  late CodeEditor editor;

  void open(
    String text,
    List<Selection> selections, {
    bool isReadOnly = false,
  }) {
    model = createTextModel(text, detectIndentation: false);
    editor = createWholeEditor(
      '',
      model: model,
      options: EditorOptions(readOnly: isReadOnly),
    );
    editor.selections = selections;
  }

  Selection at(int line, int column, [int? end]) =>
      Selection(line, column, line, end ?? column);

  SnippetSession insert(
    String template, [
    SnippetInsertOptions options = const SnippetInsertOptions(),
  ]) {
    final session = SnippetSession(editor, template, options);
    expect(session.insert(), isTrue);
    return session;
  }

  /// How many decorations of a snippet there are.
  int places() => [
    for (final decoration in model.getAllDecorations())
      if (decoration.options.description.startsWith('snippet')) decoration,
  ].length;

  test('many cursors that an undo has put side by side keep their order', () {
    // The places that were empty for a moment are all the same one after the undo, and
    // from 33 on `List.sort` does not leave equal ones as they are.
    const count = 40;
    open('', [at(1, 1)]);
    final session = insert('${r'${1:ab}' * count}\$0');
    editor.viewModel.hasFocus = true; // Without it an undo leaves the cursors.
    editor.cut();
    model.undo();
    session.merge(r'$CURSOR_NUMBER$1;$0');
    final selections = editor.selections;
    expect(selections, hasLength(count));
    expect(selections, [...selections]..sort(Range.compareRangesUsingStarts));
  });

  test('cursors in another order that an undo has put at one place', () {
    open('xy', [at(1, 2, 3), at(1, 1, 2)]);
    final session = insert(r'${1:ab}$0');
    editor.viewModel.hasFocus = true;
    editor.cut();
    model.undo();
    session.merge(r'$CURSOR_NUMBER$1;$0');
    expect(model.getValue(), '2;1;');
    expect(editor.selections, [at(1, 4), at(1, 2)]);
  });

  test('many transforms at one place keep their order', () {
    open('', [at(1, 1)]);
    const count = 40;
    final texts = [for (var i = 0; i < count; i++) '<$i>'];
    insert(
      '\$1${[for (final text in texts) '\${1/(.+)?/\${1:-$text}/}'].join()}\$0',
    ).next();
    expect(model.getValue(), texts.join());
  });

  group('a transform', () {
    test('leaves the lines alone that it does not bring itself', () {
      open('  ', [at(1, 3)]);
      final session = insert('\${1:a\n\tb}\n\${1/x/y/}\$0')..next();
      const text = '  a\n    b\n  a\n    b';
      expect(model.getValue(), text);
      session
        ..previous()
        ..next();
      expect(model.getValue(), text);
    });

    test('keeps the depth of what it brings', () {
      open('  ', [at(1, 3)]);
      insert(
        r'${1:a}${1/(a)/$1${1:+'
        '\n\t'
        r'b}${2:-'
        '\n'
        r'c}/}$0',
      ).next();
      expect(model.getValue(), '  aa\n    b\n  c');
    });

    test('keeps the places inside of it if it changes nothing', () {
      open('', [at(1, 1)]);
      final session = insert(r'${1:a${2:b}} ${1/x/y/}$0');
      expect(editor.selections, [at(1, 1, 3), at(1, 4, 6)]);
      session.next();
      expect(editor.selections, [at(1, 2, 3), at(1, 5, 6)]);
    });

    test('inside of another one, or at the same place', () {
      open('', [at(1, 1)]);
      insert(r'${1:x${1/x/y/}}${1/x/z/}$0').next();
      expect(model.getValue(), isNot(contains('\$')));
      model.setValue('');
      editor.selection = at(1, 1);
      final session = insert(r'${1/a/b/}${1/a/c/}$0');
      editor.type('a');
      session.next();
      expect(model.getValue(), 'b');
      expect(session.isAtLastPlaceholder, isTrue);
    });

    test('is one change for all cursors', () {
      open('\n\n', [at(1, 1), at(2, 1), at(3, 1)]);
      final session = insert(r'${1:a}${1/a/b/}$0');
      var changes = 0;
      addTearDown(editor.onDidChangeContent.listen((_) => changes++).dispose);
      session.next();
      expect(model.getValue(), 'ab\nab\nab');
      expect(changes, 1);
      editor.viewModel.model.undo();
      expect(model.getValue(), '\n\n');
    });

    test('of a place that the user has removed is not made', () {
      open('', [at(1, 1)]);
      final session = insert(r'${1:a ${2:b} ${2/(.*)/x$1/}}$0');
      editor.type('c');
      session.next();
      expect(model.getValue(), 'c');
      expect(session.isAtLastPlaceholder, isTrue);
    });
  });

  group('the line ending of the text', () {
    test('also in a variable, a choice and a transform', () {
      open('a\n', [at(2, 1)]);
      insert(
        '\$CLIPBOARD\${1|b\r\nc,d|}\${CLIPBOARD/(x).*/\$1\r\n/s}\${2:e}\$0',
        const SnippetInsertOptions(clipboardText: 'x\r\ny\rz'),
      ).next();
      expect(model.getValue(), 'a\nx\ny\nzb\ncx\ne');
      expect(editor.selection, at(6, 1, 2));
    });

    test('that has two characters', () {
      open('a\r\n', [at(2, 1)]);
      insert(
        '\${CLIPBOARD/a/b\n/}\n\${1:c}\$0',
        const SnippetInsertOptions(clipboardText: 'a\nd'),
      );
      expect(model.getValue(), 'a\r\nb\r\n\r\nd\r\nc');
      expect(editor.selection, at(5, 1, 2));
    });
  });

  group('several edits', () {
    SnippetSession insertEdits(List<SnippetEdit> edits) {
      final session = SnippetSession.ofEdits(editor, edits);
      expect(session.insert(), isTrue);
      return session;
    }

    test('an earlier one gets its text from a later one', () {
      open('a\nb', [at(1, 1)]);
      insertEdits([
        SnippetEdit(at(1, 2), r'$1'),
        SnippetEdit(at(2, 2), r'${1:$TM_LINE_NUMBER}c${2:d}'),
      ]).next();
      expect(model.getValue(), 'a2\nb2cd');
      expect(editor.selections, [at(2, 4, 5)]);
    });

    test('the lines inside of a placeholder stand as deep as the others', () {
      open('  a', [at(1, 1)]);
      insertEdits([SnippetEdit(at(1, 4), 'b\n\t\${1:c\n\td}\n\$0')]);
      expect(model.getValue(), '  ab\n    c\n    d\n  ');
      model.setValue('  a');
      insertEdits([
        SnippetEdit(at(1, 4), 'b\n\${1:c\nd}\n\$0', keepWhitespace: true),
      ]);
      expect(model.getValue(), '  ab\nc\nd\n');
    });

    test('a transform in them knows how deep its line stands', () {
      open('  a\n    b', [at(1, 1)]);
      insertEdits([
        SnippetEdit(at(2, 6), 'x\${1/c/d\ne/}'),
        SnippetEdit(at(1, 4), r'${1:c}'),
      ]).next();
      expect(model.getValue(), '  ac\n    bxd\n    e');
    });

    test('a place at the end of one is not in the next', () {
      open('ab', [at(1, 1)]);
      insertEdits([
        SnippetEdit(at(1, 1), r'$2c$1'),
        SnippetEdit(at(1, 3), r'$3d'),
      ]);
      expect(model.getValue(), 'cabd');
      expect(editor.selection, at(1, 2));
    });

    test('without a place the cursors are at their ends', () {
      open('a\nb', [at(1, 1)]);
      final session = insertEdits([
        SnippetEdit(at(2, 1), 'c'),
        SnippetEdit(at(1, 1), 'd'),
      ]);
      expect(model.getValue(), 'da\ncb');
      expect(editor.selections, [at(1, 2), at(2, 2)]);
      expect(session.hasPlaceholder, isFalse);
      expect(session.isSelectionWithinPlaceholders, isFalse);
    });

    test('that overlap', () {
      open('abc', [at(1, 1)]);
      expect(
        SnippetSession.ofEdits(editor, [
          SnippetEdit(at(1, 2, 4), 'd'),
          SnippetEdit(at(1, 1, 3), 'e'),
        ]).insert(),
        isFalse,
      );
      expect(model.getValue(), 'abc');
    });

    test('none', () {
      open('a', [at(1, 1)]);
      expect(SnippetSession.ofEdits(editor, const []).insert(), isFalse);
    });
  });

  group('a snippet inside of a placeholder', () {
    test('with more than nine places keeps their order', () {
      open('', [at(1, 1)]);
      final session = insert(r'${1:x}-${2:y}$0')
        ..merge([for (var i = 1; i < 13; i++) '\${$i:$i}'].join(','));
      final order = <String>[];
      while (!session.isAtLastPlaceholder) {
        order.add(model.getValueInRange(editor.selection));
        session.next();
      }
      expect(order, [for (var i = 1; i < 13; i++) '$i', '', 'y']);
    });

    test('that has others inside takes their place', () {
      open('', [at(1, 1)]);
      final session = insert(r'${2:a ${1:b}} ${3:c}$0')..next();
      expect(editor.selection, at(1, 1, 4));
      session.merge(r'${1:d}${2:e}$0');
      expect(model.getValue(), 'de c');
      expect(editor.selection, at(1, 1, 2));
      expect(places(), 5);
      session.next();
      expect(editor.selection, at(1, 2, 3));
      session.next();
      expect(editor.selection, at(1, 3));
      session.next();
      expect(editor.selection, at(1, 4, 5));
    });

    test('at the last place', () {
      open('', [at(1, 1)]);
      final session = insert(r'${1:a} $0')
        ..next()
        ..merge(r'${2:b}${1:c}$0');
      expect(model.getValue(), 'a bc');
      expect(editor.selection, at(1, 4, 5));
      session.next();
      expect(editor.selection, at(1, 3, 4));
      session.next();
      expect(editor.selection, at(1, 5));
      expect(session.isAtLastPlaceholder, isTrue);
      session
        ..previous()
        ..previous()
        ..previous();
      expect(editor.selection, at(1, 1, 2));
    });

    test('is not transformed before the user has typed', () {
      open('', [at(1, 1)]);
      final session = insert(r'${1:a}$0')..merge(r'${1:foo} ${1/foo/bar/}$0');
      expect(model.getValue(), 'foo foo');
      session.next();
      expect(model.getValue(), 'foo bar');
    });

    test('at cursors in another order', () {
      open('\n', [at(1, 1), at(2, 1)]);
      final session = insert(r'(${1:a})$0');
      editor.selections = [at(2, 2, 3), at(1, 2, 3)];
      session.merge(r'${1:$TM_LINE_NUMBER}$0');
      expect(model.getValue(), '(1)\n(2)');
      expect(editor.selections, [at(1, 2, 3), at(2, 2, 3)]);
      session.next();
      expect(editor.selections, [at(1, 3), at(2, 3)]);
      expect(session.isSelectionWithinPlaceholders, isTrue);
    });

    test('a transform in it knows how deep its line stands', () {
      open('', [at(1, 1)]);
      final session = insert('a\n\t\${1:b}\$0')
        ..merge('\${1:c}\${1/c/d\ne/}\$0')
        ..next();
      expect(model.getValue(), 'a\n    cd\n    e');
      expect(session.isAtLastPlaceholder, isFalse);
    });

    test('only a text, and with cursors elsewhere', () {
      open('', [at(1, 1)]);
      insert(r'${1:a} ${2:b}$0').merge('c');
      expect(model.getValue(), 'c b');
      expect(editor.selections, [at(1, 2)]);
      model.setValue('');
      final session = insert(r'${1:a} ${1:a}$0');
      editor.selections = [at(1, 1)];
      session.merge(r'${1:b}$0');
      expect(model.getValue(), 'ba a');
      expect(editor.selections, [at(1, 2)]);
    });
  });

  group('where the cursors are', () {
    test('places that are not at every cursor', () {
      // The first one has a word, so that the place in the variable is gone there.
      open('a\n', [at(1, 1), at(2, 1)]);
      final session = insert(r'${TM_CURRENT_WORD:${1:x}}$0');
      expect(model.getValue(), 'aa\nx');
      expect(editor.selections, [at(1, 2), at(2, 1, 2)]);
      expect(session.isSelectionWithinPlaceholders, isFalse);
    });

    test('no place at the one and some at the other', () {
      open('a\n', [at(1, 1), at(2, 1)]);
      final session = insert(r'${TM_CURRENT_WORD:${0:x}y}z');
      expect(model.getValue(), 'aza\nxyz');
      expect(editor.selections, [at(1, 3), at(2, 1, 2)]);
      expect(session.hasPlaceholder, isFalse);
      model.setValue('\na');
      editor.selections = [at(1, 1), at(2, 1)];
      final other = insert(r'${TM_CURRENT_WORD:${0:x}y}z');
      expect(editor.selections, [at(1, 1, 2), at(2, 3)]);
      expect(other.isSelectionWithinPlaceholders, isFalse);
    });

    test('in another place than the active one', () {
      open('', [at(1, 1)]);
      final session = insert(r'${1:a} ${2:b} ${2:b} ${3:c}$0');
      bool isWithin(List<Selection> selections) {
        editor.selections = selections;
        return session.isSelectionWithinPlaceholders;
      }

      expect(isWithin([at(1, 1, 2)]), isTrue);
      expect(isWithin([at(1, 5), at(1, 3, 4)]), isTrue);
      expect(isWithin([at(1, 5), at(1, 1)]), isFalse);
      expect(isWithin([at(1, 3)]), isFalse);
      expect(isWithin([at(1, 7)]), isTrue);
      expect(isWithin([at(1, 7), at(1, 8)]), isFalse);
      expect(isWithin([at(1, 6, 8)]), isFalse);
      expect(session.enclosingRange, const Range(1, 1, 1, 8));
    });
  });

  test('cursors so close that one takes what is at the other', () {
    open('abababx', [at(1, 3), at(1, 1), at(1, 4)]);
    insert('-', const SnippetInsertOptions(overwriteAfter: 2));
    expect(model.getValue(), '---abx');
    open('abab', [at(1, 3), at(1, 5)]);
    insert(r'$1-', const SnippetInsertOptions(overwriteBefore: 2));
    expect(model.getValue(), '--');
  });

  test('a template that names a large selection very often', () {
    final text = 'x' * 100000;
    open(text, [at(1, 1, text.length + 1)]);
    insert(r'$SELECTION' * 10000);
    expect(model.getValueLength(), lessThan(1 << 25));
  });

  test('it can be over at any time', () {
    open('', [at(1, 1)], isReadOnly: true);
    final session = SnippetSession(editor, r'${1:a}${1/a/b/}$0');
    expect(session.insert(), isFalse);
    expect(session.hasPlaceholder, isFalse);
    expect(session.isAtFirstPlaceholder, isTrue);
    expect(session.isAtLastPlaceholder, isTrue);
    expect(session.hasChoice, isFalse);
    expect(session.activeChoice, isNull);
    expect(session.enclosingRange, isNull);
    editor.updateOptions(EditorOptions(readOnly: false));
    expect(session.insert(), isTrue);

    // Who hears of the transform shows another text.
    final other = createTextModel('other');
    addTearDown(other.dispose);
    final listener = editor.onDidChangeContent.listen(
      (_) => editor.setText(other),
    );
    session.next();
    listener.dispose();
    expect(editor.text, other);
    expect(editor.selections, [at(1, 1)]);
    session
      ..next()
      ..previous()
      ..merge(r'$1')
      ..dispose();
    expect(session.isSelectionWithinPlaceholders, isFalse);
    expect(other.getValue(), 'other');
    expect(places(), 0);

    final last = insert(r'${1|a,b|}$0');
    expect(last.activeChoice?.choice.options, ['a', 'b']);
    expect(last.activeChoice?.range, const Range(1, 1, 1, 2));
    last
      ..dispose()
      ..next();
    expect(last.activeChoice, isNull);
    expect(editor.selections, [at(1, 1, 2)]);
  });

  test('what a place is told from its name', () {
    open('', [at(1, 1)]);
    insert(r'${1:a}${2:b}$0');
    expect(
      [
        for (final decoration in model.getAllDecorations())
          if (decoration.options.description.startsWith('snippet'))
            (decoration.options.className, decoration.options.stickiness),
      ],
      [
        (
          'snippet-placeholder',
          TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges,
        ),
        (
          'snippet-placeholder',
          TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
        ),
        (
          'finish-snippet-placeholder',
          TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
        ),
      ],
    );
  });

  test('a choice is known although something follows it', () {
    open('', [at(1, 1)]);
    expect(insert(r'${1|a,b|} c').hasChoice, isTrue);
  });

  test('only text, or more', () {
    bool isTrivial(String template) =>
        OneSnippet(SnippetParser().parse(template), const []).isTrivialSnippet;
    expect(
      [
        for (final it in ['a', r'a$0', r'$0a', r'a$1', r'$1$0']) isTrivial(it),
      ],
      [true, true, false, false, false],
    );
  });

  test('a session that has ended does nothing', () {
    open('', [at(1, 1)]);
    final session = insert(r'${1:a}${2:b}$0')..dispose();
    session
      ..next()
      ..merge('x')
      ..dispose();
    expect(model.getValue(), 'ab');
    expect(editor.selection, const Selection(1, 1, 1, 2));
  });

  test('a session does nothing in another text', () {
    open('', [at(1, 1)]);
    final session = insert(r'${1:a}${2:b}$0');
    final other = createTextModel('other');
    editor.setText(other);
    session
      ..next()
      ..merge('x')
      ..dispose();
    expect(other.getValue(), 'other');
    editor.setText(model);
    other.dispose();
  });

  test('somebody else has removed a place', () {
    open('', [at(1, 1)]);
    final session = insert(r'${1:a}${2:b}${3:c}$0');
    void remove(Range range) => model.deltaDecorations([
      for (final decoration in model.getAllDecorations())
        if (decoration.range == range) decoration.id,
    ], const []);
    remove(const Range(1, 2, 1, 3));
    session.next();
    expect(editor.selection, const Selection(1, 3, 1, 4));
    expect(session.isSelectionWithinPlaceholders, isTrue);
    remove(const Range(1, 3, 1, 4));
    expect(session.isSelectionWithinPlaceholders, isFalse);
  });

  test('more than 1000 cursors', () {
    // The text makes one edit of so many, unless somebody follows each of them.
    open(List.filled(1001, '').join('\n'), [
      for (var line = 1; line <= 1001; line++) at(line, 1),
    ]);
    insert(r'a${1:b}$0');
    expect(editor.selections, [
      for (var line = 1; line <= 1001; line++) Selection(line, 2, line, 3),
    ]);
  });

  test('shows where the first place is, if it could be inserted', () {
    open('', [at(1, 1)]);
    final revealed = RevealedRanges(editor);
    insert(r'a${1:b}$0');
    expect(revealed.ranges.single.$1, const Range(1, 2, 1, 3));
    editor.updateOptions(EditorOptions(readOnly: true));
    revealed.ranges.clear();
    expect(SnippetSession(editor, r'c${1:d}$0').insert(), isFalse);
    expect(revealed.ranges, isEmpty);
  });

  test('of two transforms that begin at one place the outer one counts', () {
    open('', [at(1, 1)]);
    final session = insert(r'${1:${1/x/Y/}x} ${1/x/z/}$0');
    expect(model.getValue(), 'xxx xx');
    session.next();
    expect(model.getValue(), endsWith(' zx'));
  });

  test('two places that meet in the middle of a character', () {
    open('😀', const [Selection(1, 1, 1, 3)]);
    final session = insert(r'${1/.+/x/}${1/.+/y/}${1:a}$0');
    expect(model.getValue(), 'aaa');
    model.undo();
    session.next();
    expect(model.getValue(), 'x');
  });
}
