// Upstream: src/vs/editor/test/browser/view/viewLine.test.ts
@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kWidths = {
  'viewLineTest-before': 40.0,
  'viewLineTest-before2': 25.0,
  'viewLineTest-after': 30.0,
};

/// Where the cursor of an empty line stands, and from where to where each
/// decoration is.
Map<String, Object> _renderEmptyLineWithDecorations(
  List<({String? before, String? after})> decorations,
) {
  final editor = TestEditor(
    '',
    options: EditorOptions(lineHeight: 19),
    styleOfDecoration: (className) => switch (_kWidths[className]) {
      null => null,
      final width => PartStyle(emptyWidth: width),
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
    // They are drawn in the order of the parts, one beside the other.
    final edges = <(String, double, double)>[];
    var left = 0.0;
    for (final RenderedPart(:className)
        in editor.lines.getLineInput(1)!.render().parts) {
      if (_kWidths[className] case final width?) {
        edges.add((className, left, left += width));
      }
    }
    expect(editor.lines.getLineWidth(1), left);
    return {
      'cursorLeft': editor.lines
          .visibleRangeForPosition(const Position(1, 1))!
          .left,
      'decorationEdges': edges,
    };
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
        {
          'cursorLeft': 40,
          'decorationEdges': [('viewLineTest-before', 0.0, 40.0)],
        },
      ),
    );

    test(
      'cursor is painted after all before decorations on an empty line (#215390)',
      () => expect(
        _renderEmptyLineWithDecorations([
          (before: 'viewLineTest-before', after: null),
          (before: 'viewLineTest-before2', after: null),
        ]),
        {
          'cursorLeft': 65,
          'decorationEdges': [
            ('viewLineTest-before', 0.0, 40.0),
            ('viewLineTest-before2', 40.0, 65.0),
          ],
        },
      ),
    );

    test(
      'cursor is painted between before and after decorations on an empty line',
      () => expect(
        _renderEmptyLineWithDecorations([
          (before: 'viewLineTest-before', after: 'viewLineTest-after'),
        ]),
        {
          'cursorLeft': 40,
          'decorationEdges': [
            ('viewLineTest-before', 0.0, 40.0),
            ('viewLineTest-after', 40.0, 70.0),
          ],
        },
      ),
    );

    test(
      'cursor is painted before an after decoration on an empty line',
      () => expect(
        _renderEmptyLineWithDecorations([
          (before: null, after: 'viewLineTest-after'),
        ]),
        {
          'cursorLeft': 0,
          'decorationEdges': [('viewLineTest-after', 0.0, 30.0)],
        },
      ),
    );
  });
}
