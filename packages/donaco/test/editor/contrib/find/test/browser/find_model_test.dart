// Upstream: src/vs/editor/contrib/find/test/browser/findModel.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:donaco/src/editor/contrib/find/browser/find_model.dart';
import 'package:donaco/src/editor/contrib/find/browser/find_state.dart';
import 'package:test/test.dart';

import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';

const _kText = '''
// my cool header
#include "cool.h"
#include <iostream>

int main() {
    cout << "hello world, Hello!" << endl;
    cout << "hello world again" << endl;
    cout << "Hello world again" << endl;
    cout << "helloworld again" << endl;
}
// blablablaciao
''';

void findTest(String name, void Function(CodeEditor editor) body) =>
    test(name, () {
      body(createWholeEditor(_kText));

      final builder = PieceTreeTextBufferBuilder()
        ..acceptChunk(_kText.substring(0, 94))
        ..acceptChunk(_kText.substring(94, 195))
        ..acceptChunk(_kText.substring(195));
      body(
        createWholeEditor(
          '',
          model: createTextModel('', source: builder.finish()),
        ),
      );
    });

FindReplaceState createState() {
  final state = FindReplaceState();
  addTearDown(state.dispose);
  return state;
}

FindModel createModel(CodeEditor editor, FindReplaceState state) {
  final model = FindModel(editor, state);
  addTearDown(model.dispose);
  return model;
}

/// Puts the cursor where the user clicks.
void moveTo(CodeEditor editor, Position position) => editor.setSelections(
  [.fromPositions(position)],
  source: 'mouse',
  reason: .explicit,
);

void assertFindState(
  CodeEditor editor,
  Range cursor,
  Range? highlighted,
  List<Range> findDecorations,
) {
  expect(editor.selection.equalsRange(cursor), true, reason: '$cursor');
  final current = <Range>[];
  final all = <Range>[];
  for (final ModelDecoration(:range, :options)
      in editor.text.getAllDecorations()) {
    if (options.className == 'currentFindMatch') current.add(range);
    if (options.className case 'currentFindMatch' || 'findMatch') {
      all.add(range);
    }
  }
  all.sort(Range.compareRangesUsingStarts);
  expect(current, [?highlighted]);
  expect(all, findDecorations);
}

