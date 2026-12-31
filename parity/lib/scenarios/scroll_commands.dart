import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'cursor_commands.dart' show scrollCommands;
import 'cursors.dart';

/// Covers the commands of `coreCommands.ts` that scroll, with the arguments that
/// they get from the settings, one after the other in a view whose lines wrap,
/// with folds and view zones.
class ScrollCommandsScenario extends Scenario {
  const ScrollCommandsScenario();

  @override
  String get name => 'scrollCommands';

  @override
  Object? generate(Rng rng) {
    bool one(int share) => rng.below(share) == 0;
    final lineCount = 1 + rng.below(one(3) ? 6 : 60);
    return {
      'text': [
        for (var i = 0; i < lineCount; i++) 'ab c' * rng.below(one(4) ? 12 : 3),
      ].join('\n'),
      'height': 1 + rng.below(400),
      'settings': {
        if (one(2)) ...{
          'wordWrap': 'wordWrapColumn',
          'wordWrapColumn': 3 + rng.below(20),
        },
        if (one(2)) 'cursorSurroundingLines': rng.below(8),
        if (one(2)) 'stickyScroll': {'enabled': !one(3), 'maxLineCount': 3},
        if (one(3)) 'scrollBeyondLastLine': false,
        if (one(3)) 'padding': {'top': rng.below(30), 'bottom': rng.below(30)},
      },
      'maxLineWidth': one(4) ? 0 : rng.below(1000),
      'folds': one(2)
          ? <Object?>[]
          : [
              for (
                var line = 1 + rng.below(9);
                line <= lineCount;
                line += 2 + rng.below(9)
              )
                [line, line = math.min(lineCount, line + rng.below(6))],
            ],
      'zones': [
        if (one(2))
          for (var i = rng.below(4); i > 0; i--)
            [rng.below(lineCount + 1), rng.below(60)],
      ],
      'steps': [
        for (var i = 1 + rng.below(12); i > 0; i--)
          switch (rng.below(8)) {
            0 => ['scroll', rng.below(1500), rng.below(500)],
            1 || 2 => ['cursor', 1 + rng.below(lineCount), 1 + rng.below(20)],
            3 || 4 => ['editorScroll', _scrollArguments(rng)],
            _ => switch (scrollCommands[rng.below(scrollCommands.length)].id) {
              'editorScroll' => ['editorScroll', _scrollArguments(rng)],
              'revealLine' => ['revealLine', _revealArguments(rng, lineCount)],
              final id => [id, <String, Object?>{}],
            },
          },
      ],
    };
  }

  static const _directions = ['up', 'down', 'up', 'down', 'left', 'right', ''];
  static const _units = [
    ...['line', 'line', 'line', 'wrappedLine', 'page', 'halfPage', 'editor'],
    ...['column', 'column', 'something'],
  ];

  static Map<String, Object?> _scrollArguments(Rng rng) => {
    'to': _directions[rng.below(_directions.length)],
    if (rng.below(5) > 0) 'by': _units[rng.below(_units.length)],
    if (rng.below(3) > 0) 'value': (rng.below(40) - 8) / 4,
    if (rng.below(2) == 0) 'revealCursor': rng.below(4) > 0,
    if (rng.below(2) == 0) 'select': rng.below(3) > 0,
  };

  static Map<String, Object?> _revealArguments(Rng rng, int lineCount) {
    final lineNumber = rng.below(lineCount + 6) - 3;
    return {
      'lineNumber': switch (rng.below(3)) {
        0 => '$lineNumber',
        1 => ' $lineNumber px',
        _ => lineNumber,
      },
      if (rng.below(4) > 0)
        'at': const ['top', 'center', 'bottom', 'nearTop'][rng.below(4)],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(const LanguageConfiguration());
    final model = createModel(input['text']! as String, configurations);
    final ViewContext(:viewModel) = createViewContext(
      model,
      input['settings']! as Map<String, Object?>,
      configurations,
      height: (input['height']! as int).toDouble(),
    );
    final log = _Log();
    viewModel
      ..setHiddenAreas([
        for (final fold in input['folds']! as List<Object?>)
          if (fold case [final int from, final int to]) Range(from, 1, to, 1),
      ])
      ..changeWhitespace((accessor) {
        for (final zone in input['zones']! as List<Object?>) {
          if (zone case [final int line, final int height]) {
            accessor.insertWhitespace(
              line,
              ordinal: 0,
              height: height,
              minWidth: 0,
            );
          }
        }
      })
      ..viewLayout.maxLineWidth = (input['maxLineWidth']! as int).toDouble()
      ..addViewEventHandler(log);
    final registry = EditorCommandRegistry(scrollCommands);
    final editor = _Editor(viewModel);
    try {
      return [
        for (final step in input['steps']! as List<Object?>)
          _run(registry, editor, log, step! as List<Object?>),
      ];
    } finally {
      viewModel.dispose();
      log.dispose();
      model.dispose();
    }
  }

  static Object? _run(
    EditorCommandRegistry registry,
    _Editor editor,
    _Log log,
    List<Object?> step,
  ) {
    final viewModel = editor.viewModel;
    final layout = viewModel.viewLayout;
    log.entries = [];
    switch (step) {
      case ['scroll', final int top, final int left]:
        layout.setScrollPosition(
          .immediate,
          scrollTop: top.toDouble(),
          scrollLeft: left.toDouble(),
        );
      case ['cursor', final int line, final int column]:
        viewModel.setCursorStates(
          'test',
          .notSet,
          PartialModelCursorState.fromSelections([
            Selection(line, column, line, column),
            const Selection(1, 1, 1, 1),
          ]),
        );
      case [final String id, final Map<String, Object?> arguments]:
        registry.execute(id, editor, arguments, 'test');
      default:
        throw ArgumentError.value(step);
    }
    return [
      layout.currentScrollTop,
      layout.currentScrollLeft,
      log.entries,
      [
        for (final state in viewModel.cursorStates)
          [describeState(state.modelState), describeState(state.viewState)],
      ],
    ];
  }
}

class _Editor(@override final ViewModel viewModel) implements ICommandEditor {
  @override
  void announce(String message) {}
  @override
  void pushUndoStop() {}
  @override
  void executeCommands(String source, List<ICommand?> commands) {}
  @override
  void executeEdits(
    String source,
    List<SingleEditOperation> edits, [
    List<Selection>? selections,
  ]) => throw UnimplementedError();

  @override
  LanguageFeatures get languageFeatures => throw UnimplementedError();

  @override
  Object? getSetting(String name) => null;

  @override
  Future<void> useClipboard(ClipboardAction action) =>
      throw UnimplementedError();

  @override
  IQuickInputService? get quickInput => null;

  @override
  T? getContribution<T extends IDisposable>(
    EditorContribution<T> contribution,
  ) => null;
}

class _Log() extends ViewEventHandler {
  List<Object?> entries = [];

  @override
  void handleEvents(List<ViewEvent> events) {
    for (final event in events) {
      switch (event) {
        case ViewCursorStateChangedEvent(:final modelSelections, :final reason):
          entries.add([
            'cursors',
            [
              for (final selection in modelSelections)
                describeSelection(selection),
            ],
            reason.index,
          ]);
        case ViewRevealRangeRequestEvent():
          entries.add([
            'reveal',
            event.source,
            event.isMinimal,
            '${event.range}',
            event.verticalType.index,
            event.revealsHorizontally,
            event.scrollType.index,
          ]);
        default:
      }
    }
  }
}
