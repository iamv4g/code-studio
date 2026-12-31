import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/commands/replace_command.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/cursor/cursor.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model_event_dispatcher.dart';
import 'package:test/test.dart';

import '../../common/modes/test_language_configuration_service.dart';
import '../../common/test_text_model.dart';
import '../test_code_editor.dart';

/// What `cursor.test.ts` does not cover of the controller. The scenario
/// `cursorController` compares it with upstream.

const _kText = 'one\ntwo\nthree';

const _kPairs = LanguageConfiguration(
  autoClosingPairs: [
    AutoClosingPairConditional(open: '(', close: ')'),
    AutoClosingPairConditional(open: '[', close: ']'),
    AutoClosingPairConditional(open: '"', close: '"'),
  ],
);

Selection _at(int line, int column) => Selection(line, column, line, column);

/// Null for what the cursors do not send.
String? _describeViewEvent(ViewEvent event) => switch (event) {
  ViewCursorStateChangedEvent() => [
    'cursors ${event.selections.join(' ')}',
    if (event.modelSelections.join() != event.selections.join())
      'in the text ${event.modelSelections.join(' ')}',
    event.reason.name,
  ].join(', '),
  ViewRevealEvent() => [
    switch (event) {
      ViewRevealRangeRequestEvent() => 'reveal ${event.range}',
      ViewRevealSelectionsRequestEvent() =>
        'reveal ${event.selections.join(' ')}',
    },
    event.source,
    if (event.isMinimal) 'minimal',
    event.verticalType.name,
    if (event.revealsHorizontally) 'horizontally',
    event.scrollType.name,
  ].join(', '),
  _ => null,
};

String? _describeOutgoingEvent(OutgoingViewModelEvent event) => switch (event) {
  CursorStateChangedEvent() => [
    'changed ${event.oldSelections?.join(' ')} to ${event.selections.join(' ')}',
    'version ${event.oldModelVersionId} to ${event.modelVersionId}',
    event.source,
    event.reason.name,
    if (event.reachedMaxCursorCount) 'too many',
  ].join(', '),
  ReadOnlyEditAttemptEvent() => 'read-only',
  _ => null,
};

/// What the view and others are told during [callback], the view first.
List<String> _eventsOf(TestCodeEditor editor, void Function() callback) {
  final viewModel = editor.viewModel;
  final outgoing = <String>[];
  viewModel.viewEvents.clear();
  final listener = viewModel.onEvent.listen(
    (event) => outgoing.addAll([?_describeOutgoingEvent(event)]),
  );
  callback();
  listener.dispose();
  return [
    for (final event in viewModel.viewEvents) ?_describeViewEvent(event),
    ...outgoing,
  ];
}

/// The errors that go to the application until the test ends.
List<Object> _collectErrors() {
  final errors = <Object>[];
  final previous = errorHandler.unexpectedErrorHandler;
  errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
  addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
  return errors;
}

/// Inserts its text, and then fails.
class const _FailingCommand() implements ICommand {
  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) =>
      builder.addEditOperation(const Range(1, 1, 1, 1), 'x');

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => throw StateError('failing');
}

