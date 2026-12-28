import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../modes/test_language_configuration_service.dart';
import '../test_text_model.dart';

// These are our own tests of the class TextModel, for what the tests of
// upstream do not look at.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  late List<Object> unexpected;
  setUp(() {
    _subscriptions = DisposableStore();
    addTearDown(_subscriptions.dispose);
    unexpected = [];
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (error, _) => unexpected.add(error);
    addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
  });

  TextModel create(
    String text, {
    String languageId = 'plaintext',
    TestLanguageConfigurationService? languageConfigurationService,
    bool? trimAutoWhitespace,
    DefaultEndOfLine? defaultEol,
  }) {
    final model = createTextModel(
      text,
      languageId: languageId,
      languageConfigurationService: languageConfigurationService,
      trimAutoWhitespace: trimAutoWhitespace,
      defaultEol: defaultEol,
    );
    addTearDown(model.dispose);
    return model;
  }

  SingleEditOperation replace(
    int startLine,
    int startColumn,
    int endLine,
    int endColumn,
    String? text, {
    bool isAutoWhitespaceEdit = false,
  }) => SingleEditOperation(
    range: Range(startLine, startColumn, endLine, endColumn),
    text: text,
    isAutoWhitespaceEdit: isAutoWhitespaceEdit,
  );

  group('events', () {
    /// Writes down which listener of [model] hears what, with the version and
    /// the text at that time.
    List<String> record(TextModel model, {void Function(String)? then}) {
      final log = <String>[];
      void add(String name) {
        log.add('$name ${model.versionId} ${model.getValue()}');
        then?.call(name);
      }

      model
        ..registerViewModel(_ViewModel('a', add))
        ..registerViewModel(_ViewModel('b', add))
        ..onDidChangeContent.hear((_) => add('content'))
        ..onDidChangeDecorations.hear((_) => add('decorations'));
      return log;
    }

    test('tell all view models first, and the listeners at the end', () {
      final model = create('x');
      final log = record(model);
      model.applyEdits([replace(1, 1, 1, 1, 'y')]);
      expect(log, [
        ...['a 2 yx', 'b 2 yx', 'a emit 2 yx', 'b emit 2 yx'],
        ...['content 2 yx', 'decorations 2 yx'],
      ]);
      log.clear();
      model.setValue('z');
      expect(log, [
        ...['a 3 z', 'b 3 z', 'a emit 3 z', 'b emit 3 z', 'content 3 z'],
      ]);
    });

    test('are one event for an undo that also changes the line endings', () {
      final model = create('x\ny')
        ..pushEditOperations(null, [replace(1, 1, 1, 1, 'a')], (_) => null)
        ..pushEol(.crlf);
      final events = <ModelContentChangedEvent>[];
      model.onDidChangeContent.hear(events.add);
      model.undo();
      final ModelContentChangedEvent(
        :changes,
        :isUndoing,
        :isRedoing,
        :isEolChange,
        :eol,
        :versionId,
      ) = events.single;
      expect(changes, hasLength(2));
      expect(
        (isUndoing, isRedoing, isEolChange, eol),
        (true, false, false, '\n'),
      );
      expect((versionId, model.versionId), (5, 5));
      expect((model.getValue(), model.alternativeVersionId), ('x\ny', 1));
      model.redo();
      expect((events.last.isUndoing, events.last.isRedoing), (false, true));
      expect((model.getValue(), model.alternativeVersionId), ('ax\r\ny', 3));
    });

    test('go to the others when a listener throws', () {
      final model = create('x');
      final log = record(model, then: (name) => throw StateError(name));
      model.applyEdits([replace(1, 1, 1, 1, 'y')]);
      expect(log, hasLength(6));
      expect(unexpected, hasLength(6));
      // The model is ready for the next edit, and tells it again.
      log.clear();
      model.applyEdits([replace(1, 1, 1, 1, 'z')]);
      expect(log, hasLength(6));
      expect(model.getValue(), 'zyx');
    });

    test('are told after an edit that throws', () {
      final model = create('hello');
      final log = record(model);
      expect(
        () => model.applyEdits([
          replace(1, 1, 1, 3, 'a'),
          replace(1, 2, 1, 4, 'b'),
        ]),
        throwsA(anything),
      );
      expect(log, isEmpty);
      expect(model.getValue(), 'hello');
      model.applyEdits([replace(1, 1, 1, 6, '')]);
      expect(log, hasLength(6));
    });

    test('of an edit in an event become one with those of the first', () {
      final model = create('x');
      var isFirst = true;
      final events = <ModelContentChangedEvent>[];
      model
        ..registerViewModel(
          _ViewModel('a', (_) {
            if (isFirst) {
              isFirst = false;
              model.applyEdits([replace(1, 1, 1, 1, 'z')]);
            }
          }),
        )
        ..onDidChangeContent.hear(events.add)
        ..applyEdits([replace(1, 1, 1, 1, 'y')]);
      expect(events, hasLength(1));
      expect(events.single.changes, hasLength(2));
      expect(model.getValue(), 'zyx');
    });

    test('can end the model in the middle of an edit', () {
      // Upstream throws `Model is disposed!` for the edit, and reports it for the
      // undo.
      final edits = [replace(1, 1, 1, 1, 'x')];
      for (final change in <void Function(TextModel model)>[
        (model) => expect(
          model.pushEditOperations(null, edits, (_) => const []),
          isNull,
        ),
        (model) => model.undo(),
        (model) => model.applyEdits(edits),
      ]) {
        final model = create('a')..pushEditOperations(null, edits, (_) => null);
        model
          ..registerViewModel(_ViewModel('a', (_) => model.dispose()))
          ..onDidChangeContent.hear((_) => fail('It is gone'));
        change(model);
        expect(model.isDisposed, isTrue);
        expect(unexpected, isEmpty);
      }
    });

    test('do not go to a view model that an earlier one has unregistered', () {
      final model = create('x');
      final log = <String>[];
      final b = _ViewModel('b', log.add);
      final a = _ViewModel('a', (name) {
        log.add(name);
        model.unregisterViewModel(b);
      });
      model
        ..registerViewModel(a)
        ..registerViewModel(b)
        ..applyEdits([replace(1, 1, 1, 1, 'y')]);
      expect(log, ['a', 'a emit']);
      // Between the two calls it hears the first only.
      log.clear();
      model
        ..registerViewModel(b)
        ..unregisterViewModel(a)
        ..registerViewModel(
          _ViewModel('c', (name) {
            log.add(name);
            model.unregisterViewModel(b);
          }),
        )
        ..applyEdits([replace(1, 1, 1, 1, 'z')]);
      expect(log, ['b', 'c', 'c emit']);
    });

    test('do not go to a view model that is new, because it was made with the '
        'text after the change', () {
      final model = create('1\n2');
      _LineCounter? counter;
      model
        ..registerViewModel(
          _ViewModel('a', (_) {
            if (counter == null) {
              model.registerViewModel(counter = _LineCounter(model.lineCount));
            }
          }),
        )
        ..applyEdits([replace(2, 1, 2, 1, 'a\nb\n')]);
      expect((counter!.count, model.lineCount), (4, 4));
      model.applyEdits([replace(1, 1, 3, 1, '')]);
      expect((counter!.count, model.lineCount), (2, 2));
    });

    test('name the reason of the change', () {
      final model = create('x');
      final reasons = <String>[];
      model
        ..onDidChangeContent.hear(
          (event) => reasons.add(event.detailedReasons.single.source),
        )
        ..setValue('a')
        ..setValueFromSnapshot(_Snapshot(['b']))
        ..setEol(.crlf)
        ..applyEdits([replace(1, 1, 1, 1, 'c')])
        ..applyEdits([replace(1, 1, 1, 1, 'c')], reason: .snippet)
        ..edit(TextEdit([const TextReplacement(Range(1, 1, 1, 1), 'd')]))
        // Upstream forgets this one.
        ..edit(
          TextEdit([const TextReplacement(Range(1, 1, 1, 1), 'e')]),
          reason: .snippet,
        )
        ..pushEditOperations(
          null,
          [replace(1, 1, 1, 1, 'f')],
          null,
          reason: .snippet,
        );
      final snippet = TextModelEditSource.snippet.source;
      expect(reasons, [
        TextModelEditSource.setValue.source,
        TextModelEditSource.setValue.source,
        TextModelEditSource.eolChange.source,
        TextModelEditSource.applyEdits.source,
        ...[snippet, 'unknown', snippet, snippet],
      ]);
    });

    test('say which lines an edit changes, deletes and inserts', () {
      final model = create('1\n2\n3\n4\n5');
      late List<ModelRawChange> changes;
      model
        ..registerViewModel(_RawViewModel((raw) => changes = raw.changes))
        ..applyEdits([
          replace(1, 1, 3, 1, 'a\n'),
          replace(4, 1, 4, 1, 'b\nc\n'),
        ]);
      expect(model.getValue(), 'a\n3\nb\nc\n4\n5');
      expect(changes.map(_describe), [
        'changed 4 3',
        'inserted 5 4 2',
        ...['changed 2 2', 'changed 1 1', 'deleted 3-3 2'],
      ]);
    });

    test('carry the selections of an undo to the view models', () {
      final model = create('x');
      final selections = <List<Selection>?>[];
      model
        ..registerViewModel(
          _RawViewModel((raw) => selections.add(raw.resultingSelection)),
        )
        ..pushEditOperations(
          const [Selection(1, 2, 1, 2)],
          [replace(1, 1, 1, 1, 'y')],
          (_) => const [Selection(1, 1, 1, 2)],
        )
        ..undo()
        ..redo();
      expect(selections, [
        null,
        const [Selection(1, 2, 1, 2)],
        const [Selection(1, 1, 1, 2)],
      ]);
    });
  });

  group('a step whose changes cancel each other out', () {
    /// What a view model hears of its undo and its redo.
    List<String> run(
      void Function(TextModel model) prepare, {
      List<Selection>? selections = const [Selection(1, 1, 1, 2)],
    }) {
      final log = <String>[];
      final model = create('a')
        ..pushEditOperations(selections, [
          replace(1, 1, 1, 2, 'b'),
        ], (_) => selections)
        ..pushEditOperations(selections, [
          replace(1, 1, 1, 2, 'a'),
        ], (_) => selections);
      prepare(model);
      model
        ..registerViewModel(_LoggingViewModel(log.add))
        ..undo()
        ..redo();
      return log;
    }

    test('tells where the cursors were, and nothing else', () {
      expect(run((_) {}), [
        'emits undo [[1,1 -> 1,2]]',
        'emits redo [[1,1 -> 1,2]]',
      ]);
    });

    test('tells nothing without cursors', () {
      expect(run((_) {}, selections: null), isEmpty);
      expect(run((_) {}, selections: const []), isEmpty);
    });

    test('tells only of the line endings if those have changed', () {
      expect(run((model) => model.pushEol(.crlf)), [
        for (final version in [5, 6]) ...[
          'follows $version',
          'tells',
          'emits $version',
        ],
      ]);
    });

    test('tells of the text if that has changed', () {
      const selections = [Selection(1, 1, 1, 2)];
      final log = <String>[];
      create('a')
        ..pushEditOperations(selections, [
          replace(1, 1, 1, 2, 'b'),
        ], (_) => selections)
        ..registerViewModel(_LoggingViewModel(log.add))
        ..undo();
      expect(log, ['follows 3', 'tells', 'emits 3']);
    });

    test('tells nothing if it had none', () {
      const selections = [Selection(1, 1, 1, 2)];
      final log = <String>[];
      create('a')
        ..pushEditOperations(selections, [], (_) => selections)
        ..registerViewModel(_LoggingViewModel(log.add))
        ..undo()
        ..redo();
      expect(log, isEmpty);
    });

    test('tells nothing while an edit is under way that it does not know', () {
      expect(
        run((model) {
          var hasUndone = false;
          final viewModel = _LoggingViewModel((call) {
            if (call == 'tells' && !hasUndone) {
              hasUndone = true;
              model.undo();
            }
          });
          final log = <String>[];
          model
            ..registerViewModel(viewModel)
            ..registerViewModel(_LoggingViewModel(log.add))
            ..pushEditOperations(
              const [Selection(1, 1, 1, 2)],
              [replace(1, 1, 1, 2, 'c')],
              (_) => null,
            )
            ..unregisterViewModel(viewModel);
          expect(log, ['follows 4', 'tells', 'emits 4']);
          expect(model.getValue(), 'c');
        }),
        isNotNull,
      );
    });

    test('tells nothing while the model is being disposed', () {
      const selections = [Selection(1, 1, 1, 2)];
      final log = <String>[];
      final model = create('a');
      model
        ..pushEditOperations(selections, [
          replace(1, 1, 1, 2, 'b'),
        ], (_) => selections)
        ..pushEditOperations(selections, [
          replace(1, 1, 1, 2, 'a'),
        ], (_) => selections)
        ..registerViewModel(_LoggingViewModel(log.add))
        ..onWillDispose.hear((_) => model.undo())
        ..dispose();
      expect(log, isEmpty);
    });
  });

  group('an edit in the middle of another one', () {
    void insert(TextModel model, String text) => model.applyEdits([
      SingleEditOperation(range: const Range(1, 1, 1, 1), text: text),
    ]);

    /// The calls of two view models, of which the first one edits in [editingCall].
    List<String> run(String editingCall) {
      final log = <String>[];
      final model = create('a');
      var hasEdited = false;
      for (final name in ['a', 'b']) {
        model.registerViewModel(
          _LoggingViewModel((call) {
            log.add('$name $call');
            if ('$name $call' == editingCall && !hasEdited) {
              hasEdited = true;
              insert(model, 'y\n');
              log.add('edited');
            }
          }),
        );
      }
      model.onDidChangeContent.hear((event) => log.add('${event.versionId}'));
      insert(model, 'x\n');
      return log;
    }

    test('comes to all view models after they have followed the first', () {
      expect(run('a tells'), [
        ...['a follows 2', 'b follows 2', 'a tells'],
        ...['a follows 3', 'b follows 3'],
        ...['b tells', 'a emits 2', 'b emits 2'],
        ...['a tells', 'b tells', 'a emits 3', 'b emits 3'],
        'edited',
        '3',
      ]);
      expect(run('a emits 2'), [
        ...['a follows 2', 'b follows 2', 'a tells', 'b tells', 'a emits 2'],
        ...['a follows 3', 'b follows 3'],
        'b emits 2',
        ...['a tells', 'b tells', 'a emits 3', 'b emits 3'],
        'edited',
        '3',
      ]);
    });

    test('does not come to a view model that has gone meanwhile', () {
      final log = <String>[];
      final model = create('a');
      final second = _LoggingViewModel((call) => log.add('b $call'));
      model
        ..registerViewModel(
          _LoggingViewModel((call) {
            log.add('a $call');
            if (call == 'tells') {
              model.unregisterViewModel(second);
            }
          }),
        )
        ..registerViewModel(second);
      insert(model, 'x');
      expect(log, ['a follows 2', 'b follows 2', 'a tells', 'a emits 2']);
    });

    test('waits for the one before it when no view model is left', () {
      final model = create('a');
      late final _LoggingViewModel viewModel;
      viewModel = _LoggingViewModel((call) {
        if (call == 'tells') {
          model.unregisterViewModel(viewModel);
          insert(model, 'new');
        }
      });
      model.registerViewModel(viewModel);
      var copy = 'a';
      model.onDidChangeContent.hear((event) {
        for (final change in event.changes) {
          copy = copy.replaceRange(
            change.rangeOffset,
            change.rangeOffset + change.rangeLength,
            change.text,
          );
        }
      });
      insert(model, 'x');
      expect(copy, 'newxa');
    });

    test('leaves nobody out when the application throws an error on', () {
      final previous = errorHandler.unexpectedErrorHandler;
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      for (final failing in ['a follows 2', 'a tells', 'b tells']) {
        final log = <String>[];
        final model = create('a');
        for (final name in ['a', 'b']) {
          model.registerViewModel(
            _LoggingViewModel((call) {
              log.add('$name $call');
              if (log.last == failing) {
                throw StateError(failing);
              }
            }),
          );
        }
        model.onDidChangeContent.hear((event) => log.add('${event.versionId}'));
        errorHandler.unexpectedErrorHandler = Error.throwWithStackTrace;
        expect(() => insert(model, 'x'), throwsStateError);
        expect(log, [
          ...['a follows 2', 'b follows 2', 'a tells', 'b tells'],
          ...['a emits 2', 'b emits 2', '2'],
        ]);
      }
    });

    test('lets all follow first when the application throws an error on', () {
      final previous = errorHandler.unexpectedErrorHandler;
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      errorHandler.unexpectedErrorHandler = Error.throwWithStackTrace;
      final log = <String>[];
      final model = create('a');
      for (final name in ['a', 'b']) {
        model.registerViewModel(
          _LoggingViewModel((call) {
            log.add('$name $call');
            switch (log.last) {
              case 'a follows 2':
                throw StateError(log.last);
              // Not allowed, but it shows that nobody was told before.
              case 'b follows 2':
                model.setValue('c');
            }
          }),
        );
      }
      expect(() => model.setValue('b'), throwsStateError);
      expect(log, [
        ...['a follows 2', 'b follows 2', 'a follows 3', 'b follows 3'],
        ...['a tells', 'b tells', 'a emits 3', 'b emits 3'],
        ...['a tells', 'b tells', 'a emits 2', 'b emits 2'],
      ]);
    });

    test('is told although the application throws an error of the other', () {
      final previous = errorHandler.unexpectedErrorHandler;
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      errorHandler.unexpectedErrorHandler = Error.throwWithStackTrace;
      final log = <String>[];
      final model = create('a');
      var hasEdited = false;
      for (final name in ['a', 'b']) {
        model.registerViewModel(
          _LoggingViewModel((call) {
            log.add('$name $call');
            if (log.last == 'a tells' && !hasEdited) {
              hasEdited = true;
              model.setValue('c');
            } else if (log.last == 'b emits 2') {
              throw StateError(log.last);
            }
          }),
        );
      }
      model.onDidChangeContent.hear((event) => log.add('${event.versionId}'));
      expect(() => model.setValue('b'), throwsStateError);
      expect(log, [
        ...['a follows 2', 'b follows 2', 'a tells'],
        ...['a follows 3', 'b follows 3'],
        ...['b tells', 'a emits 2', 'b emits 2', '2'],
        ...['a tells', 'b tells', 'a emits 3', 'b emits 3', '3'],
      ]);
    });

    test('comes to whoever follows the text by its changes in their order', () {
      for (final editingCall in ['a tells', 'a emits', 'b emits']) {
        final model = create('a');
        var hasEdited = false;
        for (final name in ['a', 'b']) {
          model.registerViewModel(
            _LoggingViewModel((call) {
              if ('$name $call'.startsWith(editingCall) && !hasEdited) {
                hasEdited = true;
                insert(model, 'new\n');
              }
            }),
          );
        }
        var copy = 'a';
        model.onDidChangeContent.hear((event) {
          expect(event.versionId, model.versionId);
          for (final change in event.changes) {
            copy = copy.replaceRange(
              change.rangeOffset,
              change.rangeOffset + change.rangeLength,
              change.text,
            );
          }
        });
        insert(model, 'q');
        expect(model.getValue(), 'new\nqa');
        expect(copy, 'new\nqa', reason: editingCall);
      }
    });
  });

  group('trims the automatic whitespace of the line before', () {
    TextModel withIndent({bool? trimAutoWhitespace}) =>
        create('a\nb', trimAutoWhitespace: trimAutoWhitespace)
          ..pushEditOperations(null, [
            replace(1, 2, 1, 2, '\n    ', isAutoWhitespaceEdit: true),
          ], null);

    const cursor = [Selection(2, 5, 2, 5)];

    String after(
      List<SingleEditOperation> edits, {
      List<Selection>? cursors = cursor,
      bool? trimAutoWhitespace,
    }) => (withIndent(
      trimAutoWhitespace: trimAutoWhitespace,
    )..pushEditOperations(cursors, edits, null)).getValue();

    test('with an edit that is like any other', () {
      final model = create('a\n${'b\n' * 1000}')
        ..pushEditOperations(null, [
          replace(1, 2, 1, 2, '\n    ', isAutoWhitespaceEdit: true),
        ], null);
      final changes = <InternalModelContentChange>[];
      model
        ..onDidChangeContent.hear(
          (event) => changes.addAll(event.changes.cast()),
        )
        // More than 1000 edits are joined, if none of them is tracked.
        ..pushEditOperations(null, [
          for (var line = 3; line < 1003; line++)
            replace(line, 1, line, 1, 'x'),
        ], null);
      expect(changes.single.range, const Range(2, 1, 1002, 1));
      expect(changes.single.forceMoveMarkers, isFalse);
    });

    test('when a line is inserted behind or before it', () {
      expect(after([replace(2, 5, 2, 5, '\n    ')]), 'a\n\n    \nb');
      expect(after([replace(2, 1, 2, 1, 'x\n')]), 'a\nx\n\nb');
    });

    test('when the edit is elsewhere and the cursor is with it', () {
      final edits = [replace(3, 1, 3, 1, 'x')];
      expect(after(edits, cursors: null), 'a\n\nxb');
      expect(after(edits, cursors: const [Selection(3, 1, 3, 1)]), 'a\n\nxb');
      expect(after(edits, cursors: const [Selection(2, 5, 3, 1)]), 'a\n\nxb');
      expect(
        after(
          [replace(1, 1, 1, 1, 'x')],
          cursors: const [Selection(1, 1, 2, 1)],
        ),
        'xa\n\nb',
      );
    });

    test('but not when a cursor is not with an edit', () {
      final edits = [replace(3, 1, 3, 1, 'x')];
      expect(after(edits), 'a\n    \nxb');
      expect(
        after(
          edits,
          cursors: const [Selection(3, 1, 3, 1), Selection(1, 1, 1, 1)],
        ),
        'a\n    \nxb',
      );
    });

    test('but not when the edit is in it', () {
      expect(after([replace(2, 5, 2, 5, 'x')]), 'a\n    x\nb');
      expect(after([replace(2, 1, 2, 1, 'x')]), 'a\nx    \nb');
      expect(after([replace(2, 3, 2, 3, '\n')]), 'a\n  \n  \nb');
      expect(after([replace(2, 4, 2, 5, '\n')]), 'a\n   \n\nb');
      expect(after([replace(1, 1, 2, 2, 'x\n')]), 'x\n   \nb');
      expect(after([replace(2, 5, 2, 5, null)]), 'a\n    \nb');
    });

    test('but not without the option, nor a second time', () {
      expect(
        after([replace(2, 5, 2, 5, '\n')], trimAutoWhitespace: false),
        'a\n    \n\nb',
      );
      final model = withIndent()
        ..pushEditOperations(cursor, [replace(2, 5, 2, 5, 'x')], null)
        ..pushEditOperations(null, [replace(1, 1, 1, 1, 'y')], null);
      expect(model.getValue(), 'ya\n    x\nb');
    });

    test('but not after setValue', () {
      final model = withIndent()
        ..setValue('a\n    \nb')
        ..pushEditOperations(null, [replace(1, 1, 1, 1, 'y')], null);
      expect(model.getValue(), 'ya\n    \nb');
    });
  });

  group('edits', () {
    test('move the markers at an insertion only if they say so', () {
      final model = create('a');
      final log = <bool>[];
      model
        ..onDidChangeContent.hear(
          (event) => log.addAll([
            for (final change in event.changes)
              (change as InternalModelContentChange).forceMoveMarkers,
          ]),
        )
        ..applyEdits([replace(1, 1, 1, 1, 'x')])
        ..applyEdits([SingleEditOperation.insert(const Position(1, 1), 'x')]);
      expect(log, [false, true]);
    });

    test('lose a lone CR before a line ending CRLF', () {
      expect(
        (create('a\r\nb')..applyEdits([replace(1, 2, 1, 2, 'x\r')])).getValue(),
        'ax\r\nb',
      );
      expect(
        (create(
          'ab\r\nc',
        )..applyEdits([replace(1, 2, 1, 2, 'x\r')])).getValue(),
        'ax\r\nb\r\nc',
      );
      expect(
        (create('a\nb')..applyEdits([replace(1, 2, 1, 2, 'x\r')])).getValue(),
        'ax\n\nb',
      );
    });

    test('give the edits back that undo them only when asked', () {
      final model = create('ab');
      expect(model.applyEdits([replace(1, 1, 1, 2, 'x')]), isNull);
      final inverse = model.applyEdits([
        replace(1, 1, 1, 2, 'yz'),
      ], computeUndoEdits: true)!;
      expect(
        (inverse.single.range, inverse.single.text),
        (const Range(1, 1, 1, 3), 'x'),
      );
    });

    test('are in one undo step up to pushStackElement', () {
      final model = create('')
        ..pushEditOperations(null, [replace(1, 1, 1, 1, 'a')], null)
        ..pushEditOperations(null, [replace(1, 2, 1, 2, 'b')], null)
        ..pushStackElement()
        ..pushEditOperations(null, [replace(1, 3, 1, 3, 'c')], null);
      expect((model.canUndo, model.canRedo), (true, false));
      model.undo();
      expect((model.getValue(), model.canRedo), ('ab', true));
      model.undo();
      expect((model.getValue(), model.canUndo), ('', false));
      model
        ..redo()
        ..redo()
        ..popStackElement()
        ..pushEditOperations(null, [replace(1, 1, 1, 1, 'x')], null);
      expect(model.getValue(), 'xabc');
      model.undo();
      expect(model.getValue(), 'ab');
    });

    test('of the line ending can be undone, but not one that is no change', () {
      final model = create('a\nb')
        ..pushEol(.lf)
        ..setEol(.lf);
      expect((model.canUndo, model.versionId), (false, 1));
      model.pushEol(.crlf);
      expect(
        (model.eol, model.endOfLineSequence),
        ('\r\n', EndOfLineSequence.crlf),
      );
      model.undo();
      expect(
        (model.eol, model.endOfLineSequence),
        ('\n', EndOfLineSequence.lf),
      );
      model.setEol(.crlf);
      expect((model.getValue(), model.versionId), ('a\r\nb', 4));
    });

    test('keep the undo stack from before the first one', () {
      final model = create('a');
      expect(model.initialUndoRedoSnapshot, isNull);
      model.pushEditOperations(null, [replace(1, 1, 1, 1, 'b')], null);
      final snapshot = model.initialUndoRedoSnapshot;
      expect(snapshot, isNotNull);
      model.pushEol(.crlf);
      expect(model.initialUndoRedoSnapshot, same(snapshot));
      model.overwriteInitialUndoRedoSnapshot(null);
      model.pushEol(.lf);
      expect(model.initialUndoRedoSnapshot, isNotNull);
    });

    test('of setValue end the history', () {
      final model = create('a')
        ..pushEditOperations(null, [replace(1, 1, 1, 1, 'b')], null)
        ..setValueFromSnapshot(_Snapshot(['c', 'd']));
      expect((model.getValue(), model.canUndo), ('cd', false));
    });

    test('remove unusual line terminators', () {
      final model = create('a\u2028b\u2029\nc');
      expect(model.mightContainUnusualLineTerminators, isTrue);
      model.removeUnusualLineTerminators();
      expect(model.getValue(), 'ab\nc');
      expect(model.mightContainUnusualLineTerminators, isFalse);
      model.undo();
      expect(model.getValue(), 'a\u2028b\u2029\nc');
    });

    test('start with a version that can be set', () {
      final model = create('')
        ..overwriteVersionId(7)
        ..overwriteAlternativeVersionId(5);
      expect((model.versionId, model.alternativeVersionId), (7, 5));
      model.applyEdits([replace(1, 1, 1, 1, 'a')]);
      expect((model.versionId, model.alternativeVersionId), (8, 8));
    });
  });

  group('positions', () {
    test('that are valid stay the same object', () {
      final model = create('a😀b\nc');
      for (final position in const [Position(1, 5), Position(2, 2)]) {
        expect(model.validatePosition(position), same(position));
      }
      const range = Range(1, 2, 2, 1);
      expect(model.validateRange(range), same(range));
      expect(
        model.validateRange(const Selection(2, 1, 1, 2)),
        isNot(isA<Selection>()),
      );
    });

    test('are not changed from the middle of a pair to an offset', () {
      final model = create('a😀b');
      expect(model.getOffsetAt(const Position(1, 3)), 2);
      expect(model.getOffsetAt(const Position(1, 99)), 4);
      expect(model.getPositionAt(-1), const Position(1, 1));
      expect(model.getPositionAt(99), const Position(1, 5));
    });

    test('are valid ranges only inside of the text', () {
      final model = create('a😀b\nc');
      for (final (range, isValid) in const [
        (Range(1, 1, 2, 2), true),
        (Range(1, 2, 1, 4), true),
        (Range(0, 1, 1, 1), false),
        (Range(1, 0, 1, 1), false),
        (Range(1, 1, 2, 3), false),
        (Range(1, 1, 3, 1), false),
        (Range(1, 3, 1, 4), false),
        (Range(1, 1, 1, 3), false),
      ]) {
        expect(model.isValidRange(range), isValid, reason: '$range');
      }
    });

    test('types behind half a pair', () {
      // As upstream, a place behind it becomes the one in front of it, also at
      // the end of the file, where the buffer does not know that it has it.
      for (final (text, column, knows, typed) in [
        ('abc\ud83d', 5, false, 'abcxy\ud83d'),
        ('ab\ud83dcd', 4, true, 'abxy\ud83dcd'),
        ('ab\ud83d\ncd', 4, true, 'abxy\ud83d\ncd'),
      ]) {
        final model = create(text);
        expect(model.mightContainNonBasicAscii, knows);
        for (final (index, key) in ['x', 'y'].indexed) {
          final cursor = Position(1, column + index);
          model.pushEditOperations(null, [
            SingleEditOperation(range: Range.fromPositions(cursor), text: key),
          ], null);
        }
        expect(model.getValue(), typed);
        model.undo();
        expect(model.getValue(), text);
      }
    });

    test('behind half a pair at the end of a line', () {
      final model = create('a\ud83d\nb');
      expect(
        model.validatePosition(const Position(1, 3)),
        const Position(1, 3),
      );
      expect(
        model.validateRange(const Range(1, 3, 1, 3)),
        const Range(1, 2, 1, 2),
      );
      expect(
        model.validateRange(const Range(1, 3, 2, 1)),
        const Range(1, 2, 2, 1),
      );
      expect(
        model.validateRange(const Range(1, 1, 1, 3)),
        const Range(1, 1, 1, 3),
      );
    });

    test('of lines outside of the text throw', () {
      final model = create('a\nb');
      for (final line in [0, 3]) {
        for (final read in [
          model.getLineContent,
          model.getLineLength,
          model.getLineMaxColumn,
          model.getLineFirstNonWhitespaceColumn,
          model.getLineLastNonWhitespaceColumn,
          model.getLineIndentColumn,
          model.tokenization.getLineTokens,
        ]) {
          expect(() => read(line), throwsA(anything), reason: '$line');
        }
      }
      expect(model.getLineMinColumn(1), 1);
      expect(create('  \ta').getLineIndentColumn(1), 4);
    });
  });

  group('find', () {
    List<Range> find(
      TextModel model,
      String text, {
      List<Range>? searchScope,
      bool isRegex = false,
      int? limitResultCount,
    }) => [
      for (final match in model.findMatches(
        text,
        searchScope: searchScope,
        isRegex: isRegex,
        matchCase: true,
        wordSeparators: null,
        captureMatches: false,
        limitResultCount: limitResultCount,
      ))
        match.range,
    ];

    test('takes 999 matches without a limit', () {
      final model = create('a' * 1100);
      for (final isRegex in [false, true]) {
        expect(find(model, 'a', isRegex: isRegex), hasLength(999));
        expect(
          find(model, 'a', isRegex: isRegex, limitResultCount: 1050),
          hasLength(1050),
        );
      }
    });

    test('joins the ranges that intersect, in the order of the text', () {
      final model = create('aaaa\naaaa');
      const found = [Range(1, 1, 1, 2), Range(1, 2, 1, 3), Range(2, 1, 2, 2)];
      for (final isRegex in [false, true]) {
        expect(
          find(
            model,
            'a',
            isRegex: isRegex,
            searchScope: const [
              Range(2, 1, 2, 2),
              Range(1, 2, 1, 3),
              Range(1, 1, 1, 3),
            ],
          ),
          found,
        );
        // Upstream throws for no range at all.
        expect(find(model, 'a', isRegex: isRegex, searchScope: []), isEmpty);
      }
      expect(find(model, ''), isEmpty);
    });

    test('keeps the order of ranges that start at the same place', () {
      final model = create('a' * 12);
      // An empty range intersects none that starts where it does, so that one
      // in between would give the same matches again.
      final found = find(
        model,
        'a',
        searchScope: [
          for (var i = 0; i < 60; i++)
            Range(1, 1 + i * 7 % 5, 1, i < 30 ? 1 + i * 7 % 5 : 13),
        ],
      );
      expect(found, [
        for (var column = 1; column < 13; column++)
          Range(1, column, 1, column + 1),
      ]);
    });

    test('goes on at the other end of the text', () {
      final model = create('ab\nab\nb');
      FindMatch? next(String text, Position start) => model.findNextMatch(
        text,
        start,
        isRegex: false,
        matchCase: true,
        wordSeparators: null,
        captureMatches: false,
      );
      expect(next('a', const Position(1, 2))!.range, const Range(2, 1, 2, 2));
      expect(next('a', const Position(2, 2))!.range, const Range(1, 1, 1, 2));
      expect(next('ab', const Position(2, 2))!.range, const Range(1, 1, 1, 3));
      expect(
        next('b\na', const Position(9, 9))!.range,
        const Range(1, 2, 2, 2),
      );
      expect(next('x', const Position(1, 1)), isNull);
      expect(next('', const Position(1, 1)), isNull);
    });
  });

  group('options', () {
    test('change with one event, and without one for the same', () {
      final model = create('');
      final events = <ModelOptionsChangedEvent>[];
      model.onDidChangeOptions.hear(events.add);
      model.updateOptions(
        tabSize: model.options.tabSize,
        insertSpaces: model.options.insertSpaces,
      );
      expect(events, isEmpty);
      model.updateOptions(tabSize: 3, trimAutoWhitespace: false);
      final ModelOptionsChangedEvent(
        :tabSize,
        :indentSize,
        :insertSpaces,
        :trimAutoWhitespace,
      ) = events.single;
      expect(
        (tabSize, indentSize, insertSpaces, trimAutoWhitespace),
        (true, false, false, true),
      );
      expect(model.formattingOptions.tabSize, 4);
      model.updateOptions(indentSize: .tabSize, insertSpaces: false);
      final FormattingOptions(tabSize: size, insertSpaces: spaces) =
          model.formattingOptions;
      expect((size, spaces), (3, false));
    });

    test('are guessed from the text', () {
      final model = create('a\n  b\n    c\n  d')
        ..detectIndentation(defaultInsertSpaces: false, defaultTabSize: 8);
      final options = model.options;
      expect(
        (options.tabSize, options.indentSize, options.insertSpaces),
        (2, 2, true),
      );
      expect(model.normalizeIndentation('\ta'), '  a');
    });

    test('give the line ending of a text that has none', () {
      expect(create('a', defaultEol: .crlf).eol, '\r\n');
      expect((create('a', defaultEol: .crlf)..setValue('b')).eol, '\r\n');
    });
  });

  group('size', () {
    TextModel ofSize(int length, {int lineCount = 1, bool? optimizes}) {
      final model = createTextModel(
        '',
        source: _FakeFactory(length, lineCount),
        largeFileOptimizations: optimizes,
      );
      addTearDown(model.dispose);
      return model;
    }

    const mega = 1024 * 1024;

    test('decides once what a model leaves out', () {
      (bool, bool, bool) limits(TextModel model) => (
        model.isTooLargeForTokenization,
        model.isTooLargeForSyncing,
        model.isTooLargeForHeapOperation,
      );
      expect(limits(ofSize(20 * mega)), (false, false, false));
      expect(limits(ofSize(20 * mega + 1)), (true, false, false));
      expect(limits(ofSize(1, lineCount: 300000)), (false, false, false));
      expect(limits(ofSize(1, lineCount: 300001)), (true, false, false));
      expect(limits(ofSize(50 * mega)), (true, false, false));
      expect(limits(ofSize(50 * mega + 1)), (true, true, false));
      expect(limits(ofSize(256 * mega)), (true, true, false));
      expect(limits(ofSize(256 * mega + 1)), (true, true, true));
      expect(
        limits(ofSize(256 * mega + 1, lineCount: 300001, optimizes: false)),
        (false, true, false),
      );
    });

    test('keeps a huge text from being copied', () {
      final model = ofSize(256 * mega + 1);
      expect(model.getValue, throwsA(isA<BugIndicatingError>()));
      expect(model.getLinesContent, throwsA(isA<BugIndicatingError>()));
      expect(model.isDominatedByLongLines(), isFalse);
    });

    test('says whether most of the text is in long lines', () {
      final long = 'a' * 10000;
      expect(create(long).isDominatedByLongLines(), isTrue);
      expect(create('a' * 9999).isDominatedByLongLines(), isFalse);
      final short = 'a' * 5000;
      expect(create('$long\n$short').isDominatedByLongLines(), isTrue);
      expect(create('$long\n$short\n$short').isDominatedByLongLines(), isFalse);
      final shorter = 'a' * 4999;
      expect(
        create('$long\n$short\n$shorter').isDominatedByLongLines(),
        isTrue,
      );
    });

    test('gives a snapshot the mark of the encoding only if asked', () {
      final model = create('\uFEFFa');
      expect(model.createSnapshot().read(), 'a');
      expect(model.createSnapshot(preserveBom: true).read(), '\uFEFFa');
    });

    test('reads a snapshot in parts of 64 KB at least', () {
      final model = create('');
      // Each edit is a piece of its own.
      for (var i = 0; i < 100; i++) {
        model.applyEdits([replace(1, 1, 1, 1, 'a' * 1024)]);
      }
      final snapshot = model.createSnapshot();
      model.setValue('');
      expect(snapshot.read(), 'a' * 64 * 1024);
      expect(snapshot.read(), 'a' * 36 * 1024);
      expect(snapshot.read(), isNull);
      expect(snapshot.read(), isNull);
    });
  });

  group('language', () {
    test('changes with its events, and not for the same one', () {
      final model = create('a');
      final log = <String>[];
      model
        ..onDidChangeLanguage.hear(
          (event) => log.add(
            '${event.oldLanguage} ${event.newLanguage} ${event.source}',
          ),
        )
        ..onDidChangeLanguageConfiguration.hear((_) => log.add('config'))
        ..onDidChangeTokens.hear((_) => log.add('tokens'))
        ..setLanguage('plaintext')
        ..setLanguage('dart')
        ..setLanguage('js', 'user');
      expect(model.languageId, 'js');
      expect(model.getLanguageIdAtPosition(1, 1), 'js');
      expect(log, [
        ...['tokens', 'plaintext dart api', 'config'],
        ...['tokens', 'dart js user', 'config'],
      ]);
    });

    test('follows a selection until the next one', () {
      final model = create('a');
      final selection = _LanguageSelection('dart');
      addTearDown(selection.dispose);
      model.setLanguageSelection(selection);
      expect(model.languageId, 'dart');
      selection.change('js');
      expect(model.languageId, 'js');
      model.setLanguage('css');
      selection.change('html');
      expect(model.languageId, 'css');
      expect(selection.hasListeners, isFalse);
    });

    test('tells when its configuration changes', () {
      final configurations = TestLanguageConfigurationService();
      addTearDown(configurations.dispose);
      final model = create(
        'foo-bar',
        languageId: 'dart',
        languageConfigurationService: configurations,
      );
      var count = 0;
      model.onDidChangeLanguageConfiguration.hear((_) => count++);
      expect(model.getWordAtPosition(const Position(1, 2))!.word, 'foo');
      final registrations = [
        configurations.register('js', const LanguageConfiguration()),
      ];
      expect(count, 0);
      registrations.add(
        configurations.register(
          'dart',
          LanguageConfiguration(wordPattern: RegExp('[a-z-]+')),
        ),
      );
      expect(count, 1);
      expect(model.getWordAtPosition(const Position(1, 2))!.word, 'foo-bar');
      for (final registration in registrations) {
        registration.dispose();
      }
    });

    test('gives the word up to a position', () {
      final model = create('foo bar  ');
      (String, int, int) until(int column) {
        final word = model.getWordUntilPosition(Position(1, column));
        return (word.word, word.startColumn, word.endColumn);
      }

      expect(until(6), ('b', 5, 6));
      expect(until(8), ('bar', 5, 8));
      expect(until(9), ('', 9, 9));
    });
  });

  group('signs in the margin', () {
    ModelDecorationOptions options({String? sign}) =>
        ModelDecorationOptions(description: 'test', glyphMarginClassName: sign);
    ModelDeltaDecoration at(int line, {String? sign}) => ModelDeltaDecoration(
      range: Range(line, 1, line, 1),
      options: options(sign: sign),
    );

    test('it knows whether there is one', () {
      final model = create('a\nb');
      expect(model.hasMarginDecorations, isFalse);
      model.deltaDecorations([], [at(1)]);
      expect(model.hasMarginDecorations, isFalse);

      final ids = model.deltaDecorations([], [at(1, sign: 'x')]);
      expect(model.hasMarginDecorations, isTrue);
      model.deltaDecorations(ids, []);
      expect(model.hasMarginDecorations, isFalse);
    });

    test('a decoration can get one and lose it', () {
      final model = create('a\nb');
      final [id] = model.deltaDecorations([], [at(1)]);
      void change({String? sign}) => model.changeDecorations(
        (accessor) => accessor.changeDecorationOptions(id, options(sign: sign)),
      );

      change(sign: 'x');
      expect(model.hasMarginDecorations, isTrue);
      change(sign: 'y');
      expect(model.hasMarginDecorations, isTrue);
      change();
      expect(model.hasMarginDecorations, isFalse);
    });

    test('they have another version only when one can stand elsewhere', () {
      final model = create('a\nb');
      bool changes(Range range, String text) {
        final before = model.marginDecorationsVersion;
        model.applyEdits([SingleEditOperation(range: range, text: text)]);
        return model.marginDecorationsVersion != before;
      }

      expect(
        changes(const Range(1, 1, 1, 1), '\n'),
        isFalse,
        reason: 'no sign',
      );
      model.deltaDecorations([], [at(2, sign: 'x')]);
      expect(
        changes(const Range(1, 1, 1, 1), 'c'),
        isFalse,
        reason: 'a letter',
      );
      expect(
        changes(const Range(1, 1, 1, 1), '\n'),
        isTrue,
        reason: 'a new line',
      );
      expect(
        changes(const Range(1, 1, 2, 1), ''),
        isTrue,
        reason: 'one line less',
      );
    });
  });

  test('decorations of the overview ruler have another version when one comes, goes, '
      'changes or can stand elsewhere', () {
    final model = create('a\nb\nc');
    ModelDecorationOptions options([String? color]) => ModelDecorationOptions(
      description: 'test',
      overviewRuler: color == null
          ? null
          : ModelDecorationOverviewRulerOptions(
              color: FixedDecorationColor(.fromHex(color)),
            ),
    );
    ModelDeltaDecoration at(int line, [String? color]) => ModelDeltaDecoration(
      range: Range(line, 1, line, 1),
      options: options(color),
    );
    bool changes(void Function() change) {
      final before = model.overviewRulerDecorationsVersion;
      change();
      return model.overviewRulerDecorationsVersion != before;
    }

    bool changesByEdit(Range range, String text) => changes(
      () => model.applyEdits([SingleEditOperation(range: range, text: text)]),
    );

    var ids = <String>[];
    expect(changes(() => model.deltaDecorations([], [at(1)])), isFalse);
    expect(
      changes(() => ids = model.deltaDecorations([], [at(2, '#ff0000')])),
      isTrue,
      reason: 'it comes',
    );
    void change(ModelDecorationOptions options) => model.changeDecorations(
      (accessor) => accessor.changeDecorationOptions(ids.single, options),
    );
    expect(changes(() => change(options('#0000ff'))), isTrue, reason: 'color');
    expect(
      changes(
        () => model.changeDecorations(
          (accessor) =>
              accessor.changeDecoration(ids.single, const Range(3, 1, 3, 1)),
        ),
      ),
      isTrue,
      reason: 'it is moved',
    );
    expect(changesByEdit(const Range(1, 1, 1, 1), 'x'), isFalse);
    expect(changesByEdit(const Range(1, 1, 1, 1), '\n'), isTrue);
    expect(changesByEdit(const Range(1, 1, 2, 1), ''), isTrue);
    // The second one ends first when both begin at the same place.
    model.setValue('abcdefgh');
    ModelDeltaDecoration part(int from, int to) => ModelDeltaDecoration(
      range: Range(1, from, 1, to),
      options: options('#ff0000'),
    );
    ids = model.deltaDecorations([], [part(3, 8), part(4, 5)]);
    List<String> order() => [
      for (final it in model.getOverviewRulerDecorations()) it.id,
    ];
    expect(changesByEdit(const Range(1, 4, 1, 4), 'x'), isFalse);
    expect(changesByEdit(const Range(1, 1, 1, 2), ''), isFalse);
    expect(order(), ids);
    expect(changesByEdit(const Range(1, 2, 1, 6), ''), isTrue);
    expect(order(), ids.reversed);
    model.deltaDecorations([ids.last], []);
    ids = [ids.first];
    expect(changes(() => change(options())), isTrue, reason: 'it goes');
    expect(changes(() => model.setValue('a')), isTrue);
  });

  group('attached editors', () {
    test('are counted, with an event for the first and the last', () {
      final model = create('');
      final log = <bool>[];
      model.onDidChangeAttached.hear((_) => log.add(model.isAttachedToEditor));
      expect(model.isAttachedToEditor, isFalse);
      final views = [model.onBeforeAttached(), model.onBeforeAttached()];
      expect(model.attachedEditorCount, 2);
      expect(log, [true]);
      model.onBeforeDetached(views.first);
      expect(model.isAttachedToEditor, isTrue);
      expect(log, [true]);
      model.onBeforeDetached(views.last);
      expect(model.attachedEditorCount, 0);
      expect(log, [true, false]);
    });
  });

  test('has listeners as long as one of its events has one', () {
    final model = create('');
    for (final (name, event) in <(String, Event<Object?>)>[
      ('onWillDispose', model.onWillDispose),
      ('onDidChangeDecorations', model.onDidChangeDecorations),
      ('onDidChangeLanguage', model.onDidChangeLanguage),
      (
        'onDidChangeLanguageConfiguration',
        model.onDidChangeLanguageConfiguration,
      ),
      ('onDidChangeTokens', model.onDidChangeTokens),
      ('onDidChangeOptions', model.onDidChangeOptions),
      ('onDidChangeAttached', model.onDidChangeAttached),
      ('onDidChangeLineHeight', model.onDidChangeLineHeight),
      ('onDidChangeFont', model.onDidChangeFont),
      ('onDidChangeContent', model.onDidChangeContent),
    ]) {
      expect(model.hasListeners, isFalse, reason: name);
      final subscription = event.listen((_) {});
      expect(model.hasListeners, isTrue, reason: name);
      subscription.dispose();
    }
  });

  group('dispose', () {
    test('tells first, and then the model has no text', () {
      final model = createTextModel('a');
      final log = <Object>[];
      model
        ..onWillDispose.hear((_) {
          log.add((model.getValue(), model.isDisposed));
          model.setValue('b');
        })
        ..onDidChangeContent.hear((_) => log.add('content'));
      expect(model.hasListeners, isTrue);
      model.dispose();
      // Nobody hears of a change while the model goes.
      expect(log, [('a', false)]);
      expect((model.isDisposed, model.hasListeners), (true, false));
      expect(model.mightContainNonBasicAscii, isFalse);
      for (final read in <Object? Function()>[
        model.getValue,
        () => model.versionId,
        () => model.options,
        () => model.textBuffer,
        () => model.lineCount,
        () => model.validatePosition(const Position(1, 1)),
        () => model.setValue(''),
      ]) {
        expect(read, throwsA(isA<BugIndicatingError>()));
      }
    });

    test('ends the listening to the selection of a language', () {
      final selection = _LanguageSelection('dart');
      createTextModel('')
        ..setLanguageSelection(selection)
        ..dispose();
      expect(selection.hasListeners, isFalse);
      selection.dispose();
    });
  });

  test('has a number and an address of its own', () {
    final a = create('');
    final b = create('');
    expect(a.id, startsWith(r'$model'));
    expect(a.id, isNot(b.id));
    expect('${a.uri}', isNot('${b.uri}'));
    final uri = ResourceUri.parse('file:///a');
    final c = createTextModel('', uri: uri, isForSimpleWidget: true);
    expect((c.uri, c.isForSimpleWidget), (uri, true));
    expect(a.isForSimpleWidget, isFalse);
    c.dispose();
  });

  test('compares its text with another buffer', () {
    final model = create('a\nb');
    expect(model.equalsTextBuffer(create('a\nb').textBuffer), isTrue);
    expect(model.equalsTextBuffer(create('a\nc').textBuffer), isFalse);
  });

  group('the parts of the text', () {
    test('answer for a language without a tokenizer', () {
      final model = create('ab');
      final tokens = model.tokenization;
      expect(tokens.hasTokens, isFalse);
      final line = tokens.getLineTokens(1);
      expect((line.lineContent, line.count), ('ab', 1));
      expect(line.getLanguageId(0), 'plaintext');
      tokens
        ..forceTokenization(1)
        ..tokenizeIfCheap(1);
      expect(tokens.hasAccurateTokensForLine(1), isTrue);
      expect(tokens.isCheapToTokenize(1), isTrue);
      expect(tokens.tokenizeLinesAt(1, ['a']), isNull);
      expect(tokens.hasCompleteSemanticTokens, isFalse);
      expect(tokens.hasSomeSemanticTokens, isFalse);
      final ranges = <Object>[];
      model.onDidChangeTokens.hear((event) => ranges.addAll(event.ranges));
      tokens.resetTokenization();
      expect(ranges, [(fromLineNumber: 1, toLineNumber: 1)]);
    });

    test('tell that the tokenizer of the language has changed', () {
      final model = create('a\nb');
      final events = <ModelTokensChangedEvent>[];
      model.onDidChangeTokens.hear(events.add);
      tokenizationRegistry.handleChange(['other']);
      expect(events, isEmpty);
      tokenizationRegistry.handleChange(['other', 'plaintext']);
      expect(events.single.semanticTokensApplied, isFalse);
      expect(events.single.ranges, [(fromLineNumber: 1, toLineNumber: 2)]);
    });

    test('find no brackets in a language that has none', () {
      final configurations = TestLanguageConfigurationService();
      addTearDown(configurations.dispose);
      final registrations = [
        configurations.register(
          'brackets',
          const LanguageConfiguration(brackets: [(open: '(', close: ')')]),
        ),
        configurations.register(
          'colors',
          const LanguageConfiguration(
            colorizedBracketPairs: [(open: '(', close: ')')],
          ),
        ),
      ];
      for (final registration in registrations) {
        addTearDown(registration.dispose);
      }
      final model = create(
        '()',
        languageId: 'none',
        languageConfigurationService: configurations,
      );
      final brackets = model.bracketPairs;
      const position = Position(1, 1);
      const range = Range(1, 1, 1, 3);
      expect(brackets.getBracketPairsInRange(range).toList(), isEmpty);
      expect(
        brackets.getBracketPairsInRangeWithMinIndentation(range).toList(),
        isEmpty,
      );
      expect(brackets.getBracketsInRange(range).toList(), isEmpty);
      expect(brackets.hasUnmatchedClosingBracketAfter(position, '('), isFalse);
      expect(brackets.findMatchingBracketUp('(', position), isNull);
      expect(brackets.findPrevBracket(position), isNull);
      expect(brackets.findNextBracket(position), isNull);
      expect(brackets.findEnclosingBrackets(position), isNull);
      expect(brackets.matchBracket(position), isNull);
      model.setLanguage('brackets');
      expect(brackets.matchBracket(position), (
        const Range(1, 1, 1, 2),
        const Range(1, 2, 1, 3),
      ));
    });
  });
}

