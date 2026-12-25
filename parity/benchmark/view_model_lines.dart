import 'dart:math' as math;

import 'package:code_studio_parity/cursor_setup.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_configuration.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_guides.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';
import 'package:donaco/src/editor/common/view_model/view_model_decorations.dart';
import 'package:donaco/src/editor/common/view_model/view_model_lines.dart';

import 'measure.dart';

/// The same work as in `view_model_lines.ts`: what the lines of a view do when a
/// file is opened, for each key, each step of a scroll and each fold.
void main() {
  for (final (name, count, line, column) in [
    ('100 lines', 100, _code, -1),
    ('100000 lines', 100000, _code, -1),
    ('100 wrapped lines', 100, _code, 60),
    ('100000 wrapped lines', 100000, _code, 60),
    ('10000 wrapped lines in Vietnamese', 10000, _vietnamese, 60),
  ]) {
    if (isWanted(name)) {
      _measureLines(name, count, line, column);
    }
  }
}

const _code =
    'if (isVisible && !element.hidden) { return element.getBoundingClientRect().width + padding; }';
const _vietnamese =
    '// Tính tổng số lượng dòng có thể nhìn thấy, trừ các dòng đã được gập lại, rồi làm tròn kết quả.';

void _measureLines(String name, int count, String line, int column) {
  final model = createModel(
    [for (var i = 0; i < count; i++) '${'  ' * (i % 5)}$line'].join('\n'),
    Configurations(
      const LanguageConfiguration(
        brackets: [(open: '{', close: '}'), (open: '(', close: ')')],
      ),
    ),
  );
  final factory = MonospaceLineBreaksComputerFactory(
    breakBeforeCharacters:
        EditorOption.wordWrapBreakBeforeCharacters.defaultValue,
    breakAfterCharacters:
        EditorOption.wordWrapBreakAfterCharacters.defaultValue,
  );
  final options = computeOptions(const {});
  WrappingSettings wrapping(int column) => WrappingSettings(
    fontInfo: options.get(.fontInfo),
    wrappingStrategy: .simple,
    wrappingColumn: column,
    wrappingIndent: .same,
    wordBreak: .normal,
    wrapOnEscapedLineFeeds: false,
    useTwoCellFullwidthCharacters: false,
  );
  ViewModelLinesFromProjectedModel create() => ViewModelLinesFromProjectedModel(
    editorId: 1,
    model: model,
    advancedLineBreaksComputerFactory: factory,
    simpleLineBreaksComputerFactory: factory,
    tabSize: 4,
    wrapping: wrapping(column),
  );
  final lines = create();
  final converter = lines.coordinatesConverter;
  var sum = 0;
  void run(String part, int operations, int Function(int i) body) {
    check('$name: $part', body(0));
    measure('$name: $part', operations, (i) => sum += body(i));
  }

  run('open', 1, (_) => create().viewLineCount);
  if (column != -1) {
    run('another width', 1, (i) {
      lines
        ..setWrappingSettings(wrapping(column - 1 - i % 2))
        ..setWrappingSettings(wrapping(column));
      return lines.viewLineCount;
    });
  }

  final middle = count ~/ 2;
  var version = model.versionId;
  run('a letter', 1, (_) {
    final computer = lines.createLineBreaksComputer()..addRequest(middle, null);
    lines
      ..onModelLineChanged(++version, middle, computer.finalize().single)
      ..acceptVersionId(version);
    return converter
        .convertModelPositionToViewPosition(Position(middle, 7))
        .lineNumber;
  });
  run('a new line and back', 1, (_) {
    final computer = lines.createLineBreaksComputer()..addRequest(middle, null);
    lines
      ..onModelLinesInserted(++version, middle, middle, computer.finalize())
      ..acceptVersionId(version);
    final result = lines.viewLineCount;
    lines
      ..onModelLinesDeleted(++version, middle, middle)
      ..acceptVersionId(version);
    return result + lines.viewLineCount;
  });

  int startOf(int i) => 1 + i * 7919 % (lines.viewLineCount - 49);
  final needed = List.filled(50, true);
  run('the data of 50 lines', 50, (i) {
    final start = startOf(i);
    var result = 0;
    for (final line in lines.getViewLinesData(start, start + 49, needed)) {
      result += line!.maxColumn + line.tokens.count;
    }
    return result;
  });
  run('the guides of 50 lines', 50, (i) {
    final start = startOf(i);
    return lines
            .getViewLinesBracketGuides(
              start,
              start + 49,
              Position(start, 1),
              const BracketGuideOptions(
                includeInactive: true,
                horizontalGuides: .enabledForActive,
                highlightActive: true,
              ),
            )
            .length +
        lines.getViewLinesIndentGuides(start, start + 49).length;
  });
  run('100 places there and back', 100, (i) {
    var result = 0;
    for (var j = 0; j < 100; j++) {
      final place = Position(1 + (i + j) * 7919 % count, 1 + j % 90);
      final view = converter.convertModelPositionToViewPosition(place);
      result +=
          view.lineNumber +
          converter.convertViewPositionToModelPosition(view).column;
    }
    return result;
  });

  final folds = [
    for (var line = 5; line + 3 < count; line += math.max(10, count ~/ 2000))
      Range(line, 1, line + 2, 1),
  ];
  run('fold and unfold', 1, (_) {
    lines.setHiddenAreas([const Range(5, 1, 7, 1)]);
    final result = lines.viewLineCount;
    lines.setHiddenAreas(const []);
    return result;
  });
  run('fold and unfold many', 1, (_) {
    lines.setHiddenAreas(folds);
    final result = lines.viewLineCount;
    lines.setHiddenAreas(const []);
    return result;
  });

  // Folding does so after a pause that follows an edit of whole lines.
  lines.setHiddenAreas(folds);
  run(
    'the same folds again',
    1,
    (_) => lines.setHiddenAreas(folds) ? 1 : lines.viewLineCount,
  );
  lines.setHiddenAreas(const []);

  for (final density in [0, 1, 2, 20]) {
    final ids = model.deltaDecorations(const [], [
      for (var line = 1; line <= math.min(count, 5000); line++)
        for (var i = 0; i < density; i++)
          ModelDeltaDecoration(
            range: Range(line, 3 + i, line, 10 + i * 2),
            options: ModelDecorationOptions(
              description: 'test',
              inlineClassName: i.isEven ? 'inline' : null,
              className: 'other',
            ),
          ),
    ]);
    final decorations = ViewModelDecorations(
      editorId: 1,
      model: model,
      configuration: _Configuration(options),
      lines: lines,
      coordinatesConverter: converter,
    );
    int read(int start) {
      final range = Range(start, 1, start + 49, 1);
      return decorations.getDecorationsViewportData(range).decorations.length;
    }

    final limit = math.min(lines.viewLineCount, 5000) - 50;
    final part = 'decorations of 50 lines, $density in each: ';
    // The view goes down line by line.
    run('${part}scroll', 1, (i) => read(1 + i % limit));
    run('${part}after an edit', 1, (i) {
      decorations.reset();
      return read(1 + i % limit);
    });
    model.deltaDecorations(ids, const []);
  }
  keep(sum);
  lines.dispose();
  model.dispose();
}

class _Configuration(@override final ComputedEditorOptions options)
    implements IEditorConfiguration {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