void main() {
  group('events', () {
    test('a move', () {
      withTestCodeEditor(_kText, (editor) {
        expect(_eventsOf(editor, () => editor.selections = [_at(2, 1)]), [
          'cursors [2,1 -> 2,1], notSet',
          'changed [1,1 -> 1,1] to [2,1 -> 2,1], version 1 to 1, api, notSet',
        ]);
        expect(
          _eventsOf(editor, () => editor.selections = [_at(2, 1)]),
          isEmpty,
        );
      });
    });

    test('another number of cursors', () {
      withTestCodeEditor(_kText, (editor) {
        expect(
          _eventsOf(editor, () => editor.selections = [_at(1, 1), _at(2, 1)]),
          [
            'cursors [1,1 -> 1,1] [2,1 -> 2,1], notSet',
            'changed [1,1 -> 1,1] to [1,1 -> 1,1] [2,1 -> 2,1], '
                'version 1 to 1, api, notSet',
          ],
        );
        expect(
          _eventsOf(editor, () => editor.selections = [_at(1, 1)]).last,
          startsWith('changed [1,1 -> 1,1] [2,1 -> 2,1] to [1,1 -> 1,1], '),
        );
      });
    });

    test('more cursors than the option allows', () {
      withTestCodeEditor(_kText, options: EditorOptions(multiCursorLimit: 2), (
        editor,
      ) {
        expect(
          _eventsOf(
            editor,
            () => editor.selections = [_at(1, 1), _at(2, 1)],
          ).last,
          endsWith(', notSet'),
        );
        expect(
          _eventsOf(
            editor,
            () => editor.selections = [_at(1, 2), _at(2, 2), _at(3, 2)],
          ).last,
          endsWith(', notSet, too many'),
        );
        expect(editor.selections, [_at(1, 2), _at(2, 2)]);
      });
    });

    test('typing', () {
      withTestCodeEditor(_kText, (editor) {
        expect(
          _eventsOf(editor, () => editor.viewModel.type('x', 'keyboard')),
          [
            'cursors [1,2 -> 1,2], notSet',
            'reveal [1,2 -> 1,2], keyboard, simple, horizontally, smooth',
            'changed [1,1 -> 1,1] to [1,2 -> 1,2], '
                'version 1 to 2, keyboard, notSet',
          ],
        );
      });
    });

    test('typing with several cursors shows all', () {
      withTestCodeEditor(_kText, (editor) {
        editor.selections = [_at(2, 1), _at(1, 1)];
        expect(
          _eventsOf(editor, () => editor.viewModel.type('x', 'api'))[1],
          'reveal [2,2 -> 2,2] [1,2 -> 1,2], api, simple, horizontally, smooth',
        );
      });
    });

    test('an edit that leaves the cursors where they are', () {
      // The view has to know, as the text around them is another one.
      withTestCodeEditor(_kText, (editor) {
        expect(
          _eventsOf(
            editor,
            () => editor.viewModel.executeCommands([
              const ReplaceCommandWithoutChangingPosition(
                Range(1, 1, 1, 1),
                'x',
              ),
            ]),
          ),
          [
            'cursors [1,1 -> 1,1], notSet',
            'reveal [1,1 -> 1,1], api, simple, horizontally, smooth',
          ],
        );
      });
    });

    test('pasting and cutting', () {
      withTestCodeEditor(_kText, (editor) {
        expect(_eventsOf(editor, () => editor.viewModel.paste('x')), [
          'cursors [1,2 -> 1,2], paste',
          'reveal [1,2 -> 1,2], keyboard, simple, horizontally, smooth',
          'changed [1,1 -> 1,1] to [1,2 -> 1,2], '
              'version 1 to 2, keyboard, paste',
        ]);
        editor.selection = const Selection(1, 1, 1, 2);
        expect(
          _eventsOf(editor, () => editor.viewModel.cut('api')).last,
          'changed [1,1 -> 1,2] to [1,1 -> 1,1], '
          'version 2 to 3, api, notSet',
        );
        expect(editor.value, _kText);
      });
    });

    test('undo and redo', () {
      withTestCodeEditor(_kText, (editor) {
        editor
          ..selection = _at(2, 2)
          ..viewModel.type('x')
          ..selection = _at(1, 1);
        expect(_eventsOf(editor, editor.model.undo), [
          'cursors [2,2 -> 2,2], undo',
          'reveal [2,2 -> 2,2], modelChange, simple, horizontally, smooth',
          'changed [1,1 -> 1,1] to [2,2 -> 2,2], '
              'version 3 to 3, modelChange, undo',
        ]);
        expect(
          _eventsOf(editor, editor.model.redo).last,
          'changed [2,2 -> 2,2] to [2,3 -> 2,3], '
          'version 4 to 4, modelChange, redo',
        );
      });
    });

    test('a new text', () {
      withTestCodeEditor(_kText, (editor) {
        editor.selections = [_at(2, 1), _at(3, 1)];
        expect(_eventsOf(editor, () => editor.model.setValue('new')), [
          'cursors [1,1 -> 1,1], contentFlush',
          'changed null to [1,1 -> 1,1], version 0 to 2, model, contentFlush',
        ]);
      });
    });

    test('an edit from outside moves the cursors without scrolling', () {
      withTestCodeEditor(_kText, (editor) {
        editor.selection = _at(1, 3);
        expect(
          _eventsOf(
            editor,
            () => editor.model.applyEdits([
              const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x\n'),
            ]),
          ),
          [
            'cursors [2,3 -> 2,3], recoverFromMarkers',
            'changed [1,3 -> 1,3] to [2,3 -> 2,3], '
                'version 2 to 2, modelChange, recoverFromMarkers',
          ],
        );
      });
    });

    test('selections from before the editor was closed', () {
      withTestCodeEditor(_kText, (editor) {
        expect(
          _eventsOf(
            editor,
            () => editor.viewModel.restoreSelections([_at(3, 1), _at(9, 9)]),
          ),
          [
            'cursors [3,1 -> 3,1] [3,6 -> 3,6], notSet',
            'reveal [3,1 -> 3,1] [3,6 -> 3,6], restoreState, simple, '
                'horizontally, immediate',
            'changed [1,1 -> 1,1] to [3,1 -> 3,1] [3,6 -> 3,6], '
                'version 1 to 1, restoreState, notSet',
          ],
        );
      });
    });

    test('revealPrimary shows its whole selection', () {
      withTestCodeEditor(_kText, (editor) {
        editor.selections = [const Selection(2, 1, 2, 3), _at(3, 1)];
        final events = ViewModelEventsCollector();
        editor.viewModel.cursors
          ..revealPrimary(events, 'api')
          ..revealPrimary(
            events,
            'api',
            isMinimal: true,
            verticalType: .center,
            revealsHorizontally: false,
            scrollType: .immediate,
          )
          ..revealAll(
            events,
            'api',
            isMinimal: true,
            verticalType: .top,
            revealsHorizontally: false,
            scrollType: .immediate,
          );
        editor.selection = _at(2, 2);
        editor.viewModel.cursors.revealAll(
          events,
          'api',
          isMinimal: true,
          verticalType: .top,
          revealsHorizontally: false,
          scrollType: .immediate,
        );
        expect(events.viewEvents.map(_describeViewEvent), [
          'reveal [2,1 -> 2,3], api, simple, horizontally, smooth',
          'reveal [2,1 -> 2,3], api, minimal, center, immediate',
          'reveal [2,1 -> 2,3] [3,1 -> 3,1], api, minimal, top, immediate',
          'reveal [2,2 -> 2,2], api, minimal, top, immediate',
        ]);
      });
    });
  });

  test('new lines in the view change nothing while the cursors stay', () {
    withTestCodeEditor(_kText, (editor) {
      const selections = [Selection(2, 1, 2, 1), Selection(3, 1, 3, 2)];
      editor.selections = selections;
      final events = ViewModelEventsCollector();
      editor.viewModel.cursors.onLineMappingChanged(events);
      expect(events.viewEvents, isEmpty);
      expect(events.outgoingEvents, isEmpty);
      expect(editor.selections, selections);
    });
  });

  test('injected text leaves the cursors in the text where they are', () {
    withTestCodeEditor(_kText, (editor) {
      editor.selection = _at(1, 2);
      expect(
        _eventsOf(
          editor,
          () => editor.model.deltaDecorations(const [], [
            ModelDeltaDecoration(
              range: const Range(1, 1, 1, 1),
              options: ModelDecorationOptions(
                description: 'test',
                showIfCollapsed: true,
                after: const InjectedTextOptions(content: 'injected'),
              ),
            ),
          ]),
        ),
        ['cursors [1,10 -> 1,10], in the text [1,2 -> 1,2], notSet'],
      );
      expect(editor.selection, _at(1, 2));
      // The cursors still follow the text.
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x'),
      ]);
      expect(editor.selection, _at(1, 3));
    });
  });

  test('undo moves the cursors only in the editor with the focus', () {
    withTestCodeEditor(_kText, (editor) {
      editor
        ..selection = _at(2, 2)
        ..viewModel.type('x')
        ..selection = _at(1, 1)
        ..viewModel.cursors.hasFocus = false
        ..model.undo();
      expect(editor.value, _kText);
      expect(editor.selection, _at(1, 1));
    });
  });

  group('a step whose changes cancel each other out', () {
    /// Composes an accent over the selected `é`, and then the same letter.
    void compose(TestCodeEditor editor) => editor
      ..selection = const Selection(1, 3, 1, 4)
      ..viewModel.startComposition()
      ..viewModel.type('´')
      ..viewModel.compositionType(
        'é',
        replacePrevCharCount: 1,
        replaceNextCharCount: 0,
        positionDelta: 0,
      )
      ..viewModel.endComposition();

    test('brings the cursors back, and only those', () {
      withTestCodeEditor('abé d', (editor) {
        compose(editor);
        final TestCodeEditor(:model, :viewModel) = editor;
        final versionId = model.versionId;
        final alternativeVersionId = model.alternativeVersionId;
        var changes = 0;
        final listeners = [
          model.onDidChangeContent.listen((_) => changes++),
          model.onDidChangeDecorations.listen((_) => changes++),
          model.onDidChangeTokens.listen((_) => changes++),
          viewModel.onEvent.listen((event) {
            if (event is OutgoingModelContentChangedEvent) changes++;
          }),
        ];
        expect(_eventsOf(editor, model.undo), [
          'cursors [1,3 -> 1,4], undo',
          'reveal [1,4 -> 1,4], modelChange, simple, horizontally, smooth',
          'changed [1,4 -> 1,4] to [1,3 -> 1,4], '
              'version $versionId to $versionId, modelChange, undo',
        ]);
        final undone = model.alternativeVersionId;
        expect(undone, lessThan(alternativeVersionId));
        expect(_eventsOf(editor, model.redo), [
          'cursors [1,4 -> 1,4], redo',
          'reveal [1,4 -> 1,4], modelChange, simple, horizontally, smooth',
          'changed [1,3 -> 1,4] to [1,4 -> 1,4], '
              'version $versionId to $versionId, modelChange, redo',
        ]);
        expect(model.alternativeVersionId, alternativeVersionId);
        model.undo();
        expect(editor.selection, const Selection(1, 3, 1, 4));
        expect(model.versionId, versionId);
        expect(editor.value, 'abé d');
        expect(changes, 0);
        for (final it in listeners) {
          it.dispose();
        }
      });
    });

    test('ends the typing', () {
      withTestCodeEditor('abé d', (editor) {
        compose(editor);
        final cursors = editor.viewModel.cursors
          ..prevEditOperationType = .typingOther;
        editor.model.undo();
        expect(cursors.prevEditOperationType, EditOperationType.other);
      });
    });

    test('leaves the cursors of an editor without the focus', () {
      withTestCodeEditor('abé d', (editor) {
        compose(editor);
        final cursors = editor.viewModel.cursors
          ..hasFocus = false
          ..prevEditOperationType = .typingOther;
        expect(_eventsOf(editor, editor.model.undo), isEmpty);
        expect(editor.selection, _at(1, 4));
        expect(cursors.prevEditOperationType, EditOperationType.typingOther);
      });
    });

    test('moves only the cursors of one of two editors', () {
      withTestCodeEditor('abé d', (editor) {
        final second = TestCodeEditor(editor.model, editor.configurations)
          ..selection = _at(1, 2);
        second.viewModel.cursors.hasFocus = false;
        compose(editor);
        expect(_eventsOf(second, editor.model.undo), isEmpty);
        expect(editor.selection, const Selection(1, 3, 1, 4));
        expect(second.selection, _at(1, 2));
        second.dispose();
      });
    });

    test('leaves the cursors while the editor is still in its own change', () {
      withTestCodeEditor('abé d', (editor) {
        final TestCodeEditor(:model, :viewModel) = editor;
        editor.selection = const Selection(1, 3, 1, 4);
        viewModel
          ..startComposition()
          ..type('´');
        var isUndone = false;
        final listener = model.onDidChangeContent.listen((_) {
          if (!isUndone) {
            isUndone = true;
            model.undo();
          }
        });
        final events = _eventsOf(
          editor,
          () => viewModel.compositionType(
            'é',
            replacePrevCharCount: 1,
            replaceNextCharCount: 0,
            positionDelta: 0,
          ),
        );
        expect(isUndone, isTrue);
        expect(events.where((it) => it.endsWith('undo')), isEmpty);
        expect(editor.selection, _at(1, 4));
        listener.dispose();
      });
    });
  });

  test('a controller has no focus at first', () {
    withTestCodeEditor(_kText, (editor) {
      final cursors = CursorsController(
        editor.model,
        editor.model,
        editor.viewModel.coordinatesConverter,
        editor.viewModel.cursorConfig,
      );
      expect(cursors.hasFocus, false);
      expect(cursors.prevEditOperationType, EditOperationType.other);
      cursors.dispose();
    });
  });

  test('an edit from outside ends the typing of the user', () {
    withTestCodeEditor(_kText, (editor) {
      editor.viewModel.type('x', 'keyboard');
      expect(
        editor.viewModel.prevEditOperationType,
        EditOperationType.typingOther,
      );
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(3, 1, 3, 1), text: 'x'),
      ]);
      expect(editor.viewModel.prevEditOperationType, EditOperationType.other);
    });
  });

  group('a text that is read-only', () {
    test('no edit changes it, and each one is told', () {
      const command = ReplaceCommand(Range(1, 1, 1, 1), 'x');
      const edit = SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x');
      withTestCodeEditor(_kText, options: EditorOptions(readOnly: true), (
        editor,
      ) {
        final viewModel = editor.viewModel;
        for (final callback in <void Function()>[
          () => viewModel.type('x', 'keyboard'),
          () => viewModel.type('x'),
          () => viewModel.paste('x'),
          () => viewModel.cut(),
          viewModel.startComposition,
          () => viewModel.compositionType('x'),
          viewModel.endComposition,
          () => viewModel.executeCommand(command),
          () => viewModel.executeCommands([command]),
          () => viewModel.executeEdits('test', [edit], (_) => null),
        ]) {
          expect(_eventsOf(editor, callback), ['read-only']);
        }
        expect(editor.value, _kText);
      });
    });

    test('the controller does not change it either', () {
      withTestCodeEditor(_kText, options: EditorOptions(readOnly: true), (
        editor,
      ) {
        final events = ViewModelEventsCollector();
        editor.viewModel.cursors
          ..type(events, 'x', 'keyboard')
          ..paste(
            events,
            'x',
            'keyboard',
            pasteOnNewLine: false,
            multicursorText: null,
            isBlock: false,
          )
          ..cut(events, 'keyboard');
        expect(editor.value, _kText);
        expect(events.viewEvents, isEmpty);
      });
    });
  });

  group('after an error', () {
    test('of a command the cursors still follow the text', () {
      final errors = _collectErrors();
      withTestCodeEditor(_kText, (editor) {
        editor.selection = _at(2, 2);
        editor.viewModel.executeCommands([const _FailingCommand()]);
        expect(errors, [isA<StateError>()]);
        editor
          ..selection = _at(2, 2)
          ..model.applyEdits([
            const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'yy'),
          ]);
        expect(editor.selection, _at(2, 4));
      });
    });

    test('of who computes the selections the cursors still follow it', () {
      final errors = _collectErrors();
      withTestCodeEditor(_kText, (editor) {
        editor
          ..selection = _at(2, 2)
          ..viewModel.executeEdits('test', [
            const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'x'),
          ], (_) => throw StateError('failing'));
        expect(errors, [isA<StateError>()]);
        expect(editor.selection, _at(2, 3));
        editor.model.applyEdits([
          const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'yy'),
        ]);
        expect(editor.selection, _at(2, 5));
      });
    });
  });

  group('commands', () {
    test('a cursor inside a selection does not stop it from being cut', () {
      withTestCodeEditor(
        'one\ntwo\nthree\nfour',
        options: EditorOptions(multiCursorMergeOverlapping: false),
        (editor) {
          editor
            ..selections = const [Selection(3, 2, 1, 2), Selection(2, 2, 2, 2)]
            // This merges them only with their next change.
            ..configuration.rawOptions = EditorOptions();
          expect(editor.selections, hasLength(2));
          editor.viewModel.cut();
          expect(editor.value, 'ohree\nfour');
          expect(editor.selections, [_at(1, 2)]);
        },
      );
    });

    group(
      'without emptySelectionClipboard cut leaves a cursor in its place',
      () {
        for (final (name, selections, expected, after) in [
          (
            'in another line',
            const [Selection(3, 2, 3, 2), Selection(1, 1, 1, 3)],
            'e\ntwo\nthree',
            [_at(3, 2), _at(1, 1)],
          ),
          (
            'also when lines above it go away',
            const [Selection(3, 3, 3, 3), Selection(1, 1, 2, 1)],
            'two\nthree',
            [_at(2, 3), _at(1, 1)],
          ),
          (
            'behind a selection in its line',
            const [Selection(1, 4, 1, 4), Selection(1, 1, 1, 3)],
            'e\ntwo\nthree',
            [_at(1, 2), _at(1, 1)],
          ),
          (
            'with two selections that touch',
            const [
              Selection(3, 2, 3, 2),
              Selection(1, 2, 1, 3),
              Selection(1, 1, 1, 2),
            ],
            'e\ntwo\nthree',
            [_at(3, 2), _at(1, 1)],
          ),
        ]) {
          for (final (order, isReversed) in [
            ('', false),
            (', reversed', true),
          ]) {
            test('$name$order', () {
              withTestCodeEditor(
                _kText,
                options: EditorOptions(emptySelectionClipboard: false),
                (editor) {
                  final before = isReversed
                      ? selections.reversed.toList()
                      : selections;
                  editor
                    ..viewModel.hasFocus = true
                    ..selections = before
                    ..viewModel.cut();
                  expect(editor.value, expected);
                  expect(editor.selections, unorderedEquals(after));
                  editor.model.undo();
                  expect(editor.value, _kText);
                  expect(editor.selections, before);
                  editor.model.redo();
                  expect(editor.value, expected);
                  expect(editor.selections, unorderedEquals(after));
                },
              );
            });
          }
        }
      },
    );

    test('executeCommand leaves only the primary cursor', () {
      withTestCodeEditor(_kText, (editor) {
        editor
          ..selections = [_at(2, 1), _at(1, 1)]
          ..viewModel.executeCommand(
            const ReplaceCommand(Range(2, 1, 2, 4), '2'),
          );
        expect(editor.value, 'one\n2\nthree');
        expect(editor.selections, [_at(2, 2)]);
      });
    });

    test('a cursor without a command stays', () {
      withTestCodeEditor(_kText, (editor) {
        editor
          ..selections = [_at(1, 2), _at(2, 2)]
          ..viewModel.executeCommands([
            null,
            const ReplaceCommand(Range(2, 1, 2, 1), 'x'),
          ]);
        expect(editor.value, 'one\nxtwo\nthree');
        expect(editor.selections, [_at(1, 2), _at(2, 2)]);
      });
    });

    test('redo does not bring back a cursor whose command overlapped', () {
      withTestCodeEditor(
        'abcd',
        options: EditorOptions(multiCursorMergeOverlapping: false),
        (editor) {
          const before = [Selection(1, 1, 1, 3), Selection(1, 2, 1, 4)];
          editor
            ..selections = before
            ..viewModel.executeCommands([
              for (final range in before) ReplaceCommand(range, 'x'),
            ]);
          expect(editor.value, 'xcd');
          expect(editor.selections, [_at(1, 2)]);
          editor.model.undo();
          expect(editor.selections, before);
          editor.model.redo();
          expect(editor.selections, [_at(1, 2)]);
        },
      );
    });

    test('they are part of the step to undo that is open', () {
      withTestCodeEditor(_kText, (editor) {
        const command = ReplaceCommand(Range(1, 1, 1, 1), 'x');
        editor.viewModel
          ..executeCommands([command])
          ..executeCommands([command]);
        expect(editor.value, 'xx$_kText');
        editor.model.undo();
        expect(editor.value, _kText);
      });
    });
  });

  group('executeEdits', () {
    /// The closing characters that the editor knows after [text] was inserted
    /// at the start.
    List<Range> closedAfter(String source, List<String> texts) {
      late List<Range> closed;
      withTestCodeEditor('\n', configuration: _kPairs, (editor) {
        editor
          ..selections = [for (var i = 1; i <= texts.length; i++) _at(i, 1)]
          ..executeEdits(
            source,
            [
              for (final (i, text) in texts.indexed)
                SingleEditOperation(
                  range: Range(i + 1, 1, i + 1, 1),
                  text: text,
                ),
            ],
            [
              for (final (i, text) in texts.indexed)
                _at(i + 1, 1 + text.lastIndexOf(RegExp('[)\\]"]'))),
            ],
          );
        closed = editor.viewModel.cursorAutoClosedCharacters;
      });
      return closed;
    }

    test('knows the last pair of a suggestion and of a snippet', () {
      for (final source in ['suggest', 'snippet']) {
        expect(closedAfter(source, ['foo()']), const [Range(1, 5, 1, 6)]);
        expect(closedAfter(source, ['(a)[b] c']), const [Range(1, 6, 1, 7)]);
        expect(closedAfter(source, ['()']), const [Range(1, 2, 1, 3)]);
        expect(closedAfter(source, ['f()', '[]']), const [
          Range(1, 3, 1, 4),
          Range(2, 2, 2, 3),
        ]);
      }
    });

    test('goes where it is told, also if a listener edits the text', () {
      withTestCodeEditor(_kText, (editor) {
        final model = editor.model;
        var isFirst = true;
        final listener = model.onDidChangeContent.listen((_) {
          if (!isFirst) return;
          isFirst = false;
          model.applyEdits(const [
            SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n'),
          ]);
        });
        addTearDown(listener.dispose);
        // The cursors follow the first edit, but not that of the listener.
        expect(
          _eventsOf(
            editor,
            () => editor.executeEdits(
              'api',
              const [
                SingleEditOperation(range: Range(1, 1, 1, 1), text: 'xyz'),
              ],
              [_at(1, 1)],
            ),
          ),
          [
            'cursors [1,4 -> 1,4], recoverFromMarkers',
            'cursors [1,1 -> 1,1], notSet',
            // Both changes in one
            'changed [1,1 -> 1,1] to [1,1 -> 1,1], version 2 to 3, '
                'api, notSet',
          ],
        );
        expect(editor.value, '\nxyz$_kText');
      });
    });

    test('knows no pair otherwise', () {
      expect(closedAfter('api', ['foo()']), isEmpty);
      // No closing character, one that the language does not know, no opening
      // one, several lines, and one text without a pair
      expect(closedAfter('suggest', ['foo(']), isEmpty);
      expect(closedAfter('suggest', ['foo{}']), isEmpty);
      expect(closedAfter('suggest', ['foo)']), isEmpty);
      expect(closedAfter('suggest', ['\n()']), isEmpty);
      expect(closedAfter('suggest', ['f()', 'g']), isEmpty);
      expect(closedAfter('suggest', [')']), isEmpty);
      expect(closedAfter('suggest', [')(']), isEmpty);
    });

    test('types over the closing character of a suggestion', () {
      withTestCodeEditor('', configuration: _kPairs, (editor) {
        editor
          ..executeEdits(
            'suggest',
            [
              const SingleEditOperation(
                range: Range(1, 1, 1, 1),
                text: 'foo()',
              ),
            ],
            [_at(1, 5)],
          )
          ..viewModel.type(')', 'keyboard');
        expect(editor.value, 'foo()');
        expect(editor.selection, _at(1, 6));
        expect(editor.viewModel.cursorAutoClosedCharacters, isEmpty);
      });
    });

    test('knows the pairs of very many cursors', () {
      // From 1000 edits on the model makes one of them if nobody tracks them.
      const count = 1100;
      final closed = <Range>[];
      withTestCodeEditor('\n' * (count - 1), configuration: _kPairs, (editor) {
        editor
          ..configuration.rawOptions = EditorOptions(multiCursorLimit: count)
          ..selections = [for (var i = 1; i <= count; i++) _at(i, 1)]
          ..executeEdits(
            'suggest',
            [
              for (var i = 1; i <= count; i++)
                SingleEditOperation(range: Range(i, 1, i, 1), text: 'f()'),
            ],
            [for (var i = 1; i <= count; i++) _at(i, 3)],
          );
        closed.addAll(editor.viewModel.cursorAutoClosedCharacters);
      });
      expect(closed, [for (var i = 1; i <= count; i++) Range(i, 3, i, 4)]);
    });

    test('works inside of another edit', () {
      final errors = _collectErrors();
      withTestCodeEditor('', (editor) {
        IDisposable? listener;
        listener = editor.model.onDidChangeContent.listen((_) {
          listener?.dispose();
          editor.executeEdits(
            'test',
            [const SingleEditOperation(range: Range(1, 1, 1, 1), text: '-')],
            [_at(1, 2)],
          );
        });
        editor.viewModel.type('ab', 'keyboard');
        expect(editor.value, '-ba');
        // Upstream follows the text again too early and reports an error.
        expect(errors, isEmpty);
      });
    });

    test('leaves the list of the caller as it is', () {
      withTestCodeEditor('', configuration: _kPairs, (editor) {
        final edits = [
          const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'foo()'),
        ];
        final before = edits.first;
        editor.executeEdits('suggest', edits, [_at(1, 5)]);
        expect(edits.first, same(before));
      });
    });
  });

  group('closing characters that the editor has typed', () {
    test('are forgotten when a cursor leaves the pair', () {
      withTestCodeEditor(' \n', configuration: _kPairs, (editor) {
        final viewModel = editor.viewModel..type('(', 'keyboard');
        expect(editor.value, '() \n');
        expect(viewModel.cursorAutoClosedCharacters, const [Range(1, 2, 1, 3)]);
        // At the edge of the pair is outside of it.
        editor.selection = _at(1, 1);
        expect(viewModel.cursorAutoClosedCharacters, isEmpty);
      });
    });

    test('of all cursors are known while each one is in its pair', () {
      withTestCodeEditor(' \n ', configuration: _kPairs, (editor) {
        final viewModel = editor.viewModel;
        editor.selections = [_at(2, 1), _at(1, 1)];
        viewModel.type('(', 'keyboard');
        expect(
          viewModel.cursorAutoClosedCharacters,
          unorderedEquals(const [Range(1, 2, 1, 3), Range(2, 2, 2, 3)]),
        );
        // Fewer cursors than pairs, then more
        editor.selections = [_at(1, 2)];
        expect(viewModel.cursorAutoClosedCharacters, hasLength(2));
        editor.selections = [_at(1, 2), _at(2, 2), _at(2, 4)];
        expect(viewModel.cursorAutoClosedCharacters, isEmpty);
      });
    });

    test('are known for pairs in each other', () {
      withTestCodeEditor(' ', configuration: _kPairs, (editor) {
        final viewModel = editor.viewModel
          ..type('(', 'keyboard')
          ..type('[', 'keyboard');
        expect(editor.value, '([]) ');
        expect(viewModel.cursorAutoClosedCharacters, const [
          Range(1, 4, 1, 5),
          Range(1, 3, 1, 4),
        ]);
        viewModel.type(']', 'keyboard');
        expect(viewModel.cursorAutoClosedCharacters, const [Range(1, 4, 1, 5)]);
      });
    });

    test('are forgotten when the pair goes over several lines', () {
      withTestCodeEditor(' ', configuration: _kPairs, (editor) {
        final viewModel = editor.viewModel..type('(', 'keyboard');
        editor.model.applyEdits([
          const SingleEditOperation(range: Range(1, 2, 1, 2), text: '\n'),
        ]);
        expect(viewModel.cursorAutoClosedCharacters, isEmpty);
      });
    });

    test('are decorated until then', () {
      withTestCodeEditor(' ', configuration: _kPairs, (editor) {
        List<String?> classes() => [
          for (final decoration in editor.model.getAllDecorations())
            if (decoration.options.description.startsWith('auto-closed'))
              decoration.options.inlineClassName,
        ];
        editor.viewModel.type('(', 'keyboard');
        expect(classes(), unorderedEquals(['auto-closed-character', null]));
        editor.selection = _at(1, 4);
        expect(classes(), isEmpty);

        editor.viewModel.type('(', 'keyboard');
        expect(classes(), hasLength(2));
        editor.dispose();
        expect(classes(), isEmpty);
      });
    });
  });

  group('input methods', () {
    /// Types [texts] one after the other, each in place of the one before.
    void compose(TestCodeEditor editor, List<String> texts, [String? source]) {
      final viewModel = editor.viewModel
        ..startComposition()
        ..type(texts.first, 'keyboard');
      for (var i = 1; i < texts.length; i++) {
        viewModel.compositionType(
          texts[i],
          replacePrevCharCount: texts[i - 1].length,
        );
      }
      viewModel.endComposition(source ?? 'keyboard');
    }

    test('a bracket is closed when the composition ends', () {
      withTestCodeEditor('', configuration: _kPairs, (editor) {
        compose(editor, ['x', '(']);
        expect(editor.value, '()');
        expect(editor.selection, _at(1, 2));
      });
    });

    test('not if the cursor has gone on in the text behind it', () {
      withTestCodeEditor('a ', configuration: _kPairs, (editor) {
        editor
          ..selection = _at(1, 1)
          ..viewModel.startComposition()
          ..viewModel.type('(', 'keyboard')
          ..viewModel.compositionType('', positionDelta: 1)
          ..viewModel.endComposition('keyboard');
        expect(editor.value, '(a ');
        expect(editor.selection, _at(1, 3));
      });
    });

    test(
      'it can end in the middle of an edit, where the cursors are behind',
      () {
        for (final (value, selection, inserted) in [
          // Behind the end of the line.
          ('ab', _at(1, 3), ''),
          // At its end, where a bracket could be closed.
          ('ab', _at(1, 2), '('),
          // In a line that is gone.
          ('\nb', _at(2, 1), ''),
        ]) {
          withTestCodeEditor(value, configuration: _kPairs, (editor) {
            editor
              ..selection = selection
              ..viewModel.startComposition();
            var hasEnded = false;
            editor.model.onDidChangeContent.listen((_) {
              if (!hasEnded) {
                // An error in a listener would only be reported.
                editor.viewModel.endComposition('keyboard');
                hasEnded = true;
              }
            });
            editor.viewModel.executeCommand(
              ReplaceCommand(editor.model.fullModelRange, inserted),
              'test',
            );
            expect(hasEnded, isTrue);
            expect(editor.value, inserted);
          });
        }
      },
    );

    test('not if a program ends it', () {
      withTestCodeEditor('', configuration: _kPairs, (editor) {
        compose(editor, ['x', '('], 'api');
        expect(editor.value, '(');
      });
    });

    test('not if a selection went over several lines', () {
      withTestCodeEditor('ab\ncd', configuration: _kPairs, (editor) {
        editor.selection = const Selection(1, 2, 2, 2);
        compose(editor, ['x', '(']);
        expect(editor.value, 'a(d');
      });
    });

    test('one that replaces a selection closes what it types', () {
      withTestCodeEditor('ab cd', configuration: _kPairs, (editor) {
        editor.selection = const Selection(1, 1, 1, 6);
        compose(editor, ['´', '"']);
        expect(editor.value, '"ab cd"');
      });
    });

    test('Vietnamese in the middle of a word', () {
      withTestCodeEditor('ng', (editor) {
        compose(editor, ['t', 'ti', 'tie', 'tiê', 'tiế']);
        expect(editor.value, 'tiếng');
        expect(editor.selection, _at(1, 4));
      });
    });

    test('one without any text can move the cursors', () {
      withTestCodeEditor('abc', (editor) {
        editor.selection = _at(1, 3);
        expect(
          _eventsOf(editor, () => editor.viewModel.compositionType('')),
          isEmpty,
        );
        expect(
          _eventsOf(
            editor,
            () => editor.viewModel.compositionType('', positionDelta: -1),
          ),
          [
            'cursors [1,2 -> 1,2], notSet',
            'changed [1,3 -> 1,3] to [1,2 -> 1,2], '
                'version 1 to 1, keyboard, notSet',
          ],
        );
        editor.viewModel.compositionType('', positionDelta: 1);
        expect(editor.selection, _at(1, 3));
        editor.viewModel.compositionType('', positionDelta: 2);
        expect(editor.selection, _at(1, 4));
        editor
          ..selection = _at(1, 2)
          ..viewModel.compositionType('', replaceNextCharCount: 1);
        expect(editor.value, 'ac');
        editor.viewModel.compositionType('', replacePrevCharCount: 1);
        expect(editor.value, 'c');
      });
    });
  });

  group('typing', () {
    test('after a change that the cursors do not know they are moved', () {
      withTestCodeEditor(_kText, (editor) {
        final model = editor.model;
        final cursors = CursorsController(
          model,
          model,
          IdentityCoordinatesConverter(model),
          editor.viewModel.cursorConfig,
        );
        final events = ViewModelEventsCollector();
        cursors.setSelections(events, 'api', [_at(3, 4)], .notSet);
        model.setValue('one');
        cursors.type(events, 'x', 'keyboard');
        expect(editor.value, 'onex');
        expect(cursors.selections, [_at(1, 5)]);
        cursors.dispose();
      });
    });

    test('the keyboard types one character after the other', () {
      withTestCodeEditor('', configuration: _kPairs, (editor) {
        editor.viewModel.type('(😀)', 'keyboard');
        expect(editor.value, '(😀)');
        expect(editor.selection, _at(1, 5));
      });
    });

    test('a program types the text as it is', () {
      withTestCodeEditor('', configuration: _kPairs, (editor) {
        editor.viewModel.type('(');
        expect(editor.value, '(');
      });
    });
  });

  test('each edit says what it is', () {
    withTestCodeEditor('ab', (editor) {
      final viewModel = editor.viewModel;
      String reasonOf(void Function() edit) {
        final reasons = <String>[];
        final listener = editor.model.onDidChangeContent.listen(
          (event) => reasons.addAll([
            for (final reason in event.detailedReasons) reason.toKey(0),
          ]),
        );
        edit();
        listener.dispose();
        return reasons.single;
      }

      String cursor(String kind, String source) =>
          'source:cursor-kind:$kind-detailedSource:$source';
      const command = ReplaceCommand(Range(1, 1, 1, 1), 'x');
      expect(
        [
          reasonOf(() => viewModel.type('x', 'keyboard')),
          reasonOf(() => viewModel.type('x', 'api')),
          reasonOf(() => viewModel.paste('x')),
          reasonOf(viewModel.cut),
          reasonOf(() => viewModel.compositionType('x')),
          reasonOf(() => viewModel.executeCommand(command, 'one')),
          reasonOf(() => viewModel.executeCommands([command], 'all')),
          reasonOf(
            () => viewModel.executeEdits(
              'test',
              const [SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x')],
              (_) => null,
              .snippet,
            ),
          ),
        ],
        [
          cursor('type', 'keyboard'),
          cursor('type', 'api'),
          cursor('paste', 'keyboard'),
          cursor('cut', 'keyboard'),
          cursor('compositionType', 'keyboard'),
          cursor('executeCommand', 'one'),
          cursor('executeCommands', 'all'),
          'source:snippet',
        ],
      );
    });
    withTestCodeEditor('', configuration: _kPairs, (editor) {
      editor.viewModel
        ..startComposition()
        ..type('x', 'keyboard')
        ..compositionType('(', replacePrevCharCount: 1);
      final reasons = <String>[];
      editor.model.onDidChangeContent.listen(
        (event) => reasons.add(event.detailedReasons.single.toKey(0)),
      );
      editor.viewModel.endComposition();
      expect(reasons, [
        'source:cursor-kind:compositionEnd-detailedSource:keyboard',
      ]);
    });
  });

  test('nothing stays in the text when the editor goes away', () {
    final configurations = TestLanguageConfigurationService();
    addTearDown(configurations.dispose);
    addTearDown(configurations.register(kPlaintextLanguageId, _kPairs).dispose);
    final model = createTextModel(
      'ab',
      languageConfigurationService: configurations,
    );
    addTearDown(model.dispose);
    final editor = TestCodeEditor(model, configurations)
      ..selection = _at(1, 3)
      ..viewModel.type('(', 'keyboard');
    expect(editor.viewModel.cursorAutoClosedCharacters, isNotEmpty);
    expect(model.getAllDecorations(), isNotEmpty);
    editor.dispose();
    expect(model.getAllDecorations(), isEmpty);
  });

  test('where a selection of columns goes from and to', () {
    withTestCodeEditor('\tabc\nabc', (editor) {
      (bool, int, int, int, int) data() {
        final data = editor.viewModel.cursorColumnSelectData;
        return (
          data.isReal,
          data.fromViewLineNumber,
          data.fromViewVisualColumn,
          data.toViewLineNumber,
          data.toViewVisualColumn,
        );
      }

      editor.selection = const Selection(1, 3, 2, 2);
      expect(data(), (false, 1, 5, 2, 1));

      const real = ColumnSelectData(
        isReal: true,
        fromViewLineNumber: 1,
        fromViewVisualColumn: 0,
        toViewLineNumber: 2,
        toViewVisualColumn: 9,
      );
      editor.viewModel.cursorColumnSelectData = real;
      expect(data(), (true, 1, 0, 2, 9));
      // It ends with a move, and with typing.
      editor.selection = _at(1, 1);
      expect(data(), (false, 1, 0, 1, 0));
      editor.viewModel
        ..cursorColumnSelectData = real
        ..type('x');
      expect(data(), (false, 1, 1, 1, 1));
    });
  });
}
