// Upstream: src/vs/editor/test/browser/view/viewLine.test.ts
@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

/// Where the cursor of an empty line stands, and how wide the line is.
({int cursorLeft, double width}) _renderEmptyLineWithDecorations(
  List<({String? before, String? after})> decorations,
) {
  final editor = TestEditor(
    '',
    options: EditorOptions(lineHeight: 19),
    styleOfDecoration: (className) => switch (className) {
      'viewLineTest-before' => const PartStyle(emptyWidth: 40),
      'viewLineTest-before2' => const PartStyle(emptyWidth: 25),
      'viewLineTest-after' => const PartStyle(emptyWidth: 30),
      _ => null,
    },
    hasOnlyLines: true,
  );
  try {
    editor.model.deltaDecorations([], [
      for (final (:before, :after) in decorations)
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 1),
          options: ModelDecorationOptions(
            description: 'test',
            beforeContentClassName: before,
            afterContentClassName: after,
          ),
        ),
    ]);
    editor.prepare();
    return (
      cursorLeft: editor.lines
          .visibleRangeForPosition(const Position(1, 1))!
          .left,
      width: editor.lines.getLineWidth(1)!,
    );
  } finally {
    editor.dispose();
  }
}

void main() {
  setUpAll(loadTestFont);

  group('ViewLine', () {
    test(
      'cursor is painted after a before decoration on an empty line (#215390)',
      () => expect(
        _renderEmptyLineWithDecorations([
          (before: 'viewLineTest-before', after: null),
        ]),
        (cursorLeft: 40, width: 40.0),
      ),
    );

    test(
      'cursor is painted after all before decorations on an empty line (#215390)',
      () => expect(
        _renderEmptyLineWithDecorations([
          (before: 'viewLineTest-before', after: null),
          (before: 'viewLineTest-before2', after: null),
        ]),
        (cursorLeft: 65, width: 65.0),
      ),
    );

    test(
      'cursor is painted between before and after decorations on an empty line',
      () => expect(
        _renderEmptyLineWithDecorations([
          (before: 'viewLineTest-before', after: 'viewLineTest-after'),
        ]),
        (cursorLeft: 40, width: 70.0),
      ),
    );

    test(
      'cursor is painted before an after decoration on an empty line',
      () => expect(
        _renderEmptyLineWithDecorations([
          (before: null, after: 'viewLineTest-after'),
        ]),
        (cursorLeft: 0, width: 30.0),
      ),
    );
  });
}