late DisposableStore _subscriptions;

extension<T> on Event<T> {
  /// Listens until the end of the test.
  void hear(void Function(T) listener) => _subscriptions.add(listen(listener));
}

String _describe(ModelRawChange change) => switch (change) {
  ModelRawFlush() => 'flush',
  ModelRawEolChanged() => 'eol',
  ModelRawLineChanged() =>
    'changed ${change.lineNumber} ${change.lineNumberPostEdit}',
  ModelRawLinesDeleted() =>
    'deleted ${change.fromLineNumber}-${change.toLineNumber} '
        '${change.lastUntouchedLinePostEdit}',
  ModelRawLinesInserted() =>
    'inserted ${change.fromLineNumber} ${change.fromLineNumberPostEdit} '
        '${change.count}',
};

class _ViewModel(final String _name, final void Function(String) _told)
    implements IViewModel {
  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) => _told(_name);

  @override
  void emitFollowedChanges() {}

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) =>
      _told('$_name emit');
}

/// Says what the text calls, with the version.
class _LoggingViewModel(final void Function(String) _told)
    implements IViewModel {
  static int _versionOf(ModelContentOrInjectedTextChangedEvent event) =>
      (event as InternalModelContentChangeEvent).contentChangedEvent.versionId;

  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) => _told('follows ${_versionOf(event)}');

  @override
  void emitFollowedChanges() => _told('tells');

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) =>
      _told(switch (event) {
        ModelSelectionsRestoredEvent(:final selections, :final isUndoing) =>
          'emits ${isUndoing ? 'undo' : 'redo'} $selections',
        _ => 'emits ${_versionOf(event)}',
      });
}

