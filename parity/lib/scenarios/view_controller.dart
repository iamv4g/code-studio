import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/view/view_controller.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/null_tokenize.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'cursors.dart';

/// Covers `viewController.ts`: clicks and drags one after the other, with each
/// key and button and with the options that decide what they do, in a text whose
/// lines wrap.
///
/// Both sides run as on Linux; the test of the unit has macOS.
class ViewControllerScenario extends Scenario {
  const ViewControllerScenario();

  @override
  String get name => 'viewController';

  static const _texts = [
    ...['foo', 'ba ', 'x', ' ', '\t', '  ', 'ế', '漢', '😀', 'ש', '.', '-'],
    ...['(', ')', '{', '}', '()', '(a b)', '{ (c) }', '"', "'", '`'],
    ...['"a b"', "'c'", '`d (e)`', '""', '"א ב"', '\n', '\n', '\n', '\n\n'],
    ...['{\n}', '(\n)'],
  ];

  @override
  Object? generate(Rng rng) {
    bool one(int share) => rng.below(share) == 0;
    final text = [
      for (var i = 1 + rng.below(24); i > 0; i--)
        _texts[rng.below(_texts.length)],
    ].join();
    var place = (0, 1);
    Object click() {
      // Often at the same place, as the clicks of a double click are.
      if (!one(3)) place = (rng.below(12), 1 + rng.below(18));
      final (line, column) = place;
      return {
        'position': [line, column],
        'mouseColumn': one(2) ? column : 1 + rng.below(24),
        'reveals': !one(4),
        'startedOnLineNumbers': one(8),
        'inSelectionMode': one(3),
        'mouseDownCount': const [1, 1, 1, 2, 2, 2, 3, 4, 5][rng.below(9)],
        'altKey': one(4),
        'ctrlKey': one(5),
        'metaKey': one(8),
        'shiftKey': one(5),
        'middleButton': one(8),
        'onInjectedText': one(12),
      };
    }

    return {
      'text': text,
      'settings': {
        if (one(2)) ...{
          'wordWrap': 'wordWrapColumn',
          'wordWrapColumn': 3 + rng.below(9),
          'wrappingIndent': const ['none', 'same', 'indent'][rng.below(3)],
        },
        if (one(3)) 'multiCursorModifier': 'ctrlCmd',
        if (one(5)) 'columnSelection': true,
        if (one(5)) 'doubleClickSelectsBlock': false,
        if (one(5)) 'scrollOnMiddleClick': true,
        if (one(2)) 'selectionClipboard': false,
      },
      'steps': [
        for (var i = 1 + rng.below(10); i > 0; i--)
          one(12) ? [for (var j = 0; j < 4; j++) 1 + rng.below(9)] : click(),
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final registration = tokenizationRegistry.register(
      'plaintext',
      const _QuoteTokenizer(),
    );
    final configurations = Configurations(
      const LanguageConfiguration(
        brackets: [(open: '{', close: '}'), (open: '(', close: ')')],
      ),
    );
    final model = createModel(input['text']! as String, configurations);
    final ViewContext(:viewModel) = createViewContext(
      model,
      input['settings']! as Map<String, Object?>,
      configurations,
    );
    final log = _Log();
    viewModel.addViewEventHandler(log);
    final listener = viewModel.onEvent.listen((event) {
      if (event case CursorStateChangedEvent(:final source)) {
        log.entries.add(['source', source]);
      }
    });
    final controller = ViewController(_Editor(viewModel));
    try {
      return [
        for (final step in input['steps']! as List<Object?>)
          _run(controller, viewModel, log, step),
      ];
    } finally {
      listener.dispose();
      viewModel.dispose();
      log.dispose();
      model.dispose();
      registration.dispose();
    }
  }

  static Object? _run(
    ViewController controller,
    ViewModel viewModel,
    _Log log,
    Object? step,
  ) {
    log.entries = [];
    switch (step) {
      case [
        final int startLine,
        final int startColumn,
        final int line,
        final int column,
      ]:
        controller.setSelection(
          Selection(startLine, startColumn, line, column),
        );
      case {
        'position': [final int line, final int column],
        'mouseColumn': final int mouseColumn,
        'mouseDownCount': final int mouseDownCount,
      }:
        bool flag(String name) => step[name]! as bool;
        controller.dispatchMouse(
          MouseDispatchData(
            position: Position(1 + line % viewModel.lineCount, column),
            mouseColumn: mouseColumn,
            reveals: flag('reveals'),
            startedOnLineNumbers: flag('startedOnLineNumbers'),
            inSelectionMode: flag('inSelectionMode'),
            mouseDownCount: mouseDownCount,
            altKey: flag('altKey'),
            ctrlKey: flag('ctrlKey'),
            metaKey: flag('metaKey'),
            shiftKey: flag('shiftKey'),
            middleButton: flag('middleButton'),
            onInjectedText: flag('onInjectedText'),
          ),
        );
      default:
        throw ArgumentError.value(step);
    }
    final columns = viewModel.cursorColumnSelectData;
    return [
      log.entries,
      [
        for (final state in viewModel.cursorStates)
          [describeState(state.modelState), describeState(state.viewState)],
      ],
      viewModel.lastAddedCursorIndex,
      [
        columns.isReal,
        columns.fromViewLineNumber,
        columns.fromViewVisualColumn,
        columns.toViewLineNumber,
        columns.toViewVisualColumn,
      ],
    ];
  }
}

/// A text between two of the same quotes is a string, with the quotes.
class const _QuoteTokenizer() implements ITokenizationSupport {
  static final _strings = RegExp(r'''(["'`]).*?(\1|$)''');

  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

  @override
  IBackgroundTokenizer? createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) => null;

  @override
  IState getInitialState() => kNullState;

  @override
  TokenizationResult tokenize(
    String line,
    IState state, {
    required bool hasEol,
  }) => throw UnimplementedError();

  @override
  EncodedTokenizationResult tokenizeEncoded(
    String line,
    IState state, {
    required bool hasEol,
  }) => EncodedTokenizationResult(
    Uint32List.fromList([
      ...[0, 0],
      for (final match in _strings.allMatches(line)) ...[
        match.start,
        StandardTokenType.string.index << kTokenTypeOffset,
        ...[match.end, 0],
      ],
    ]),
    const [],
    state,
  );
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
        case ViewRevealEvent():
          entries.add([
            'reveal',
            event.source,
            event.isMinimal,
            event.revealsHorizontally,
            event.verticalType.index,
          ]);
        default:
      }
    }
  }
}
