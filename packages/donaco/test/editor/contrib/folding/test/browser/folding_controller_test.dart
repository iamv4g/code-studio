import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_decorations.dart';
import 'package:donaco/view.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/timers.dart';
import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';

class _Provider(
  final ProviderResult<List<FoldingRange>> Function(CancellationToken token)
  _answer,
) with FoldingRangeProviderDefaults {
  int calls = 0;

  final _onDidChange = Emitter<void>();

  @override
  Event<void> get onDidChange => _onDidChange.event;

  void change() => _onDidChange.fire(null);

  @override
  ProviderResult<List<FoldingRange>> provideFoldingRanges(
    ITextModel model,
    CancellationToken token,
  ) {
    calls++;
    return _answer(token);
  }
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  late EditorServices services;

  setUp(
    () => services = createTestServices(
      contributions: const [FoldingController.contribution],
    ),
  );

  /// Three regions: from line 1 to 4, from 2 to 3, and from 5 to 6.
  const text = 'a\n  b\n    c\n  d\ne\n  f';

  CodeEditor create(
    String text, {
    EditorOptions? options,
    int linesInView = 10,
  }) => createWholeEditor(
    text,
    services: services,
    options: options,
    linesInView: linesInView,
  );

  FoldingController foldingOf(CodeEditor editor) =>
      editor.getContribution(FoldingController.contribution)!;

  /// The regions that the editor shows, with `+` for one that is folded. It does not make
  /// the editor look at the text.
  List<String> shownIn(CodeEditor editor) => [
    for (final ModelDecoration(:range, :options)
        in editor.text.getAllDecorations(ownerId: editor.id))
      if (options.description.startsWith('folding-'))
        '${options.afterContentClassName == null ? '-' : '+'} '
            '${range.startLineNumber} to ${range.endLineNumber}',
  ];

  List<int> hiddenIn(CodeEditor editor) => [
    for (var line = 1; line <= editor.text.lineCount; line++)
      if (!editor.viewModel.coordinatesConverter.modelPositionIsVisible(
        Position(line, 1),
      ))
        line,
  ];

  CommandStatus run(
    CodeEditor editor,
    EditorCommand<Object?> command, [
    Object? json,
  ]) => services.commands.execute(command.id, editor, json).status;

  _Provider register(
    ProviderResult<List<FoldingRange>> Function(CancellationToken token) answer,
  ) {
    final provider = _Provider(answer);
    final registration = services.languageFeatures.foldingRange.register(
      const LanguageFilter(language: '*'),
      provider,
    );
    addTearDown(registration.dispose);
    return provider;
  }

  group('The regions', () {
    test(
      'are there when nothing else is to be done, and then nothing runs',
      () {
        withTimers((timers) {
          final editor = create(text);
          expect(shownIn(editor), isEmpty);
          timers.elapse(0);
          expect(shownIn(editor), ['- 1 to 4', '- 2 to 3', '- 5 to 6']);
          expect(timers.activeCount, 0);
        });
      },
    );

    test('are looked for 200 ms after the last edit', () {
      withTimers((timers) {
        final editor = create('a\nb');
        timers.elapse(0);
        editor.edit([.insert(const Position(2, 1), ' ')]);
        timers.elapse(199);
        editor.edit([.insert(const Position(2, 1), ' ')]);
        timers.elapse(199);
        expect(shownIn(editor), isEmpty);
        timers.elapse(1);
        expect(shownIn(editor), ['- 1 to 2']);
        expect(timers.activeCount, 0);
      });
    });

    test('are looked for at once by a command', () {
      withTimers((timers) {
        final editor = create('a\nb');
        timers.elapse(0);
        editor.edit([.insert(const Position(2, 1), ' ')]);
        run(editor, FoldingCommands.foldAll);
        expect(hiddenIn(editor), [2]);
        // The look that was to come is not needed. The view model tells its lines.
        expect(timers.activeCount, 1);
        timers.elapse(0);
        expect(timers.activeCount, 0);
      });
    });

    test('follow the size of a tab', () {
      withTimers((timers) {
        final editor = create('   a\n\tb');
        editor.text.updateOptions(tabSize: 3);
        timers.elapse(0);
        expect(shownIn(editor), isEmpty);
        editor.text.updateOptions(tabSize: 4);
        timers.elapse(0);
        expect(shownIn(editor), ['- 1 to 2']);
      });
    });

    test('stay folded with another limit', () {
      withTimers((timers) {
        final editor = create('$text\n${'a\n b\n' * 20}');
        timers.elapse(0);
        editor.selection = const Selection(1, 1, 1, 1);
        run(editor, FoldingCommands.fold);
        editor.updateOptions(EditorOptions(foldingMaximumRegions: 10));
        timers.elapse(0);
        expect(shownIn(editor), hasLength(10));
        expect(shownIn(editor).first, '+ 1 to 4');
        expect(foldingOf(editor).limit.limited, 10);
      });
    });

    test('are not there for a text that is too large', () {
      withTimers((timers) {
        final editor = create('a\n${' b' * (11 * 1024 * 1024)}');
        expect(editor.text.isTooLargeForTokenization, true);
        timers.elapse(0);
        expect(shownIn(editor), isEmpty);
        expect(foldingOf(editor).getModel(), null);
        expect(run(editor, FoldingCommands.foldAll), CommandStatus.ran);
      });
    });
  });

  group('With the option off', () {
    test('all lines are shown, and no command runs', () {
      withTimers((timers) {
        final editor = create(text);
        run(editor, FoldingCommands.foldAll);
        expect(hiddenIn(editor), [2, 3, 4, 6]);
        editor.updateOptions(EditorOptions(folding: false));
        expect(hiddenIn(editor), isEmpty);
        expect(shownIn(editor), isEmpty);
        timers.elapse(0);
        expect(timers.activeCount, 0);
        for (final command in FoldingCommands.all) {
          expect(run(editor, command), CommandStatus.disabled);
        }

        editor.updateOptions(EditorOptions(folding: true));
        timers.elapse(0);
        expect(shownIn(editor), ['- 1 to 4', '- 2 to 3', '- 5 to 6']);
      });
    });

    test('nobody is asked, also not about another text', () {
      withTimers((timers) {
        final provider = register((_) => null);
        final editor = create(text, options: EditorOptions(folding: false));
        final other = services.createText(text);
        addTearDown(other.dispose);
        editor.setText(other);
        timers.elapse(1000);
        expect(provider.calls, 0);
        editor.updateOptions(EditorOptions(folding: true));
        timers.elapse(0);
        expect(provider.calls, 1);
        expect(shownIn(editor), hasLength(3));
      });
    });
  });

  group('A provider', () {
    test('that answers late is waited for by a command', () async {
      final answers = Completer<List<FoldingRange>>();
      register((_) => answers.future);
      final editor = create('a\nb\nc');
      final execution = services.commands.execute(
        FoldingCommands.foldAll.id,
        editor,
      );
      expect(hiddenIn(editor), isEmpty);
      answers.complete(const [FoldingRange(1, 2)]);
      await execution.completion;
      expect(hiddenIn(editor), [2]);
    });

    test('is not heard about a text that has changed', () async {
      final answers = Completer<List<FoldingRange>>();
      final tokens = <CancellationToken>[];
      final provider = register((token) {
        tokens.add(token);
        return answers.future;
      });
      final editor = create('a\nb\nc');
      final execution = services.commands.execute(
        FoldingCommands.foldAll.id,
        editor,
      );
      editor.edit([.insert(const Position(1, 1), 'x\n')]);
      expect(tokens.single.isCancellationRequested, true);
      answers.complete(const [FoldingRange(1, 2)]);
      await execution.completion;
      expect(hiddenIn(editor), isEmpty);
      expect(shownIn(editor), isEmpty);

      await foldingOf(editor).getModel();
      expect(provider.calls, 2);
      expect(shownIn(editor), ['- 1 to 2']);
    });

    test('that comes while another one is waited for answers '
        'the command that waits', () async {
      final late = Completer<List<FoldingRange>>();
      register((_) => late.future);
      final editor = create('a\nb\nc');
      final execution = services.commands.execute(
        FoldingCommands.foldAll.id,
        editor,
      );
      final other = register((_) async => const [FoldingRange(1, 3)]);
      late.complete(const [FoldingRange(1, 2)]);
      await execution.completion;
      expect(other.calls, 1);
      expect(hiddenIn(editor), [2, 3]);
    });

    test('is not heard by an editor that has ended', () async {
      final answers = Completer<List<FoldingRange>>();
      register((_) => answers.future);
      final editor = create('a\nb\nc');
      final model = foldingOf(editor).getModel();
      editor.dispose();
      answers.complete(const [FoldingRange(1, 2)]);
      expect(await model, null);
    });

    test('that has changed is asked again after a pause', () {
      withTimers((timers) {
        var end = 2;
        final provider = register((_) => [FoldingRange(1, end)]);
        final editor = create('a\nb\nc');
        timers.elapse(0);
        end = 3;
        provider
          ..change()
          ..change();
        timers.elapse(199);
        expect(shownIn(editor), ['- 1 to 2']);
        timers.elapse(1);
        expect(shownIn(editor), ['- 1 to 3']);
        expect(provider.calls, 2);
      });
    });

    test('that comes before the first look is asked', () {
      withTimers((timers) {
        final editor = create('a\nb\nc');
        final provider = register((_) => const [FoldingRange(1, 2)]);
        timers.elapse(0);
        expect(provider.calls, 1);
        expect(shownIn(editor), ['- 1 to 2']);
      });
    });

    test('that changes while it is asked is asked again after a pause', () {
      withTimers((timers) {
        late final _Provider provider;
        final late = Completer<List<FoldingRange>>();
        provider = register((_) {
          if (provider.calls > 1) return const [FoldingRange(1, 3)];
          provider.change();
          return late.future;
        });
        final editor = create('a\nb\nc');
        timers.elapse(0);
        late.complete(const [FoldingRange(1, 2)]);
        timers.elapse(199);
        expect(provider.calls, 1);
        timers.elapse(1);
        expect(provider.calls, 2);
        expect(shownIn(editor), ['- 1 to 3']);
        expect(timers.activeCount, 0);
      });
    });

    test('that changes whenever it is asked is asked once for a command', () {
      withTimers((timers) {
        late final _Provider provider;
        provider = register((_) {
          provider.change();
          return Future.value(const [FoldingRange(1, 2)]);
        });
        final editor = create('a\nb\nc');
        run(editor, FoldingCommands.foldAll);
        timers.elapse(199);
        expect(provider.calls, 1);
        timers.elapse(1);
        expect(provider.calls, 2);
      });
    });

    test('that edits the text while it is asked is asked again', () {
      withTimers((timers) {
        late final CodeEditor editor;
        late final _Provider provider;
        provider = register((_) {
          if (provider.calls == 1) {
            editor.edit([.insert(const Position(1, 1), 'x\n')]);
          }
          return [FoldingRange(1, editor.text.lineCount)];
        });
        editor = create('a\nb');
        timers.elapse(200);
        expect(provider.calls, 2);
        expect(shownIn(editor), ['- 1 to 3']);
      });
    });

    for (final (what, act) in <(String, void Function(CodeEditor))>[
      ('an edit', (editor) => editor.edit([.insert(const .new(1, 1), 'x')])),
      ('another text', (editor) => editor.setText(null)),
      (
        'folding is switched off',
        (editor) => editor.updateOptions(EditorOptions(folding: false)),
      ),
      ('the end of the editor', (editor) => editor.dispose()),
    ]) {
      test('that never answers holds no command after $what', () async {
        final never = Completer<List<FoldingRange>>();
        register((_) => never.future);
        final editor = create('a\nb\nc');
        final execution = services.commands.execute(
          FoldingCommands.foldAll.id,
          editor,
        );
        final model = foldingOf(editor).getModel();
        act(editor);
        await execution.completion;
        expect(await model, null);
      });
    }

    test('that never answers and is replaced holds no command', () async {
      final never = Completer<List<FoldingRange>>();
      final registration = services.languageFeatures.foldingRange.register(
        const LanguageFilter(language: '*'),
        _Provider((_) => never.future),
      );
      final editor = create('a\nb\nc');
      final execution = services.commands.execute(
        FoldingCommands.foldAll.id,
        editor,
      );
      registration.dispose();
      register((_) => const [FoldingRange(1, 3)]);
      await execution.completion;
      expect(hiddenIn(editor), [2, 3]);
    });

    test('that fails ends the command that waits', () async {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      final answers = Completer<List<FoldingRange>>();
      register((_) => answers.future);
      final editor = create('a\nb\nc');
      final execution = services.commands.execute(
        FoldingCommands.foldAll.id,
        editor,
      );
      answers.completeError(StateError('no regions'));
      await execution.completion;
      expect(errors, [isStateError]);
      expect(hiddenIn(editor), isEmpty);
    });

    test('can run a command while it is asked', () async {
      late final CodeEditor editor;
      late final CommandExecution execution;
      register((_) {
        execution = services.commands.execute(
          FoldingCommands.foldAll.id,
          editor,
        );
        return const [FoldingRange(1, 2)];
      });
      editor = create('a\nb\nc');
      foldingOf(editor).refresh();
      await execution.completion;
      expect(hiddenIn(editor), [2]);
    });

    test('of another language changes nothing', () {
      withTimers((timers) {
        final provider = register((_) => const [FoldingRange(1, 2)]);
        final editor = create('a\nb\nc');
        timers.elapse(0);
        final registration = services.languageFeatures.foldingRange.register(
          const LanguageFilter(language: 'other'),
          _Provider((_) => null),
        );
        addTearDown(registration.dispose);
        expect(timers.activeCount, 0);
        expect(shownIn(editor), ['- 1 to 2']);
        expect(provider.calls, 1);
      });
    });

    test('is asked after a pause that follows how long it took', () {
      Duration average(int last, int next) => averageDelay(
        Duration(milliseconds: last),
        Duration(milliseconds: next),
      );
      expect(average(200, 900), const Duration(microseconds: 433333));
      expect(average(900, 200), const Duration(microseconds: 666666));
      expect(average(200, 0), kMinFoldingDelay);
      expect(average(40000, 100000), const Duration(seconds: 40));
    });

    test('that is slow is asked less often', () async {
      var delay = const Duration(milliseconds: 900);
      final provider = register(
        (_) => Future.delayed(delay, () => const [FoldingRange(1, 2)]),
      );
      final editor = create('a\nb\nc');
      await foldingOf(editor).getModel();
      expect(provider.calls, 1);
      // The pause is now at least (2 * 200 + 900) / 3 ms.
      delay = Duration.zero;
      editor.edit([.insert(const Position(1, 1), 'x')]);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(provider.calls, 1);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(provider.calls, 2);
    });
  });

  group('A cursor', () {
    test('in lines that get folded goes to the end of the line above', () {
      final editor = create(text)..selection = const Selection(3, 2, 3, 2);
      run(editor, FoldingCommands.foldAll);
      expect(editor.selections, [const Selection(1, 2, 1, 2)]);
    });

    test('that gets into hidden lines unfolds them after 200 ms', () {
      withTimers((timers) {
        final editor = create(text);
        run(editor, FoldingCommands.foldAll);
        timers.elapse(0);
        expect(timers.activeCount, 0);
        editor.position = const Position(3, 1);
        timers.elapse(199);
        expect(hiddenIn(editor), [2, 3, 4, 6]);
        timers.elapse(1);
        expect(hiddenIn(editor), [6]);
        expect(editor.position, const Position(3, 1));
        expect(timers.activeCount, 0);
      });
    });

    test('that unfolds them is shown, if the editor is still there', () {
      withTimers((timers) {
        final long = 'a${'\n  b' * 50}';
        for (final ends in [false, true]) {
          final editor = create(long);
          run(editor, FoldingCommands.foldAll);
          timers.elapse(0);
          final revealed = RevealedRanges(editor);
          if (ends) {
            editor.onDidChangeDecorations.listen((_) => editor.dispose());
          }
          editor.position = const Position(40, 1);
          revealed.ranges.clear();
          timers.elapse(200);
          expect(editor.isDisposed, ends);
          expect([
            for (final (range, _, _, horizontally: _) in revealed.ranges) range,
          ], ends ? isEmpty : [const Range(40, 1, 40, 1)]);
        }
      });
    });

    test('that only passes them leaves them folded', () {
      withTimers((timers) {
        final editor = create(text);
        run(editor, FoldingCommands.foldAll);
        editor.position = const Position(3, 1);
        timers.elapse(100);
        editor.position = const Position(6, 1);
        timers.elapse(199);
        editor.position = const Position(1, 1);
        expect(timers.activeCount, 0);
        expect(hiddenIn(editor), [2, 3, 4, 6]);
      });
    });

    test('that types in a folded region unfolds it', () {
      withTimers((timers) {
        final editor = create(text);
        run(editor, FoldingCommands.foldAll);
        editor
          ..position = const Position(6, 1)
          ..edit([.insert(const Position(6, 1), 'x')]);
        timers.elapse(200);
        expect(hiddenIn(editor), [2, 3, 4]);
      });
    });
  });

  test(
    'The decorations of a text are left alone when another one is shown',
    () {
      final editor = create(text);
      final decorations = FoldingDecorations(editor, editor.text);
      expect(decorations.changeDecorations((_) => 1), 1);
      final other = services.createText('x');
      addTearDown(other.dispose);
      editor.setText(other);
      expect(decorations.changeDecorations((_) => 1), null);
      editor.setText(null);
      expect(decorations.changeDecorations((_) => 1), null);
    },
  );

  group('The state of the view', () {
    test('has what is folded', () {
      withTimers((timers) {
        final editor = create(text);
        final first = editor.text;
        final other = services.createText('x\n y');
        addTearDown(other.dispose);
        editor.selection = const Selection(2, 1, 2, 1);
        run(editor, FoldingCommands.fold);
        final state = editor.saveViewState();

        editor.setText(other);
        timers.elapse(0);
        expect(hiddenIn(editor), isEmpty);
        expect(shownIn(editor), ['- 1 to 2']);

        editor
          ..setText(first)
          ..restoreViewState(state);
        expect(hiddenIn(editor), [3]);
        expect(editor.selection, const Selection(2, 1, 2, 1));
        timers.elapse(200);
        expect(shownIn(editor), ['- 1 to 4', '+ 2 to 3', '- 5 to 6']);
        expect(timers.activeCount, 0);
      });
    });

    test('has nothing of it while it is off, '
        'and is no matter for an editor without it', () {
      final editor = create(text);
      run(editor, FoldingCommands.foldAll);
      final state = editor.saveViewState();
      expect(state.contributions, hasLength(1));
      editor.updateOptions(EditorOptions(folding: false));
      expect(editor.saveViewState().contributions, isEmpty);
      editor.restoreViewState(state);
      expect(hiddenIn(editor), isEmpty);

      final plain = createWholeEditor(
        text,
        services: createTestServices(contributions: const []),
      )..restoreViewState(state);
      expect(hiddenIn(plain), isEmpty);
    });

    test('knows that the imports were folded already', () {
      withTimers((timers) {
        register((_) => const [FoldingRange(1, 2, kind: .imports)]);
        final editor = create(
          'a\nb\nc',
          options: EditorOptions(foldingImportsByDefault: true),
        )..position = const Position(3, 1);
        timers.elapse(0);
        expect(hiddenIn(editor), [2]);
        run(editor, FoldingCommands.unfoldAll);
        final state = editor.saveViewState();
        final model = editor.text;
        final other = services.createText('');
        addTearDown(other.dispose);
        editor
          ..setText(other)
          ..setText(model)
          ..restoreViewState(state);
        timers.elapse(200);
        expect(hiddenIn(editor), isEmpty);
      });
    });
  });

  group('A listener', () {
    test('can fold when it hears of the number of regions', () async {
      final editor = create('a\n  b');
      CommandExecution? execution;
      addTearDown(
        foldingOf(editor).limit.onDidChange
            .listen(
              (_) => execution ??= services.commands.execute(
                FoldingCommands.foldAll.id,
                editor,
              ),
            )
            .dispose,
      );
      foldingOf(editor).refresh();
      await execution!.completion;
      expect(hiddenIn(editor), [2]);
    });

    test('that switches folding on while it is switched off gets one set '
        'of regions', () {
      withTimers((timers) {
        final editor = create('a\n  b');
        timers.elapse(0);
        var isOff = false;
        final listener = editor.onDidChangeDecorations.listen((_) {
          if (isOff) return;
          isOff = true;
          editor.updateOptions(EditorOptions(folding: true));
        });
        editor.updateOptions(EditorOptions(folding: false));
        listener.dispose();
        timers.elapse(200);
        expect(isOff, true);
        expect(shownIn(editor), ['- 1 to 2']);
        editor.updateOptions(EditorOptions(folding: false));
        timers.elapse(200);
        expect(shownIn(editor), isEmpty);
      });
    });

    test('that unfolds while lines are folded has the last word', () {
      final editor = create(text)..position = const Position(3, 1);
      final model = foldingOf(editor).getModel()! as FoldingModel;
      late final IDisposable subscription;
      subscription = editor.onDidChangeCursor.listen((_) {
        subscription.dispose();
        model.setCollapsedDown(isCollapsed: false);
      });
      model.setCollapsedDown(isCollapsed: true);
      expect(hiddenIn(editor), isEmpty);
      expect(shownIn(editor), ['- 1 to 4', '- 2 to 3', '- 5 to 6']);
    });

    test('can end the editor or show another text', () {
      for (final end in <void Function(CodeEditor)>[
        (editor) => editor.dispose(),
        (editor) {
          final other = services.createText('x');
          addTearDown(other.dispose);
          editor.setText(other);
        },
      ]) {
        final editor = create(text)..position = const Position(3, 1);
        late final IDisposable subscription;
        subscription = editor.onDidChangeCursor.listen((_) {
          subscription.dispose();
          end(editor);
        });
        run(editor, FoldingCommands.foldAll);
        if (!editor.isDisposed) expect(hiddenIn(editor), isEmpty);
      }
    });
  });

  group('A command', () {
    test('shows where the selection starts', () {
      final editor = create('${'x\n' * 50}a\n b', linesInView: 5);
      final revealed = RevealedRanges(editor);
      editor.position = const Position(52, 1);
      revealed.ranges.clear();
      run(editor, FoldingCommands.fold);
      expect(editor.position, const Position(51, 2));
      expect(revealed.ranges.last, (
        const Range(51, 2, 51, 2),
        VerticalRevealType.centerIfOutsideViewport,
        ScrollType.smooth,
        horizontally: true,
      ));
    });

    test('takes its arguments from JSON', () {
      final editor = create(text)..position = const Position(3, 1);
      expect(
        run(editor, FoldingCommands.fold, {'levels': 2, 'direction': 'up'}),
        CommandStatus.ran,
      );
      expect(shownIn(editor).take(2), ['+ 1 to 4', '- 2 to 3']);
      run(editor, FoldingCommands.unfold, {
        'selectionLines': [0],
      });
      expect(hiddenIn(editor), [3]);
      for (final json in [
        1,
        [1],
        {'levels': 'a'},
        {'levels': null},
        {'direction': null},
        {'selectionLines': null},
        {'direction': 1},
        {
          'selectionLines': ['a'],
        },
        {'selectionLines': 1},
      ]) {
        expect(
          run(editor, FoldingCommands.fold, json),
          CommandStatus.invalidArguments,
          reason: '$json',
        );
      }
    });
  });

  group('The mouse', () {
    /// Folds come with the letters in front: `a` is open and `A` folded.
    const nested = 'a\n  b\n    c\n  d\n    e\nf\n  g\nh\n  i';

    MouseTarget arrowAt(
      CodeEditor editor,
      int line, {
      double offset = 10,
      bool isBelow = false,
    }) => MarginTarget(
      .lineDecorations,
      mouseColumn: 1,
      range: Range(line, 1, line, 1),
      isAfterLines: isBelow,
      offset: editor.getOption(.layoutInfo).decorationsLeft.toDouble() + offset,
    );

    MouseTarget textAt(int line, int column, [int? endColumn]) => TextTarget(
      Position(line, column),
      mouseColumn: column,
      range: Range(line, column, line, endColumn ?? column),
      injectedText: null,
    );

    MouseTarget spaceBehind(int line, int column, {bool isOutside = false}) =>
        EmptyTarget(
          Position(line, column),
          mouseColumn: column + 10,
          isOutsideLines: isOutside,
        );

    MouseInput inputOf(
      MouseButton button, {
      bool shift = false,
      bool alt = false,
    }) => MouseInput(x: 0, y: 0, button: button, shiftKey: shift, altKey: alt);

    void click(
      CodeEditor editor,
      MouseTarget target, {
      MouseTarget? release,
      MouseButton button = .left,
      bool shift = false,
      bool alt = false,
    }) {
      final input = inputOf(button, shift: shift, alt: alt);
      editor.mouseEvents
        ..tellDown(input, () => target)
        ..tellUp(input, () => release ?? target);
    }

    /// The first lines of the regions that are folded.
    List<int> foldedIn(CodeEditor editor) => [
      for (final it in shownIn(editor))
        if (it.split(' ') case ['+', final line, ...]) int.parse(line),
    ];

    void withEditor(
      void Function(CodeEditor editor) body, {
      EditorOptions? options,
      String text = nested,
    }) => withTimers((timers) {
      final editor = create(text, options: options);
      timers.elapse(0);
      body(editor);
    });

    test('folds and unfolds with the arrow', () {
      withEditor((editor) {
        click(editor, arrowAt(editor, 2));
        expect(foldedIn(editor), [2]);
        expect(hiddenIn(editor), [3]);
        click(editor, arrowAt(editor, 2, offset: 6));
        expect(foldedIn(editor), isEmpty);
        // What is inside stays as it is.
        click(editor, arrowAt(editor, 1));
        expect(foldedIn(editor), [1]);
        click(editor, arrowAt(editor, 1));
        expect(foldedIn(editor), isEmpty);
      });
    });

    test('folds nothing beside the arrow', () {
      withEditor((editor) {
        click(editor, arrowAt(editor, 2, offset: 5.9));
        click(editor, arrowAt(editor, 3));
        click(editor, arrowAt(editor, 2), release: arrowAt(editor, 1));
        click(editor, arrowAt(editor, 2), release: textAt(2, 4));
        click(editor, textAt(2, 4), release: arrowAt(editor, 2));
        click(editor, arrowAt(editor, 2), button: .right);
        click(
          editor,
          const MarginTarget(
            .lineNumbers,
            mouseColumn: 1,
            range: Range(2, 1, 2, 1),
            isAfterLines: false,
            offset: 100,
          ),
        );
        expect(foldedIn(editor), isEmpty);
        // A button that is let go again counts no second time.
        click(editor, arrowAt(editor, 2));
        editor.mouseEvents.tellUp(inputOf(.left), () => arrowAt(editor, 2));
        expect(foldedIn(editor), [2]);
      });
    });

    test('does nothing below the text', () {
      withEditor((editor) {
        click(editor, arrowAt(editor, 8));
        // VS Code unfolds it.
        click(editor, arrowAt(editor, 8, isBelow: true));
        click(
          editor,
          arrowAt(editor, 8),
          release: arrowAt(editor, 8, isBelow: true),
        );
        expect(foldedIn(editor), [8]);
      });
    });

    test('folds first what is inside with Shift or the middle button', () {
      withEditor((editor) {
        click(editor, arrowAt(editor, 1), shift: true);
        expect(foldedIn(editor), [2, 4]);
        // Those that are hidden are not seen as folded.
        click(editor, arrowAt(editor, 1), button: .middle);
        expect(foldedIn(editor), [1]);
        click(editor, arrowAt(editor, 1), shift: true);
        expect(foldedIn(editor), isEmpty);
      });
    });

    test('folds what is beside it with Alt', () {
      withEditor((editor) {
        click(editor, arrowAt(editor, 2), alt: true);
        expect(foldedIn(editor), [4, 6, 8]);
        click(editor, arrowAt(editor, 4), alt: true);
        expect(foldedIn(editor), [4]);
        // Also with Shift
        click(editor, arrowAt(editor, 6), alt: true, shift: true);
        expect(foldedIn(editor), isEmpty);
      });
    });

    test('unfolds behind the end of a folded line', () {
      withEditor((editor) {
        click(editor, textAt(2, 4));
        expect(foldedIn(editor), isEmpty);
        click(editor, arrowAt(editor, 2));
        click(editor, textAt(2, 3, 4));
        click(editor, textAt(2, 4), release: textAt(2, 3));
        expect(foldedIn(editor), [2]);
        click(editor, textAt(2, 4));
        expect(foldedIn(editor), isEmpty);
      });
    });

    test('unfolds in the space behind the line only with the option', () {
      withEditor((editor) {
        click(editor, arrowAt(editor, 2));
        click(editor, spaceBehind(2, 4));
        expect(foldedIn(editor), [2]);
      });
      withEditor(options: EditorOptions(unfoldOnClickAfterEndOfLine: true), (
        editor,
      ) {
        click(editor, arrowAt(editor, 8));
        click(editor, spaceBehind(8, 2, isOutside: true));
        expect(foldedIn(editor), [8]);
        click(editor, spaceBehind(8, 2));
        expect(foldedIn(editor), isEmpty);
      });
    });

    test('shows the line that it folds', () {
      withEditor((editor) {
        final revealed = RevealedRanges(editor);
        click(editor, arrowAt(editor, 6));
        // Line 6 of the text
        expect(revealed.ranges, [
          (
            const Range(6, 1, 6, 1),
            VerticalRevealType.centerIfOutsideViewport,
            ScrollType.smooth,
            horizontally: true,
          ),
        ]);
      });
    });

    test('does nothing without folding, and after the text has gone', () {
      withEditor((editor) {
        click(editor, arrowAt(editor, 2));
        expect(shownIn(editor), isEmpty);
      }, options: EditorOptions(folding: false));
      withTimers((timers) {
        final editor = create(nested);
        timers.elapse(0);
        editor.mouseEvents.tellDown(inputOf(.left), () => arrowAt(editor, 2));
        final other = services.createText(text);
        editor.setText(other);
        timers.elapse(0);
        editor.mouseEvents.tellUp(inputOf(.left), () => arrowAt(editor, 2));
        expect(foldedIn(editor), isEmpty);
      });
    });
  });
}
