import 'dart:math' as math;

import 'package:code_studio_parity/cursor_setup.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_configuration.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/editor_common.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';

import 'measure.dart';

/// The same work as in `view_model.ts`: what the whole view model does when a
/// file is opened, for each key, each step of a scroll and each fold.
void main() {
  for (final (name, count, line, wraps) in [
    ('100 lines', 100, _code, false),
    ('100000 lines', 100000, _code, false),
    ('100000 wrapped lines', 100000, _code, true),
    ('10000 wrapped lines in Vietnamese', 10000, _vietnamese, true),
  ]) {
    if (isWanted(name)) {
      _measureViewModel(name, count, line, wraps: wraps);
    }
  }
}

const _code =
    'if (isVisible && !element.hidden) { return element.getBoundingClientRect().width + padding; }';
const _vietnamese =
    '// Tính tổng số lượng dòng có thể nhìn thấy, trừ các dòng đã được gập lại, rồi làm tròn kết quả.';

void _measureViewModel(
  String name,
  int count,
  String line, {
  required bool wraps,
}) {
  final languages = Configurations(
    const LanguageConfiguration(
      brackets: [(open: '{', close: '}'), (open: '(', close: ')')],
    ),
  );
  final model = createModel(
    [for (var i = 0; i < count; i++) '${'  ' * (i % 5)}$line'].join('\n'),
    languages,
  );
  final factory = MonospaceLineBreaksComputerFactory(
    breakBeforeCharacters:
        EditorOption.wordWrapBreakBeforeCharacters.defaultValue,
    breakAfterCharacters:
        EditorOption.wordWrapBreakAfterCharacters.defaultValue,
  );
  // 50 lines high
  final configuration = _Configuration(
    computeOptions({
      if (wraps) ...{'wordWrap': 'wordWrapColumn', 'wordWrapColumn': 60},
    }, height: 950),
  );
  final attached = model.onBeforeAttached();
  ViewModel create(int editorId) => ViewModel(
    editorId: editorId,
    configuration: configuration,
    model: model,
    advancedLineBreaksComputerFactory: factory,
    simpleLineBreaksComputerFactory: factory,
    scheduleAtNextAnimationFrame: (_) => throw StateError('No animation'),
    languageConfigurationService: languages,
    themeService: const _Themes(),
    attachedView: attached,
  );
  var sum = 0;
  void run(String part, int operations, int Function(int i) body) {
    check('$name: $part', body(0));
    measure('$name: $part', operations, (i) => sum += body(i));
  }

  run('open', 1, (_) {
    final viewModel = create(2);
    final result = viewModel.lineCount;
    viewModel.dispose();
    return result;
  });

  final viewModel = create(1);
  final view = _View();
  viewModel.addViewEventHandler(view);
  final layout = viewModel.viewLayout;

  /// What a view asks for to draw what can be seen. It keeps the lines up to
  /// [drawnUpTo], and reads the characters of the others.
  int draw({int drawnUpTo = 0}) {
    final data = layout.getLinesViewportData();
    final from = data.startLineNumber;
    final to = data.endLineNumber;
    viewModel.setViewport(from);
    final range = Range(from, 1, to, viewModel.getLineMaxColumn(to));
    var result = viewModel.getDecorationsInViewport(range).length;
    for (var number = math.max(from, drawnUpTo + 1); number <= to; number++) {
      final data = viewModel.getViewportViewLineRenderingData(range, number);
      final content = data.line.content;
      for (var i = 0; i < content.length; i++) {
        result += content.codeUnitAt(i) & 1;
      }
      result += data.inlineDecorations.length;
    }
    return result;
  }

  void moveTo(List<int> lines) => viewModel.setSelections('test', [
    for (final line in lines) Selection(line, 9, line, 9),
  ]);

  final steps = layout.contentHeight - 950;
  run('scroll by a line and draw', 1, (i) {
    final scrollTop = i * 19 % steps;
    layout.setScrollPosition(.immediate, scrollTop: scrollTop.toDouble());
    return draw(drawnUpTo: scrollTop ~/ 19 + 49);
  });
  run('scroll far and draw', 1, (i) {
    layout.setScrollPosition(
      .immediate,
      scrollTop: (i * 7919 * 19 % steps).toDouble(),
    );
    return draw();
  });
  layout.setScrollPosition(.immediate, scrollTop: 0);

  final folds = [
    for (
      var line = 5;
      line + 3 < count;
      line += count < 10000 ? 10 : count ~/ 2000
    )
      Range(line, 1, line + 2, 1),
  ];
  for (final (part, ranges) in [
    ('fold and unfold', [const Range(5, 1, 7, 1)]),
    ('fold and unfold many', folds),
  ]) {
    run(part, 1, (_) {
      viewModel.setHiddenAreas([...ranges]);
      final result = viewModel.lineCount;
      viewModel.setHiddenAreas(const []);
      return result;
    });
  }
  // Folding does so after a pause that follows an edit of whole lines.
  viewModel.setHiddenAreas([...folds]);
  run('the same folds again', 1, (_) {
    viewModel.setHiddenAreas([...folds]);
    return viewModel.lineCount;
  });
  viewModel.setHiddenAreas(const []);

  // Last, because they leave the text in many pieces
  final middle = count ~/ 2;
  for (final (part, lines) in [
    ('', [middle]),
    (' at 50 cursors', [for (var i = 0; i < 50; i++) middle - 49 + i]),
  ]) {
    moveTo(lines);
    run('a letter and undo$part', 1, (_) {
      model.pushStackElement();
      viewModel.type('x', kKeyboardSource);
      final result = viewModel.selections.first.startColumn;
      model.undo();
      return result + viewModel.lineCount;
    });
    run('a new line and undo$part', 1, (_) {
      model.pushStackElement();
      viewModel.type('\n', kKeyboardSource);
      final result = viewModel.lineCount;
      model.undo();
      return result + viewModel.lineCount;
    });
    run('move$part', 1, (i) {
      moveTo([for (final line in lines) line + i % 2]);
      return viewModel.cursorStates.first.viewState.position.lineNumber;
    });
  }
  keep(sum + view.count);
  viewModel.dispose();
  model.dispose();
}

class _View() extends ViewEventHandler {
  int count = 0;

  @override
  void handleEvents(List<ViewEvent> events) => count += events.length;
}

class _Configuration(@override final ComputedEditorOptions options)
    implements IEditorConfiguration {
  @override
  Event<ConfigurationChangedEvent> get onDidChange => .none;

  @override
  Event<ConfigurationChangedEvent> get onDidChangeFast => .none;

  @override
  set modelLineCount(int value) {}

  @override
  set viewLineCount(int value) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class const _Themes() implements IThemeService {
  @override
  IColorTheme get colorTheme => throw UnimplementedError();

  @override
  Event<IColorTheme> get onDidColorThemeChange => .none;
}
