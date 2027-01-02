import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_commands.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';
import 'suggest_items.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  late CodeEditor editor;
  late SuggestController controller;

  void create(
    String text,
    List<String> labels, {
    int? column,
    TabCompletion tabCompletion = .on,
    SuggestSelectionMode selectionMode = .always,
  }) {
    final features = LanguageFeatures();
    if (labels.isNotEmpty) {
      features.completion.register(
        const LanguageFilter(language: '*'),
        TestProvider.of([
          for (final label in labels)
            CompletionItem(
              label: label,
              kind: .method,
              insertText: label,
              documentation: const PlainText('more'),
            ),
        ]),
      );
    }
    editor = createWholeEditor(
      text,
      options: EditorOptions(
        tabCompletion: tabCompletion,
        suggest: EditorSuggestOptions(selectionMode: selectionMode),
      ),
      services: createTestServices(
        languageFeatures: features,
        contributions: const [
          SnippetController.contribution,
          SuggestController.contribution,
        ],
      ),
    );
    editor.viewModel.hasWidgetFocus = true;
    editor.position = Position(1, column ?? text.length + 1);
    controller = SuggestController.of(editor)!;
  }

  Future<void> trigger({bool isAuto = false}) async {
    controller.trigger(isAuto: isAuto);
    await pumpEventQueue();
  }

  void run(EditorCommand<void> command) => editor.runCommand(command.id);

  /// The commands for suggestions that can run now.
  List<String> enabled() => [
    for (final command in SuggestCommands.all)
      if (command.canRun(editor)) command.id,
  ];

  const openList = [
    'hideSuggestWidget',
    'toggleExplainMode',
    'toggleSuggestionFocus',
  ];
  const withFocus = [
    'acceptSelectedSuggestion',
    'acceptSelectedSuggestionOnEnter',
    'acceptAlternativeSelectedSuggestion',
    'toggleSuggestionDetails',
  ];
  const withoutFocus = ['focusSuggestion', 'focusAndAcceptSuggestion'];
  const moves = [
    'selectNextSuggestion',
    'selectNextPageSuggestion',
    'selectLastSuggestion',
    'selectPrevSuggestion',
    'selectPrevPageSuggestion',
    'selectFirstSuggestion',
  ];
  const alternatives = ['insertNextSuggestion', 'insertPrevSuggestion'];

  group('can run', () {
    test('without a list', () {
      // Nobody suggests something for a field.
      create('fo', ['foo']);
      final field = createTextModel('fo', isForSimpleWidget: true);
      addTearDown(field.dispose);
      editor
        ..setText(field)
        ..position = const Position(1, 3);
      expect(enabled(), ['insertBestCompletion']);
      create('fo', ['foo']);
      expect(enabled(), [
        'editor.action.triggerSuggest',
        'insertBestCompletion',
      ]);
      create('fo', ['foo'], column: 2);
      expect(enabled(), ['editor.action.triggerSuggest']);
      create('fo', ['foo'], tabCompletion: .off);
      expect(enabled(), ['editor.action.triggerSuggest']);
      editor.updateOptions(EditorOptions(readOnly: true));
      expect(enabled(), isEmpty);
    });

    test('with a list', () async {
      create('fo', ['foo', 'fob']);
      await trigger();
      expect(enabled(), unorderedEquals(openList + withFocus + moves));
      create('fo', ['foo']);
      await trigger();
      expect(enabled(), unorderedEquals(openList + withFocus));
      for (final labels in [
        ['foo'],
        ['foo', 'fob'],
      ]) {
        create('fo', labels, selectionMode: .never);
        await trigger(isAuto: true);
        expect(enabled(), unorderedEquals(openList + withoutFocus + moves));
      }
      create('fo', ['x']);
      await trigger();
      expect(controller.list.state, SuggestListState.empty);
      expect(enabled(), unorderedEquals(openList + withoutFocus + moves));
    });

    test('after Tab, with other items', () async {
      create('fo', ['foo', 'fob']);
      run(SuggestCommands.insertBest);
      await pumpEventQueue();
      expect(editor.text.getValue(), 'fob');
      final trigger = SuggestCommands.trigger.id;
      expect(enabled(), unorderedEquals([trigger, ...alternatives]));
      editor.updateOptions(EditorOptions(tabCompletion: .off));
      expect(enabled(), [trigger]);
      editor.updateOptions(EditorOptions(tabCompletion: .on));
      run(SuggestCommands.insertNext);
      expect(editor.text.getValue(), 'foo');
      run(SuggestCommands.insertPrevious);
      expect(editor.text.getValue(), 'fob');
      run(SuggestCommands.trigger as EditorCommand<void>);
      await pumpEventQueue();
      expect(enabled(), unorderedEquals(openList + withFocus));
    });

    test('nothing in an editor without suggestions', () {
      editor = createWholeEditor('fo', services: createTestServices());
      expect(enabled(), isEmpty);
    });
  });

  group('what they do', () {
    test('the parameters of two commands', () {
      for (final (json, isAuto) in [
        (null, false),
        ('auto', false),
        ({'auto': false}, false),
        ({'auto': 1}, false),
        ({'auto': true}, true),
      ]) {
        expect(
          SuggestCommands.trigger.parseArguments(json)?.arguments.isAuto,
          isAuto,
        );
      }
      for (final (json, fallback) in [
        (null, 'tab'),
        ({'fallback': 1}, 'tab'),
        ({'fallback': 'cursorLeft'}, 'cursorLeft'),
      ]) {
        expect(
          SuggestCommands.insertBest.parseArguments(json)?.arguments.fallback,
          fallback,
        );
      }
    });

    test('move the focus', () async {
      create('f', [for (var i = 10; i < 40; i++) 'f$i']);
      controller.list.visibleCount = 10;
      await trigger();
      int? after(EditorCommand<void> command) {
        run(command);
        return controller.list.focusedIndex;
      }

      expect(after(SuggestCommands.selectNext), 1);
      expect(after(SuggestCommands.selectPrevious), 0);
      expect(after(SuggestCommands.selectPrevious), 29);
      expect(after(SuggestCommands.selectFirst), 0);
      expect(after(SuggestCommands.selectLast), 29);
      expect(after(SuggestCommands.selectPreviousPage), 20);
      expect(after(SuggestCommands.selectFirst), 0);
      expect(after(SuggestCommands.selectNextPage), 9);
    });

    test('show more about an item', () async {
      create('fo', ['foo', 'fob']);
      await trigger();
      run(SuggestCommands.toggleDetails);
      expect(controller.list.areDetailsVisible, isTrue);
      run(SuggestCommands.toggleFocus);
      expect(controller.list.state, SuggestListState.details);
      run(SuggestCommands.toggleExplainMode);
      expect(controller.list.isExplaining, isTrue);
      run(SuggestCommands.hide);
      expect(controller.isVisible, isFalse);
    });

    test('insert, or replace the word', () async {
      const List<(EditorCommand<void>, SuggestSelectionMode, String, bool)>
      cases = [
        (SuggestCommands.acceptSelected, .always, 'fobo', true),
        (SuggestCommands.acceptSelectedOnEnter, .always, 'fobo', true),
        (SuggestCommands.acceptAlternative, .always, 'fob', false),
        (SuggestCommands.focusAndAccept, .never, 'fobo', true),
      ];
      for (final (command, selectionMode, text, hasOthers) in cases) {
        create('foo', ['foo', 'fob'], column: 3, selectionMode: selectionMode);
        await trigger(isAuto: selectionMode == .never);
        run(command);
        expect(editor.text.getValue(), text);
        expect(controller.hasAlternatives, hasOthers);
      }
    });
  });

  group('the keys', () {
    final previous = operatingSystem;
    tearDown(() => operatingSystem = previous);

    /// The keys that have a command for suggestions now.
    Map<String, String> keys() => {
      for (final key in {
        for (final it in SuggestCommands.keyBindings) ...[
          ...it.keys,
          ...?it.mac,
        ],
      })
        if (findKeyBinding(editor.services.keyBindings, key, editor)?.command
            case final command? when SuggestCommands.all.contains(command))
          [
            if (key.winCtrl) 'winCtrl',
            if (key.ctrlCmd) 'ctrlCmd',
            if (key.shift) 'shift',
            if (key.alt) 'alt',
            key.key.name,
          ].join('+'): command.id,
    };

    for (final system in OperatingSystem.values) {
      final isMac = system == .macintosh;
      final space = isMac ? 'winCtrl' : 'ctrlCmd';

      test('on ${system.name}', () async {
        operatingSystem = system;
        create('fo', ['foo', 'fob']);
        expect(keys(), {
          '$space+space': 'editor.action.triggerSuggest',
          if (isMac) 'alt+escape': 'editor.action.triggerSuggest',
          'ctrlCmd+keyI': 'editor.action.triggerSuggest',
          'tab': 'insertBestCompletion',
        });

        await trigger();
        final all = {
          'escape': 'hideSuggestWidget',
          'shift+escape': 'hideSuggestWidget',
          'downArrow': 'selectNextSuggestion',
          'ctrlCmd+downArrow': 'selectNextSuggestion',
          if (isMac) 'winCtrl+keyN': 'selectNextSuggestion',
          'pageDown': 'selectNextPageSuggestion',
          'ctrlCmd+pageDown': 'selectNextPageSuggestion',
          'upArrow': 'selectPrevSuggestion',
          'ctrlCmd+upArrow': 'selectPrevSuggestion',
          if (isMac) 'winCtrl+keyP': 'selectPrevSuggestion',
          'pageUp': 'selectPrevPageSuggestion',
          'ctrlCmd+pageUp': 'selectPrevPageSuggestion',
          'ctrlCmd+slash': 'toggleExplainMode',
          '$space+alt+space': 'toggleSuggestionFocus',
        };
        expect(keys(), {
          ...all,
          'tab': 'acceptSelectedSuggestion',
          'enter': 'acceptSelectedSuggestion',
          'shift+enter': 'acceptAlternativeSelectedSuggestion',
          'shift+tab': 'acceptAlternativeSelectedSuggestion',
          '$space+space': 'toggleSuggestionDetails',
          'ctrlCmd+keyI': 'toggleSuggestionDetails',
        });

        create('fo', ['foo', 'fob'], selectionMode: .never);
        await trigger(isAuto: true);
        expect(keys(), {
          ...all,
          '$space+space': 'focusSuggestion',
          'ctrlCmd+keyI': 'focusSuggestion',
        });

        create('fo', ['foo', 'fob']);
        run(SuggestCommands.insertBest);
        await pumpEventQueue();
        expect(keys()['tab'], 'insertNextSuggestion');
        expect(keys()['shift+tab'], 'insertPrevSuggestion');
      });
    }

    test('come before those of a snippet', () async {
      create('', ['foo', 'fob']);
      editor
          .getContribution(SnippetController.contribution)!
          .insert(r'${1:fo} ${2:bar}');
      await trigger();
      expect(keys()['tab'], 'acceptSelectedSuggestion');
      expect(
        {for (final it in SuggestCommands.keyBindings) it.weight},
        {KeyBindingWeight.editorContrib, 190},
      );
    });

    test('hold in the details too where that makes sense', () async {
      create('fo', ['foo', 'fob']);
      await trigger();
      expect(
        [
          for (final it in SuggestCommands.keyBindings)
            if (it.whileInWidget) it.command,
        ],
        [SuggestCommands.toggleExplainMode],
      );
    });

    test('Enter asks whether it takes an item, also without suggestions', () {
      editor = createWholeEditor('fo', services: createTestServices());
      final enter = SuggestCommands.keyBindings.singleWhere(
        (it) => it.when != null,
      );
      expect(enter.when!(editor), isFalse);
    });
  });
}