/// Counts the lines of a model by its events, as the layout of a view does.
class _LineCounter(var int count) implements IViewModel {
  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {
    final raw =
        (event as InternalModelContentChangeEvent).rawContentChangedEvent;
    for (final change in raw.changes) {
      if (change is ModelRawLinesInserted) {
        count += change.count;
      } else if (change is ModelRawLinesDeleted) {
        count -= change.toLineNumber - change.fromLineNumber + 1;
      }
    }
  }

  @override
  void emitFollowedChanges() {}

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) {}
}

class _RawViewModel(final void Function(ModelRawContentChangedEvent) _told)
    implements IViewModel {
  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) => _told((event as InternalModelContentChangeEvent).rawContentChangedEvent);

  @override
  void emitFollowedChanges() {}

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) {}
}

class _Snapshot(final List<String> _parts) implements ITextSnapshot {
  @override
  String? read() => _parts.isEmpty ? null : _parts.removeAt(0);
}

class _LanguageSelection(@override var String languageId)
    implements ILanguageSelection {
  final _onDidChange = Emitter<String>();

  @override
  Event<String> get onDidChange => _onDidChange.event;

  bool get hasListeners => _onDidChange.hasListeners;

  void change(String languageId) {
    this.languageId = languageId;
    _onDidChange.fire(languageId);
  }

  void dispose() => _onDidChange.dispose();
}

/// Makes a buffer that only knows how large its text is.
class _FakeFactory(final int _length, final int _lineCount)
    implements ITextBufferFactory {
  @override
  ITextBuffer create(DefaultEndOfLine defaultEol) =>
      _FakeBuffer(_length, _lineCount);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBuffer(final int _length, @override final int lineCount)
    implements ITextBuffer {
  @override
  int getLineLength(int lineNumber) => lineNumber == lineCount ? 5 : 0;

  @override
  int getValueLengthInRange(
    Range range, [
    EndOfLinePreference eol = .textDefined,
  ]) => range == Range(1, 1, lineCount, 6) ? _length : 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
