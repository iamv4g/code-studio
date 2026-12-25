import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';

import 'editor.dart';
import 'measure.dart';

/// The same work as in `user_actions.ts`: what a user does, from the key to all
/// that a view reads afterwards, with tokens, brackets and guides. The painting
/// is not part of it.
void main() {
  final tokenizer = Tokenizer();
  tokenizationRegistry.register('code', tokenizer);
  const english = 'Adds the values up for the line';
  _measure('100 lines', _code(100, english), tokenizer);
  _measure('100000 lines', _code(100000, english), tokenizer);
  _measure(
    '100000 lines with Vietnamese',
    _code(100000, 'Tính tổng các giá trị ở dòng'),
    tokenizer,
  );
  _measure(
    'a line of 100000 characters',
    ('function f(a,b){if(a[0]>1){return compute(12,"text")}}' * 2000).substring(
      0,
      100000,
    ),
    tokenizer,
  );
}

/// Ten lines with two functions of brackets inside each other.
List<String> _block(int i, String comment) => [
  '/** $comment $i. */',
  'function f$i(a, b) {',
  '    if (a[0] > $i) {',
  '        const value$i = compute(${i * 7919 % 10007}, "text");',
  '        call({ x: [1, value$i], y: b }, 3); // $comment',
  '',
  '        return value$i * 2;',
  '    }',
  '    return b(a);',
  '}',
];

String _code(int lines, String comment) =>
    [for (var i = 0; i < lines; i += 10) ..._block(i, comment)].join('\n');

void _measure(String name, String text, Tokenizer tokenizer) {
  if (!isWanted(name)) return;
  final isOneLine = !text.contains('\n');
  final chunks = [
    for (var i = 0; i < text.length; i += 65536)
      text.substring(i, math.min(i + 65536, text.length)),
  ];
  TextModel open() {
    final builder = PieceTreeTextBufferBuilder();
    chunks.forEach(builder.acceptChunk);
    return createCodeModel(builder.finish());
  }

  measure('$name: open and show the start', 1, (_) {
    final model = open();
    keep(readView(model, const Position(1, 1), all: true));
    model.dispose();
  });

  var model = open();
  final lines = model.lineCount;
  int tokenize() {
    model.tokenization
      ..resetTokenization()
      ..forceTokenization(lines);
    tokenizer.store.backgroundTokenizationFinished();
    return readView(model, const Position(1, 1), all: true);
  }

  measure('$name: get all tokens and the brackets', 1, (_) {
    keep(tokenize());
  });
  check('$name: start', tokenize());

  // The end of the line with `compute`, or the place behind one in the middle.
  final line = isOneLine ? 1 : lines ~/ 20 * 10 + 4;
  final start = Position(
    line,
    isOneLine
        ? text.indexOf('compute(', 50000) + 9
        : model.getLineMaxColumn(line),
  );
  final atStart = Selection.fromPositions(start);
  var editor = Editor(model);

  /// Upstream needs more for each edit the more was typed before, so that what
  /// edits starts with a new model.
  void renew() {
    editor.cursors.dispose();
    model.dispose();
    model = open();
    keep(tokenize());
    editor = Editor(model)..select(atStart);
  }

  void undoAll() {
    while (model.canUndo) {
      model.undo();
    }
    keep(editor.show());
  }

  /// Runs [keys] keys from the start and takes all back, in a new model after
  /// [prepare].
  void row(
    String label,
    int keys,
    void Function() run, {
    Selection? selection,
    void Function()? prepare,
  }) {
    renew();
    prepare?.call();
    measure('$name: $label', keys, (_) {
      editor.select(selection ?? atStart);
      run();
      undoAll();
    });
  }

  void type(List<String> keys) {
    for (final key in keys) {
      editor.type(key);
      keep(editor.show());
    }
  }

  final letters = 'abcdefghijklmnopqrst'
      .substring(0, isOneLine ? 4 : 20)
      .split('');
  void deleteLeft() {
    editor.deleteLeft();
    keep(editor.show());
  }

  row('type a letter', letters.length, () => type(letters));
  row('type a pair', 2, () => type(const ['(', ')']));
  row('Enter and a letter', 4, () => type(const ['\n', 'a', '\n', 'a']));
  row('delete a character', letters.length, () {
    for (final _ in letters) {
      deleteLeft();
    }
  });

  renew();
  type('one two(3)\nfour five\n{six'.split(''));
  check('$name: typed', editor.show());
  var steps = 0;
  for (; model.canUndo; steps++) {
    model.undo();
  }
  check('$name: steps', steps);
  measure('$name: undo and redo a step', 2 * steps, (_) {
    while (model.canRedo) {
      model.redo();
      keep(editor.show());
    }
    while (model.canUndo) {
      model.undo();
      keep(editor.show());
    }
  });

  if (!isOneLine) {
    for (final count in [100, if (lines > 1000) 10000]) {
      final copy = '${_code(count, 'Adds the values up for the line')}\n';
      row('paste $count lines and undo', 1, () {
        editor.paste(copy);
        keep(editor.show());
      });
    }
    row(
      'delete 50 lines and undo',
      1,
      deleteLeft,
      selection: Selection(line - 25, 1, line + 25, 1),
    );
    measure('$name: show another page', 1, (i) {
      keep(readView(model, Position(i * 7919 % lines + 1, 1), all: true));
    });
  }

  measure('$name: find the next match', 1, (_) {
    keep(
      model
          .findNextMatch(
            'compute',
            start,
            isRegex: false,
            matchCase: false,
            wordSeparators: null,
            captureMatches: false,
          )!
          .range
          .startColumn,
    );
  });
  measure('$name: find the places of a letter', 1, (_) {
    keep(
      model
          .findMatches(
            'e',
            isRegex: false,
            matchCase: false,
            wordSeparators: null,
            captureMatches: false,
            limitResultCount: 19999,
          )
          .length,
    );
  });
  final options = ModelDecorationOptions(
    description: 'find-match',
    className: 'findMatch',
    stickiness: .neverGrowsWhenTypingAtEdges,
    zIndex: 10,
  );
  var ids = <String>[];
  List<FindMatch> find() {
    final matches = model.findMatches(
      'compute',
      isRegex: false,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
      limitResultCount: 19999,
    );
    ids = model.deltaDecorations(ids, [
      for (final FindMatch(:range) in matches)
        ModelDeltaDecoration(range: range, options: options),
    ]);
    return matches;
  }

  measure('$name: find a text and mark the matches', 1, (_) {
    keep(find().length);
  });
  final matches = find();
  check('$name: matches', matches.length);
  check('$name: marked', editor.show());
  row(
    'type a letter beside marked matches',
    letters.length,
    () => type(letters),
    prepare: () {
      ids = [];
      find();
    },
  );

  final edits = [
    for (final FindMatch(:range) in matches)
      SingleEditOperation(range: range, text: 'calculate'),
  ];
  row('replace all matches and undo', 1, () {
    model
      ..pushStackElement()
      ..pushEditOperations([atStart], edits, (_) => null)
      ..pushStackElement();
    keep(editor.show());
  });
  check('$name: text', model.getValue() == text ? model.getValueLength() : -1);
  editor.cursors.dispose();
  model.dispose();
}
