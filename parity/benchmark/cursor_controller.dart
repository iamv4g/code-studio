import 'package:code_studio_parity/cursor_setup.dart';
import 'package:code_studio_parity/scenarios/indentation.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/cursor/cursor.dart';
import 'package:donaco/src/editor/common/cursor/cursor_delete_operations.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/editor_common.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:donaco/src/editor/common/view_model_event_dispatcher.dart';

import 'measure.dart';

/// The same work as in `cursor_controller.ts`: whole keys through the
/// controller of the cursors, with its events, the closing characters it
/// follows, and the steps to undo.
void main() {
  tokenizationRegistry.register(
    TwoLanguages.names.first,
    const TwoLanguagesTokenizer(),
  );
  for (final lines in [100, 100000]) {
    final configurations = TwoLanguages([
      indentationLanguages[0],
      indentationLanguages[1],
    ]);
    final model = createModel(
      [
        for (var i = 0; i < lines; i += 5) ...[
          'function f$i(a, b) {',
          '    if (a > $i) {',
          '        const value$i = compute(${i * 7919 % 10007}, "text");',
          '    }',
          '}',
        ],
      ].join('\n'),
      configurations,
      languages: TwoLanguages.names,
    );
    model.tokenization.forceTokenization(model.lineCount);
    final editor = _Editor(
      model,
      CursorConfiguration(
        TwoLanguages.names.first,
        model.options,
        computeOptions(const {}),
        configurations,
      ),
    );

    for (final count in [1, if (lines > 5000) 1000]) {
      final first = lines ~/ 10 * 5 - count ~/ 2 * 5 + 3;
      final start = [
        for (var line = first; line < first + count * 5; line += 5)
          Selection.fromPositions(Position(line, model.getLineMaxColumn(line))),
      ];

      /// Runs [keys] from [start] and takes all back.
      void row(String name, int keys, void Function() run) =>
          measure('$lines lines, $count cursors: $name', keys * count, (_) {
            editor.select(start);
            run();
            while (model.canUndo) {
              model.undo();
            }
          });

      row('type a letter', 20, () {
        for (final letter in 'abcdefghijklmnopqrst'.split('')) {
          editor.type(letter);
        }
      });
      row('type a pair', 2, () {
        editor
          ..type('(')
          ..type(')');
      });
      row('Enter and a letter', 4, () {
        for (final key in ['\n', 'a', '\n', 'a']) {
          editor.type(key);
        }
      });
      row('delete a character', 20, () {
        for (var i = 0; i < 20; i++) {
          editor.deleteLeft();
        }
      });
    }
    check('$lines lines', model.getValueLength());
    check('$lines lines: events', editor.eventCount > 0 ? 1 : 0);
    editor.cursors.dispose();
    model.dispose();
  }
}

/// As much of a view model as the cursors need, with the text as it is.
class _Editor(final TextModel model, final CursorConfiguration config)
    implements IViewModel {
  final cursors = CursorsController(
    model,
    model,
    IdentityCoordinatesConverter(model),
    config,
  )..hasFocus = true;
  int eventCount = 0;
  ViewModelEventsCollector? _collector;

  this {
    model.registerViewModel(this);
  }

  void _collect(void Function(ViewModelEventsCollector events) callback) {
    if (_collector case final collector?) return callback(collector);
    final collector = _collector = ViewModelEventsCollector();
    callback(collector);
    _collector = null;
    eventCount += collector.viewEvents.length + collector.outgoingEvents.length;
  }

  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {}

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) =>
      _collect((events) => cursors.onModelContentChanged(events, event));

  /// The view shows the lines of the cursors.
  void _show() {
    for (final selection in cursors.selections) {
      model.tokenization.forceTokenization(selection.positionLineNumber);
    }
  }

  void select(List<Selection> selections) => _collect(
    (events) =>
        cursors.setSelections(events, kProgramSource, selections, .explicit),
  );

  void type(String text) {
    _collect((events) => cursors.type(events, text, kKeyboardSource));
    _show();
  }

  void deleteLeft() {
    final (
      :shouldPushStackElementBefore,
      :commands,
    ) = DeleteOperations(config, model).deleteLeft(
      cursors.prevEditOperationType,
      cursors.selections,
      cursors.autoClosedCharacters,
    );
    if (shouldPushStackElementBefore) model.pushStackElement();
    _collect((events) => cursors.executeCommands(events, commands, 'delete'));
    cursors.prevEditOperationType = .deletingLeft;
    _show();
  }
}