void main() {
  findTest('incremental find from beginning of file', (editor) {
    editor.position = const Position(1, 1);
    final findState = createState();
    final findModel = createModel(editor, findState);

    // simulate typing the search string
    findState.change(searchString: 'H', moveCursor: true);
    assertFindState(
      editor,
      const Range(1, 12, 1, 13),
      const Range(1, 12, 1, 13),
      const [
        Range(1, 12, 1, 13),
        Range(2, 16, 2, 17),
        Range(6, 14, 6, 15),
        Range(6, 27, 6, 28),
        Range(7, 14, 7, 15),
        Range(8, 14, 8, 15),
        Range(9, 14, 9, 15),
      ],
    );

    // simulate typing the search string
    findState.change(searchString: 'He', moveCursor: true);
    assertFindState(
      editor,
      const Range(1, 12, 1, 14),
      const Range(1, 12, 1, 14),
      const [
        Range(1, 12, 1, 14),
        Range(6, 14, 6, 16),
        Range(6, 27, 6, 29),
        Range(7, 14, 7, 16),
        Range(8, 14, 8, 16),
        Range(9, 14, 9, 16),
      ],
    );

    // simulate typing the search string
    findState.change(searchString: 'Hello', moveCursor: true);
    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
        Range(9, 14, 9, 19),
      ],
    );

    // simulate toggling on `matchCase`
    findState.change(matchCase: true, moveCursor: true);
    assertFindState(
      editor,
      const Range(6, 27, 6, 32),
      const Range(6, 27, 6, 32),
      const [Range(6, 27, 6, 32), Range(8, 14, 8, 19)],
    );

    // simulate typing the search string
    findState.change(searchString: 'hello', moveCursor: true);
    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [Range(6, 14, 6, 19), Range(7, 14, 7, 19), Range(9, 14, 9, 19)],
    );

    // simulate toggling on `wholeWord`
    findState.change(wholeWord: true, moveCursor: true);
    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [Range(6, 14, 6, 19), Range(7, 14, 7, 19)],
    );

    // simulate toggling off `matchCase`
    findState.change(matchCase: false, moveCursor: true);
    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );

    // simulate toggling off `wholeWord`
    findState.change(wholeWord: false, moveCursor: true);
    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
        Range(9, 14, 9, 19),
      ],
    );

    // simulate adding a search scope
    findState.change(searchScope: const [Range(8, 1, 10, 1)], moveCursor: true);
    assertFindState(
      editor,
      const Range(8, 14, 8, 19),
      const Range(8, 14, 8, 19),
      const [Range(8, 14, 8, 19), Range(9, 14, 9, 19)],
    );

    // simulate removing the search scope
    findState.change(searchScope: const [], moveCursor: true);
    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
        Range(9, 14, 9, 19),
      ],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('find model removes its decorations', (editor) {
    final findState = createState();
    findState.change(searchString: 'hello', moveCursor: false);
    final findModel = createModel(editor, findState);

    expect(findState.matchesCount, 5);
    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
      Range(9, 14, 9, 19),
    ]);
    findModel.dispose();
    findState.dispose();

    assertFindState(editor, const Range(1, 1, 1, 1), null, []);
  });

  findTest('find model updates state matchesCount', (editor) {
    final findState = createState();
    findState.change(searchString: 'hello', moveCursor: false);
    final findModel = createModel(editor, findState);

    expect(findState.matchesCount, 5);
    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
      Range(9, 14, 9, 19),
    ]);

    findState.change(searchString: 'helloo', moveCursor: false);
    expect(findState.matchesCount, 0);
    assertFindState(editor, const Range(1, 1, 1, 1), null, []);
    findModel.dispose();
    findState.dispose();
  });

  findTest('find model reacts to position change', (editor) {
    final findState = createState();
    findState.change(searchString: 'hello', moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
      Range(9, 14, 9, 19),
    ]);

    moveTo(editor, const Position(6, 20));

    assertFindState(editor, const Range(6, 20, 6, 20), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
      Range(9, 14, 9, 19),
    ]);

    findState.change(searchString: 'Hello', moveCursor: true);
    assertFindState(
      editor,
      const Range(6, 27, 6, 32),
      const Range(6, 27, 6, 32),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
        Range(9, 14, 9, 19),
      ],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('find model next', (editor) {
    final findState = createState();
    findState.change(searchString: 'hello', wholeWord: true, moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(6, 27, 6, 32),
      const Range(6, 27, 6, 32),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(7, 14, 7, 19),
      const Range(7, 14, 7, 19),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(8, 14, 8, 19),
      const Range(8, 14, 8, 19),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('find model next stays in scope', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'hello',
      wholeWord: true,
      searchScope: const [Range(7, 1, 9, 1)],
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(7, 14, 7, 19),
      const Range(7, 14, 7, 19),
      const [Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(8, 14, 8, 19),
      const Range(8, 14, 8, 19),
      const [Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(7, 14, 7, 19),
      const Range(7, 14, 7, 19),
      const [Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('multi-selection find model next stays in scope (overlap)', (
    editor,
  ) {
    final findState = createState();
    findState.change(
      searchString: 'hello',
      wholeWord: true,
      searchScope: const [Range(7, 1, 8, 2), Range(8, 1, 9, 1)],
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(7, 14, 7, 19),
      const Range(7, 14, 7, 19),
      const [Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(8, 14, 8, 19),
      const Range(8, 14, 8, 19),
      const [Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(7, 14, 7, 19),
      const Range(7, 14, 7, 19),
      const [Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('multi-selection find model next stays in scope', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'hello',
      matchCase: true,
      wholeWord: false,
      searchScope: const [Range(6, 1, 7, 38), Range(9, 3, 9, 38)],
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(7, 14, 7, 19),
      Range(9, 14, 9, 19),
    ]);

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [Range(6, 14, 6, 19), Range(7, 14, 7, 19), Range(9, 14, 9, 19)],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(7, 14, 7, 19),
      const Range(7, 14, 7, 19),
      const [Range(6, 14, 6, 19), Range(7, 14, 7, 19), Range(9, 14, 9, 19)],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(9, 14, 9, 19),
      const Range(9, 14, 9, 19),
      const [Range(6, 14, 6, 19), Range(7, 14, 7, 19), Range(9, 14, 9, 19)],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [Range(6, 14, 6, 19), Range(7, 14, 7, 19), Range(9, 14, 9, 19)],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('find model prev', (editor) {
    final findState = createState();
    findState.change(searchString: 'hello', wholeWord: true, moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(8, 14, 8, 19),
      const Range(8, 14, 8, 19),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(7, 14, 7, 19),
      const Range(7, 14, 7, 19),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(6, 27, 6, 32),
      const Range(6, 27, 6, 32),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(8, 14, 8, 19),
      const Range(8, 14, 8, 19),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('find model prev stays in scope', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'hello',
      wholeWord: true,
      searchScope: const [Range(7, 1, 9, 1)],
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(8, 14, 8, 19),
      const Range(8, 14, 8, 19),
      const [Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
    );

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(7, 14, 7, 19),
      const Range(7, 14, 7, 19),
      const [Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
    );

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(8, 14, 8, 19),
      const Range(8, 14, 8, 19),
      const [Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('find model next/prev with no matches', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'helloo',
      wholeWord: true,
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, []);

    findModel.moveToNextMatch();
    assertFindState(editor, const Range(1, 1, 1, 1), null, []);

    findModel.moveToPrevMatch();
    assertFindState(editor, const Range(1, 1, 1, 1), null, []);
    findModel.dispose();
    findState.dispose();
  });

  findTest('find model next/prev respects cursor position', (editor) {
    final findState = createState();
    findState.change(searchString: 'hello', wholeWord: true, moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    moveTo(editor, const Position(6, 20));
    assertFindState(editor, const Range(6, 20, 6, 20), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(6, 27, 6, 32),
      const Range(6, 27, 6, 32),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('find ^', (editor) {
    final findState = createState();
    findState.change(searchString: '^', isRegex: true, moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(1, 1, 1, 1),
      Range(2, 1, 2, 1),
      Range(3, 1, 3, 1),
      Range(4, 1, 4, 1),
      Range(5, 1, 5, 1),
      Range(6, 1, 6, 1),
      Range(7, 1, 7, 1),
      Range(8, 1, 8, 1),
      Range(9, 1, 9, 1),
      Range(10, 1, 10, 1),
      Range(11, 1, 11, 1),
      Range(12, 1, 12, 1),
    ]);

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(2, 1, 2, 1),
      const Range(2, 1, 2, 1),
      const [
        Range(1, 1, 1, 1),
        Range(2, 1, 2, 1),
        Range(3, 1, 3, 1),
        Range(4, 1, 4, 1),
        Range(5, 1, 5, 1),
        Range(6, 1, 6, 1),
        Range(7, 1, 7, 1),
        Range(8, 1, 8, 1),
        Range(9, 1, 9, 1),
        Range(10, 1, 10, 1),
        Range(11, 1, 11, 1),
        Range(12, 1, 12, 1),
      ],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(3, 1, 3, 1),
      const Range(3, 1, 3, 1),
      const [
        Range(1, 1, 1, 1),
        Range(2, 1, 2, 1),
        Range(3, 1, 3, 1),
        Range(4, 1, 4, 1),
        Range(5, 1, 5, 1),
        Range(6, 1, 6, 1),
        Range(7, 1, 7, 1),
        Range(8, 1, 8, 1),
        Range(9, 1, 9, 1),
        Range(10, 1, 10, 1),
        Range(11, 1, 11, 1),
        Range(12, 1, 12, 1),
      ],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('find \$', (editor) {
    final findState = createState();
    findState.change(searchString: '\$', isRegex: true, moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(1, 18, 1, 18),
      Range(2, 18, 2, 18),
      Range(3, 20, 3, 20),
      Range(4, 1, 4, 1),
      Range(5, 13, 5, 13),
      Range(6, 43, 6, 43),
      Range(7, 41, 7, 41),
      Range(8, 41, 8, 41),
      Range(9, 40, 9, 40),
      Range(10, 2, 10, 2),
      Range(11, 17, 11, 17),
      Range(12, 1, 12, 1),
    ]);

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(1, 18, 1, 18),
      const Range(1, 18, 1, 18),
      const [
        Range(1, 18, 1, 18),
        Range(2, 18, 2, 18),
        Range(3, 20, 3, 20),
        Range(4, 1, 4, 1),
        Range(5, 13, 5, 13),
        Range(6, 43, 6, 43),
        Range(7, 41, 7, 41),
        Range(8, 41, 8, 41),
        Range(9, 40, 9, 40),
        Range(10, 2, 10, 2),
        Range(11, 17, 11, 17),
        Range(12, 1, 12, 1),
      ],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(2, 18, 2, 18),
      const Range(2, 18, 2, 18),
      const [
        Range(1, 18, 1, 18),
        Range(2, 18, 2, 18),
        Range(3, 20, 3, 20),
        Range(4, 1, 4, 1),
        Range(5, 13, 5, 13),
        Range(6, 43, 6, 43),
        Range(7, 41, 7, 41),
        Range(8, 41, 8, 41),
        Range(9, 40, 9, 40),
        Range(10, 2, 10, 2),
        Range(11, 17, 11, 17),
        Range(12, 1, 12, 1),
      ],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(3, 20, 3, 20),
      const Range(3, 20, 3, 20),
      const [
        Range(1, 18, 1, 18),
        Range(2, 18, 2, 18),
        Range(3, 20, 3, 20),
        Range(4, 1, 4, 1),
        Range(5, 13, 5, 13),
        Range(6, 43, 6, 43),
        Range(7, 41, 7, 41),
        Range(8, 41, 8, 41),
        Range(9, 40, 9, 40),
        Range(10, 2, 10, 2),
        Range(11, 17, 11, 17),
        Range(12, 1, 12, 1),
      ],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('find next ^\$', (editor) {
    final findState = createState();
    findState.change(searchString: '^\$', isRegex: true, moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(4, 1, 4, 1),
      Range(12, 1, 12, 1),
    ]);

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(4, 1, 4, 1),
      const Range(4, 1, 4, 1),
      const [Range(4, 1, 4, 1), Range(12, 1, 12, 1)],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(12, 1, 12, 1),
      const Range(12, 1, 12, 1),
      const [Range(4, 1, 4, 1), Range(12, 1, 12, 1)],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(4, 1, 4, 1),
      const Range(4, 1, 4, 1),
      const [Range(4, 1, 4, 1), Range(12, 1, 12, 1)],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('find .*', (editor) {
    final findState = createState();
    findState.change(searchString: '.*', isRegex: true, moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(1, 1, 1, 18),
      Range(2, 1, 2, 18),
      Range(3, 1, 3, 20),
      Range(4, 1, 4, 1),
      Range(5, 1, 5, 13),
      Range(6, 1, 6, 43),
      Range(7, 1, 7, 41),
      Range(8, 1, 8, 41),
      Range(9, 1, 9, 40),
      Range(10, 1, 10, 2),
      Range(11, 1, 11, 17),
      Range(12, 1, 12, 1),
    ]);
    findModel.dispose();
    findState.dispose();
  });

  findTest('find next ^.*\$', (editor) {
    final findState = createState();
    findState.change(searchString: '^.*\$', isRegex: true, moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(1, 1, 1, 18),
      Range(2, 1, 2, 18),
      Range(3, 1, 3, 20),
      Range(4, 1, 4, 1),
      Range(5, 1, 5, 13),
      Range(6, 1, 6, 43),
      Range(7, 1, 7, 41),
      Range(8, 1, 8, 41),
      Range(9, 1, 9, 40),
      Range(10, 1, 10, 2),
      Range(11, 1, 11, 17),
      Range(12, 1, 12, 1),
    ]);

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(1, 1, 1, 18),
      const Range(1, 1, 1, 18),
      const [
        Range(1, 1, 1, 18),
        Range(2, 1, 2, 18),
        Range(3, 1, 3, 20),
        Range(4, 1, 4, 1),
        Range(5, 1, 5, 13),
        Range(6, 1, 6, 43),
        Range(7, 1, 7, 41),
        Range(8, 1, 8, 41),
        Range(9, 1, 9, 40),
        Range(10, 1, 10, 2),
        Range(11, 1, 11, 17),
        Range(12, 1, 12, 1),
      ],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(2, 1, 2, 18),
      const Range(2, 1, 2, 18),
      const [
        Range(1, 1, 1, 18),
        Range(2, 1, 2, 18),
        Range(3, 1, 3, 20),
        Range(4, 1, 4, 1),
        Range(5, 1, 5, 13),
        Range(6, 1, 6, 43),
        Range(7, 1, 7, 41),
        Range(8, 1, 8, 41),
        Range(9, 1, 9, 40),
        Range(10, 1, 10, 2),
        Range(11, 1, 11, 17),
        Range(12, 1, 12, 1),
      ],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('find prev ^.*\$', (editor) {
    final findState = createState();
    findState.change(searchString: '^.*\$', isRegex: true, moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(1, 1, 1, 18),
      Range(2, 1, 2, 18),
      Range(3, 1, 3, 20),
      Range(4, 1, 4, 1),
      Range(5, 1, 5, 13),
      Range(6, 1, 6, 43),
      Range(7, 1, 7, 41),
      Range(8, 1, 8, 41),
      Range(9, 1, 9, 40),
      Range(10, 1, 10, 2),
      Range(11, 1, 11, 17),
      Range(12, 1, 12, 1),
    ]);

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(12, 1, 12, 1),
      const Range(12, 1, 12, 1),
      const [
        Range(1, 1, 1, 18),
        Range(2, 1, 2, 18),
        Range(3, 1, 3, 20),
        Range(4, 1, 4, 1),
        Range(5, 1, 5, 13),
        Range(6, 1, 6, 43),
        Range(7, 1, 7, 41),
        Range(8, 1, 8, 41),
        Range(9, 1, 9, 40),
        Range(10, 1, 10, 2),
        Range(11, 1, 11, 17),
        Range(12, 1, 12, 1),
      ],
    );

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(11, 1, 11, 17),
      const Range(11, 1, 11, 17),
      const [
        Range(1, 1, 1, 18),
        Range(2, 1, 2, 18),
        Range(3, 1, 3, 20),
        Range(4, 1, 4, 1),
        Range(5, 1, 5, 13),
        Range(6, 1, 6, 43),
        Range(7, 1, 7, 41),
        Range(8, 1, 8, 41),
        Range(9, 1, 9, 40),
        Range(10, 1, 10, 2),
        Range(11, 1, 11, 17),
        Range(12, 1, 12, 1),
      ],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('find prev ^\$', (editor) {
    final findState = createState();
    findState.change(searchString: '^\$', isRegex: true, moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(4, 1, 4, 1),
      Range(12, 1, 12, 1),
    ]);

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(12, 1, 12, 1),
      const Range(12, 1, 12, 1),
      const [Range(4, 1, 4, 1), Range(12, 1, 12, 1)],
    );

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(4, 1, 4, 1),
      const Range(4, 1, 4, 1),
      const [Range(4, 1, 4, 1), Range(12, 1, 12, 1)],
    );

    findModel.moveToPrevMatch();
    assertFindState(
      editor,
      const Range(12, 1, 12, 1),
      const Range(12, 1, 12, 1),
      const [Range(4, 1, 4, 1), Range(12, 1, 12, 1)],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('replace hello', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'hello',
      replaceString: 'hi',
      wholeWord: true,
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    moveTo(editor, const Position(6, 20));
    assertFindState(editor, const Range(6, 20, 6, 20), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);
    expect(
      editor.text.getLineContent(6),
      '    cout << "hello world, Hello!" << endl;',
    );

    findModel.replace();
    assertFindState(
      editor,
      const Range(6, 27, 6, 32),
      const Range(6, 27, 6, 32),
      const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ],
    );
    expect(
      editor.text.getLineContent(6),
      '    cout << "hello world, Hello!" << endl;',
    );

    findModel.replace();
    assertFindState(
      editor,
      const Range(7, 14, 7, 19),
      const Range(7, 14, 7, 19),
      const [Range(6, 14, 6, 19), Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
    );
    expect(
      editor.text.getLineContent(6),
      '    cout << "hello world, hi!" << endl;',
    );

    findModel.replace();
    assertFindState(
      editor,
      const Range(8, 14, 8, 19),
      const Range(8, 14, 8, 19),
      const [Range(6, 14, 6, 19), Range(8, 14, 8, 19)],
    );
    expect(
      editor.text.getLineContent(7),
      '    cout << "hi world again" << endl;',
    );

    findModel.replace();
    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [Range(6, 14, 6, 19)],
    );
    expect(
      editor.text.getLineContent(8),
      '    cout << "hi world again" << endl;',
    );

    findModel.replace();
    assertFindState(editor, const Range(6, 16, 6, 16), null, []);
    expect(
      editor.text.getLineContent(6),
      '    cout << "hi world, hi!" << endl;',
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('replace bla', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'bla',
      replaceString: 'ciao',
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(11, 4, 11, 7),
      Range(11, 7, 11, 10),
      Range(11, 10, 11, 13),
    ]);

    findModel.replace();
    assertFindState(
      editor,
      const Range(11, 4, 11, 7),
      const Range(11, 4, 11, 7),
      const [Range(11, 4, 11, 7), Range(11, 7, 11, 10), Range(11, 10, 11, 13)],
    );
    expect(editor.text.getLineContent(11), '// blablablaciao');

    findModel.replace();
    assertFindState(
      editor,
      const Range(11, 8, 11, 11),
      const Range(11, 8, 11, 11),
      const [Range(11, 8, 11, 11), Range(11, 11, 11, 14)],
    );
    expect(editor.text.getLineContent(11), '// ciaoblablaciao');

    findModel.replace();
    assertFindState(
      editor,
      const Range(11, 12, 11, 15),
      const Range(11, 12, 11, 15),
      const [Range(11, 12, 11, 15)],
    );
    expect(editor.text.getLineContent(11), '// ciaociaoblaciao');

    findModel.replace();
    assertFindState(editor, const Range(11, 16, 11, 16), null, []);
    expect(editor.text.getLineContent(11), '// ciaociaociaociao');
    findModel.dispose();
    findState.dispose();
  });

  findTest('replaceAll hello', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'hello',
      replaceString: 'hi',
      wholeWord: true,
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    moveTo(editor, const Position(6, 20));
    assertFindState(editor, const Range(6, 20, 6, 20), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);
    expect(
      editor.text.getLineContent(6),
      '    cout << "hello world, Hello!" << endl;',
    );

    findModel.replaceAll();
    assertFindState(editor, const Range(6, 17, 6, 17), null, []);
    expect(
      editor.text.getLineContent(6),
      '    cout << "hi world, hi!" << endl;',
    );
    expect(
      editor.text.getLineContent(7),
      '    cout << "hi world again" << endl;',
    );
    expect(
      editor.text.getLineContent(8),
      '    cout << "hi world again" << endl;',
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('replaceAll two spaces with one space', (editor) {
    final findState = createState();
    findState.change(searchString: '  ', replaceString: ' ', moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 1, 6, 3),
      Range(6, 3, 6, 5),
      Range(7, 1, 7, 3),
      Range(7, 3, 7, 5),
      Range(8, 1, 8, 3),
      Range(8, 3, 8, 5),
      Range(9, 1, 9, 3),
      Range(9, 3, 9, 5),
    ]);

    findModel.replaceAll();
    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 1, 6, 3),
      Range(7, 1, 7, 3),
      Range(8, 1, 8, 3),
      Range(9, 1, 9, 3),
    ]);
    expect(
      editor.text.getLineContent(6),
      '  cout << "hello world, Hello!" << endl;',
    );
    expect(
      editor.text.getLineContent(7),
      '  cout << "hello world again" << endl;',
    );
    expect(
      editor.text.getLineContent(8),
      '  cout << "Hello world again" << endl;',
    );
    expect(
      editor.text.getLineContent(9),
      '  cout << "helloworld again" << endl;',
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('replaceAll bla', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'bla',
      replaceString: 'ciao',
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(11, 4, 11, 7),
      Range(11, 7, 11, 10),
      Range(11, 10, 11, 13),
    ]);

    findModel.replaceAll();
    assertFindState(editor, const Range(1, 1, 1, 1), null, []);
    expect(editor.text.getLineContent(11), '// ciaociaociaociao');
    findModel.dispose();
    findState.dispose();
  });

  findTest('replaceAll bla with \\t\\n', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'bla',
      replaceString: '<\\n\\t>',
      isRegex: true,
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(11, 4, 11, 7),
      Range(11, 7, 11, 10),
      Range(11, 10, 11, 13),
    ]);

    findModel.replaceAll();
    assertFindState(editor, const Range(1, 1, 1, 1), null, []);
    expect(editor.text.getLineContent(11), '// <');
    expect(editor.text.getLineContent(12), '\t><');
    expect(editor.text.getLineContent(13), '\t><');
    expect(editor.text.getLineContent(14), '\t>ciao');
    findModel.dispose();
    findState.dispose();
  });

  findTest(
    'issue #3516: "replace all" moves page/cursor/focus/scroll to the place of the last replacement',
    (editor) {
      final findState = createState();
      findState.change(
        searchString: 'include',
        replaceString: 'bar',
        moveCursor: false,
      );
      final findModel = createModel(editor, findState);

      assertFindState(editor, const Range(1, 1, 1, 1), null, const [
        Range(2, 2, 2, 9),
        Range(3, 2, 3, 9),
      ]);

      findModel.replaceAll();
      assertFindState(editor, const Range(1, 1, 1, 1), null, []);

      expect(editor.text.getLineContent(2), '#bar "cool.h"');
      expect(editor.text.getLineContent(3), '#bar <iostream>');
      findModel.dispose();
      findState.dispose();
    },
  );

  findTest('listens to model content changes', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'hello',
      replaceString: 'hi',
      wholeWord: true,
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    editor.text.setValue('hello\nhi');
    assertFindState(editor, const Range(1, 1, 1, 1), null, []);
    findModel.dispose();
    findState.dispose();
  });

  findTest('selectAllMatches', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'hello',
      replaceString: 'hi',
      wholeWord: true,
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    findModel.selectAllMatches();

    expect(editor.selections, const [
      Selection(6, 14, 6, 19),
      Selection(6, 27, 6, 32),
      Selection(7, 14, 7, 19),
      Selection(8, 14, 8, 19),
    ]);

    assertFindState(editor, const Range(6, 14, 6, 19), null, [
      const Range(6, 14, 6, 19),
      const Range(6, 27, 6, 32),
      const Range(7, 14, 7, 19),
      const Range(8, 14, 8, 19),
    ]);
    findModel.dispose();
    findState.dispose();
  });

  findTest(
    'issue #14143 selectAllMatches should maintain primary cursor if feasible',
    (editor) {
      final findState = createState();
      findState.change(
        searchString: 'hello',
        replaceString: 'hi',
        wholeWord: true,
        moveCursor: false,
      );
      final findModel = createModel(editor, findState);

      assertFindState(editor, const Range(1, 1, 1, 1), null, const [
        Range(6, 14, 6, 19),
        Range(6, 27, 6, 32),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ]);

      editor.selection = const Selection(7, 14, 7, 19);

      findModel.selectAllMatches();

      expect(editor.selections, const [
        Selection(7, 14, 7, 19),
        Selection(6, 14, 6, 19),
        Selection(6, 27, 6, 32),
        Selection(8, 14, 8, 19),
      ]);

      expect(
        editor.selection.toString(),
        const Selection(7, 14, 7, 19).toString(),
      );

      assertFindState(editor, const Range(7, 14, 7, 19), null, [
        const Range(6, 14, 6, 19),
        const Range(6, 27, 6, 32),
        const Range(7, 14, 7, 19),
        const Range(8, 14, 8, 19),
      ]);
      findModel.dispose();
      findState.dispose();
    },
  );

  findTest('issue #1914: NPE when there is only one find match', (editor) {
    final findState = createState();
    findState.change(searchString: 'cool.h', moveCursor: false);
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(2, 11, 2, 17),
    ]);

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(2, 11, 2, 17),
      const Range(2, 11, 2, 17),
      const [Range(2, 11, 2, 17)],
    );

    findModel.moveToNextMatch();
    assertFindState(
      editor,
      const Range(2, 11, 2, 17),
      const Range(2, 11, 2, 17),
      const [Range(2, 11, 2, 17)],
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('replace when search string has look ahed regex', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'hello(?=\\sworld)',
      replaceString: 'hi',
      isRegex: true,
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    findModel.replace();

    assertFindState(
      editor,
      const Range(6, 14, 6, 19),
      const Range(6, 14, 6, 19),
      const [Range(6, 14, 6, 19), Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
    );
    expect(
      editor.text.getLineContent(6),
      '    cout << "hello world, Hello!" << endl;',
    );

    findModel.replace();
    assertFindState(
      editor,
      const Range(7, 14, 7, 19),
      const Range(7, 14, 7, 19),
      const [Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
    );
    expect(
      editor.text.getLineContent(6),
      '    cout << "hi world, Hello!" << endl;',
    );

    findModel.replace();
    assertFindState(
      editor,
      const Range(8, 14, 8, 19),
      const Range(8, 14, 8, 19),
      const [Range(8, 14, 8, 19)],
    );
    expect(
      editor.text.getLineContent(7),
      '    cout << "hi world again" << endl;',
    );

    findModel.replace();
    assertFindState(editor, const Range(8, 16, 8, 16), null, []);
    expect(
      editor.text.getLineContent(8),
      '    cout << "hi world again" << endl;',
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest(
    'replace when search string has look ahed regex and cursor is at the last find match',
    (editor) {
      final findState = createState();
      findState.change(
        searchString: 'hello(?=\\sworld)',
        replaceString: 'hi',
        isRegex: true,
        moveCursor: false,
      );
      final findModel = createModel(editor, findState);

      moveTo(editor, const Position(8, 14));

      assertFindState(editor, const Range(8, 14, 8, 14), null, const [
        Range(6, 14, 6, 19),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ]);

      findModel.replace();

      assertFindState(
        editor,
        const Range(8, 14, 8, 19),
        const Range(8, 14, 8, 19),
        const [Range(6, 14, 6, 19), Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
      );

      expect(
        editor.text.getLineContent(8),
        '    cout << "Hello world again" << endl;',
      );

      findModel.replace();
      assertFindState(
        editor,
        const Range(6, 14, 6, 19),
        const Range(6, 14, 6, 19),
        const [Range(6, 14, 6, 19), Range(7, 14, 7, 19)],
      );
      expect(
        editor.text.getLineContent(8),
        '    cout << "hi world again" << endl;',
      );

      findModel.replace();
      assertFindState(
        editor,
        const Range(7, 14, 7, 19),
        const Range(7, 14, 7, 19),
        const [Range(7, 14, 7, 19)],
      );
      expect(
        editor.text.getLineContent(6),
        '    cout << "hi world, Hello!" << endl;',
      );

      findModel.replace();
      assertFindState(editor, const Range(7, 16, 7, 16), null, []);
      expect(
        editor.text.getLineContent(7),
        '    cout << "hi world again" << endl;',
      );
      findModel.dispose();
      findState.dispose();
    },
  );

  findTest('replaceAll when search string has look ahed regex', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'hello(?=\\sworld)',
      replaceString: 'hi',
      isRegex: true,
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    findModel.replaceAll();

    expect(
      editor.text.getLineContent(6),
      '    cout << "hi world, Hello!" << endl;',
    );
    expect(
      editor.text.getLineContent(7),
      '    cout << "hi world again" << endl;',
    );
    expect(
      editor.text.getLineContent(8),
      '    cout << "hi world again" << endl;',
    );

    assertFindState(editor, const Range(1, 1, 1, 1), null, []);
    findModel.dispose();
    findState.dispose();
  });

  findTest(
    'replace when search string has look ahed regex and replace string has capturing groups',
    (editor) {
      final findState = createState();
      findState.change(
        searchString: 'hel(lo)(?=\\sworld)',
        replaceString: 'hi\$1',
        isRegex: true,
        moveCursor: false,
      );
      final findModel = createModel(editor, findState);

      assertFindState(editor, const Range(1, 1, 1, 1), null, const [
        Range(6, 14, 6, 19),
        Range(7, 14, 7, 19),
        Range(8, 14, 8, 19),
      ]);

      findModel.replace();

      assertFindState(
        editor,
        const Range(6, 14, 6, 19),
        const Range(6, 14, 6, 19),
        const [Range(6, 14, 6, 19), Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
      );
      expect(
        editor.text.getLineContent(6),
        '    cout << "hello world, Hello!" << endl;',
      );

      findModel.replace();
      assertFindState(
        editor,
        const Range(7, 14, 7, 19),
        const Range(7, 14, 7, 19),
        const [Range(7, 14, 7, 19), Range(8, 14, 8, 19)],
      );
      expect(
        editor.text.getLineContent(6),
        '    cout << "hilo world, Hello!" << endl;',
      );

      findModel.replace();
      assertFindState(
        editor,
        const Range(8, 14, 8, 19),
        const Range(8, 14, 8, 19),
        const [Range(8, 14, 8, 19)],
      );
      expect(
        editor.text.getLineContent(7),
        '    cout << "hilo world again" << endl;',
      );

      findModel.replace();
      assertFindState(editor, const Range(8, 18, 8, 18), null, []);
      expect(
        editor.text.getLineContent(8),
        '    cout << "hilo world again" << endl;',
      );
      findModel.dispose();
      findState.dispose();
    },
  );

  findTest(
    'replaceAll when search string has look ahed regex and replace string has capturing groups',
    (editor) {
      final findState = createState();
      findState.change(
        searchString: 'wo(rl)d(?=.*;\$)',
        replaceString: 'gi\$1',
        isRegex: true,
        moveCursor: false,
      );
      final findModel = createModel(editor, findState);

      assertFindState(editor, const Range(1, 1, 1, 1), null, const [
        Range(6, 20, 6, 25),
        Range(7, 20, 7, 25),
        Range(8, 20, 8, 25),
        Range(9, 19, 9, 24),
      ]);

      findModel.replaceAll();

      expect(
        editor.text.getLineContent(6),
        '    cout << "hello girl, Hello!" << endl;',
      );
      expect(
        editor.text.getLineContent(7),
        '    cout << "hello girl again" << endl;',
      );
      expect(
        editor.text.getLineContent(8),
        '    cout << "Hello girl again" << endl;',
      );
      expect(
        editor.text.getLineContent(9),
        '    cout << "hellogirl again" << endl;',
      );

      assertFindState(editor, const Range(1, 1, 1, 1), null, []);
      findModel.dispose();
      findState.dispose();
    },
  );

  findTest(
    'replaceAll when search string is multiline and has look ahed regex and replace string has capturing groups',
    (editor) {
      final findState = createState();
      findState.change(
        searchString: 'wo(rl)d(.*;\\n)(?=.*hello)',
        replaceString: 'gi\$1\$2',
        isRegex: true,
        matchCase: true,
        moveCursor: false,
      );
      final findModel = createModel(editor, findState);

      assertFindState(editor, const Range(1, 1, 1, 1), null, const [
        Range(6, 20, 7, 1),
        Range(8, 20, 9, 1),
      ]);

      findModel.replaceAll();

      expect(
        editor.text.getLineContent(6),
        '    cout << "hello girl, Hello!" << endl;',
      );
      expect(
        editor.text.getLineContent(8),
        '    cout << "Hello girl again" << endl;',
      );

      assertFindState(editor, const Range(1, 1, 1, 1), null, []);
      findModel.dispose();
      findState.dispose();
    },
  );

  findTest('replaceAll preserving case', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'hello',
      replaceString: 'goodbye',
      isRegex: false,
      matchCase: false,
      preserveCase: true,
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
      Range(9, 14, 9, 19),
    ]);

    findModel.replaceAll();

    expect(
      editor.text.getLineContent(6),
      '    cout << "goodbye world, Goodbye!" << endl;',
    );
    expect(
      editor.text.getLineContent(7),
      '    cout << "goodbye world again" << endl;',
    );
    expect(
      editor.text.getLineContent(8),
      '    cout << "Goodbye world again" << endl;',
    );
    expect(
      editor.text.getLineContent(9),
      '    cout << "goodbyeworld again" << endl;',
    );

    assertFindState(editor, const Range(1, 1, 1, 1), null, []);
    findModel.dispose();
    findState.dispose();
  });

  findTest('issue #18711 replaceAll with empty string', (editor) {
    final findState = createState();
    findState.change(
      searchString: 'hello',
      replaceString: '',
      wholeWord: true,
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(6, 14, 6, 19),
      Range(6, 27, 6, 32),
      Range(7, 14, 7, 19),
      Range(8, 14, 8, 19),
    ]);

    findModel.replaceAll();
    assertFindState(editor, const Range(1, 1, 1, 1), null, []);
    expect(editor.text.getLineContent(6), '    cout << " world, !" << endl;');
    expect(
      editor.text.getLineContent(7),
      '    cout << " world again" << endl;',
    );
    expect(
      editor.text.getLineContent(8),
      '    cout << " world again" << endl;',
    );
    findModel.dispose();
    findState.dispose();
  });

  findTest('issue #32522 replaceAll with ^ on more than 1000 matches', (
    editor,
  ) {
    var initialText = '';
    for (var i = 0; i < 1100; i++) {
      initialText += 'line$i\n';
    }
    editor.text.setValue(initialText);
    final findState = createState();
    findState.change(
      searchString: '^',
      replaceString: 'a ',
      isRegex: true,
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    findModel.replaceAll();

    var expectedText = '';
    for (var i = 0; i < 1100; i++) {
      expectedText += 'a line$i\n';
    }
    expectedText += 'a ';
    expect(editor.text.getValue(), expectedText);
    findModel.dispose();
    findState.dispose();
  });

  findTest(
    'issue #19740 Find and replace capture group/backreference inserts `undefined` instead of empty string',
    (editor) {
      final findState = createState();
      findState.change(
        searchString: 'hello(z)?',
        replaceString: 'hi\$1',
        isRegex: true,
        matchCase: true,
        moveCursor: false,
      );
      final findModel = createModel(editor, findState);

      assertFindState(editor, const Range(1, 1, 1, 1), null, const [
        Range(6, 14, 6, 19),
        Range(7, 14, 7, 19),
        Range(9, 14, 9, 19),
      ]);

      findModel.replaceAll();
      assertFindState(editor, const Range(1, 1, 1, 1), null, []);
      expect(
        editor.text.getLineContent(6),
        '    cout << "hi world, Hello!" << endl;',
      );
      expect(
        editor.text.getLineContent(7),
        '    cout << "hi world again" << endl;',
      );
      expect(
        editor.text.getLineContent(9),
        '    cout << "hiworld again" << endl;',
      );
      findModel.dispose();
      findState.dispose();
    },
  );

  findTest('issue #27083. search scope works even if it is a single line', (
    editor,
  ) {
    final findState = createState();
    findState.change(
      searchString: 'hello',
      wholeWord: true,
      searchScope: const [Range(7, 1, 8, 1)],
      moveCursor: false,
    );
    final findModel = createModel(editor, findState);

    assertFindState(editor, const Range(1, 1, 1, 1), null, const [
      Range(7, 14, 7, 19),
    ]);
    findModel.dispose();
    findState.dispose();
  });

  findTest(
    'issue #3516: Control behavior of "Next" operations (not looping back to beginning)',
    (editor) {
      final findState = createState();
      findState.change(searchString: 'hello', loop: false, moveCursor: false);
      final findModel = createModel(editor, findState);

      expect(findState.matchesCount, 5);

      // Test next operations
      expect(findState.matchesPosition, 0);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 1);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, false);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 2);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 3);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 4);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 5);
      expect(findState.canNavigateForward, false);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 5);
      expect(findState.canNavigateForward, false);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 5);
      expect(findState.canNavigateForward, false);
      expect(findState.canNavigateBack, true);

      // Test previous operations
      findModel.moveToPrevMatch();
      expect(findState.matchesPosition, 4);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToPrevMatch();
      expect(findState.matchesPosition, 3);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToPrevMatch();
      expect(findState.matchesPosition, 2);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToPrevMatch();
      expect(findState.matchesPosition, 1);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, false);

      findModel.moveToPrevMatch();
      expect(findState.matchesPosition, 1);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, false);

      findModel.moveToPrevMatch();
      expect(findState.matchesPosition, 1);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, false);
    },
  );

  findTest(
    'issue #3516: Control behavior of "Next" operations (looping back to beginning)',
    (editor) {
      final findState = createState();
      findState.change(searchString: 'hello', moveCursor: false);
      final findModel = createModel(editor, findState);

      expect(findState.matchesCount, 5);

      // Test next operations
      expect(findState.matchesPosition, 0);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 1);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 2);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 3);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 4);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 5);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 1);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToNextMatch();
      expect(findState.matchesPosition, 2);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      // Test previous operations
      findModel.moveToPrevMatch();
      expect(findState.matchesPosition, 1);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToPrevMatch();
      expect(findState.matchesPosition, 5);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToPrevMatch();
      expect(findState.matchesPosition, 4);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToPrevMatch();
      expect(findState.matchesPosition, 3);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToPrevMatch();
      expect(findState.matchesPosition, 2);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);

      findModel.moveToPrevMatch();
      expect(findState.matchesPosition, 1);
      expect(findState.canNavigateForward, true);
      expect(findState.canNavigateBack, true);
    },
  );

  test(
    'issue #288515: Wrong current index in find widget if matches > 1000',
    () {
      final editor = createWholeEditor(List.filled(1001, 'hello').join('\n'))
        // With the cursor at line 900, it is match 900.
        ..selection = const Selection(900, 1, 900, 6);
      final findState = createState();
      findState.change(searchString: 'hello', moveCursor: false);
      createModel(editor, findState);
      expect(findState.matchesCount, 1001);
      expect(findState.matchesPosition, 900);
    },
  );
}
