import 'package:donaco/donaco.dart';

import '../scenario.dart';
import 'code_editor.dart' show createEditorServices, editorTextOptions;
import 'find_model.dart';

/// Covers the commands of the find box: what they search for, where, which field gets
/// the keyboard and what is kept, while the text and the cursors change.
class FindControllerScenario extends Scenario {
  const FindControllerScenario();

  static const _commands = [
    ...['actions.find', 'actions.find', 'actions.findWithSelection'],
    ...['editor.actions.findWithArgs', 'editor.actions.findWithArgs'],
    ...['editor.action.startFindReplaceAction', 'closeFindWidget'],
    ...['editor.action.nextMatchFindAction', 'toggleFindInSelection'],
    ...['editor.action.nextMatchFindAction', 'toggleFindInSelection'],
    ...['editor.action.previousMatchFindAction', 'togglePreserveCase'],
    ...['editor.action.nextSelectionMatchFindAction', 'toggleFindRegex'],
    ...['editor.action.previousSelectionMatchFindAction'],
    ...['toggleFindCaseSensitive', 'toggleFindWholeWord'],
    ...['editor.action.replaceOne', 'editor.action.replaceOne'],
    ...['editor.action.replaceAll', 'editor.action.selectAllMatches'],
  ];

  @override
  String get name => 'findController';

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    String words(int max) =>
        [for (var i = rng.below(max); i > 0; i--) pick(FindModelScenario.words)]
            .join();
    Map<String, Object?> arguments() => {
      if (rng.below(2) == 0) 'searchString': pick(const ['foo', 'a', '', '.']),
      if (rng.below(4) == 0) 'replaceString': pick(const ['x', '', r'$1']),
      for (final name in const [
        ...['isRegex', 'matchWholeWord', 'isCaseSensitive', 'preserveCase'],
        'findInSelection',
      ])
        if (rng.below(6) == 0) name: rng.below(2) == 0,
    };

    return {
      'texts': [words(20), words(8)],
      'isWindows': rng.below(6) == 0,
      'settings': {
        if (rng.below(10) == 0) 'readOnly': true,
        'find': {
          if (rng.below(8) == 0) 'cursorMoveOnType': false,
          if (rng.below(3) == 0)
            'seedSearchStringFromSelection': pick(const ['never', 'selection']),
          if (rng.below(3) == 0)
            'autoFindInSelection': pick(const ['always', 'multiline']),
          if (rng.below(3) == 0) 'globalFindClipboard': true,
          if (rng.below(6) == 0) 'loop': false,
          if (rng.below(3) == 0) 'closeOnResult': true,
        },
      },
      'clipboard': pick(const ['', 'foo', 'a']),
      'choices': [for (var i = 0; i < 4; i++) rng.below(5) == 0],
      'steps': [
        for (var i = 1 + rng.below(12); i > 0; i--)
          switch (rng.below(24)) {
            < 13 => switch (pick(_commands)) {
              'editor.actions.findWithArgs' && final id => [
                'run',
                id,
                if (rng.below(4) > 0) arguments(),
              ],
              final id => ['run', id],
            },
            13 => [
              'change',
              FindModelScenario.generateChange(rng),
              rng.below(3) > 0,
            ],
            < 18 => [
              'select',
              [
                for (var i = 1 + rng.below(2); i > 0; i--)
                  FindModelScenario.generateRange(rng, 6),
              ],
              rng.below(2) == 0,
            ],
            18 => [
              'type',
              pick(const ['a', 'foo', 'x', '\n']),
            ],
            19 => switch (rng.below(4)) {
              0 => ['set', words(12)],
              1 => ['undo'],
              _ => ['edit', FindModelScenario.generateRange(rng, 6), words(4)],
            },
            20 => ['wait'],
            21 => [
              'focus',
              pick(const ['find', 'replace', null]),
            ],
            22 => [
              'clipboard',
              pick(const ['', 'bar', 'aa']),
            ],
            _ => [
              'show',
              pick(const [0, 1, null]),
            ],
          },
      ],
    };
  }

  @override
  Object? run(Object? input) => runWithTimers(
    (work) => FindControllerRun(input! as Map<String, Object?>, work).run(),
  );
}

class _Clipboard(var String _text) implements IFindClipboard {
  @override
  Future<String> read() async => _text;

  @override
  Future<void> write(String text) async => _text = text;
}

/// An editor with the commands of the find box, and what happens to it.
class FindControllerRun(
  final Map<String, Object?> input,
  final PendingWork _work,
) {
  final _store = DisposableStore();
  final List<Object?> _log = [];
  late final _clipboard = _Clipboard(input['clipboard']! as String);
  final _memory = FindMemory();

  /// What [step] is for a scenario with more than the find box. Returns whether it is one.
  bool doStep(CodeEditor editor, FindController find, List<Object?> step) =>
      false;

  List<EditorContribution<IDisposable>> get contributions =>
      EditorServices.defaultContributions;

  /// Before the first step.
  void prepare(CodeEditor editor) {}

  /// The keyboard goes to a [field] of the box or, without one, to the text.
  void onFocus(CodeEditor editor, FindField? field) {}

  /// Another text is there, or none.
  void onShow(CodeEditor editor) {}

  Object? describeMore(CodeEditor editor) => null;

  Object? run() {
    final [isRegex, wholeWord, matchCase, preserveCase] =
        (input['choices']! as List<Object?>).cast<bool>();
    _memory.choices = (
      isRegex: isRegex,
      wholeWord: wholeWord,
      matchCase: matchCase,
      preserveCase: preserveCase,
    );
    final services = _store.add(
      createEditorServices(
        _store,
        [],
        findClipboard: _clipboard,
        findMemory: _memory,
        contributions: contributions,
      ),
    );
    final texts = [
      for (final text in input['texts']! as List<Object?>)
        services.createText(text! as String, options: editorTextOptions),
    ];
    if (input['isWindows']! as bool) texts.first.setEol(.crlf);
    final editor = CodeEditor(
      services,
      text: texts.first,
      options: .fromJson(input['settings']! as Map<String, Object?>),
    );
    editor.configuration.environment = const EditorEnvironment(
      width: 100,
      height: 100,
    );
    editor.viewModel.hasFocus = true;
    final controller = FindController.of(editor)!;
    prepare(editor);
    _store
      ..add(logChanges(controller.state, _log))
      ..add(
        controller.onDidAskForFocus.listen((field) {
          _log.add('focus ${field.name}');
          controller.focusedField = field;
          onFocus(editor, field);
        }),
      )
      ..add(
        editor.onDidAskForFocus.listen((_) {
          _log.add('focus text');
          controller.focusedField = null;
          onFocus(editor, null);
        }),
      );

    void step(List<Object?> step) {
      switch (step) {
        case _ when doStep(editor, controller, step):
          break;
        case ['run', final String id, ...final rest]:
          services.commands.execute(id, editor, rest.firstOrNull);
        case ['focus', final String? field]:
          controller.focusedField = field == null
              ? null
              : FindField.values.byName(field);
        case ['clipboard', final String text]:
          _clipboard._text = text;
        case ['show', final int? index]:
          editor.setText(index == null ? null : texts[index]);
          onShow(editor);
        default:
          if (editor.hasOpenText) {
            doFindStep(editor, controller.state, _work, step);
          }
      }
      _work.runMicrotasks();
    }

    Object? describe() {
      final (:isRegex, :wholeWord, :matchCase, :preserveCase) = _memory.choices;
      final state = controller.state;
      return [
        [isRegex, wholeWord, matchCase, preserveCase],
        [state.isRevealed, state.isReplaceRevealed],
        [state.searchString, state.replaceString],
        [state.isRegex, state.wholeWord, state.matchCase, state.preserveCase],
        _clipboard._text,
        if (editor.hasOpenText) describeFind(editor, state, _log),
        ?describeMore(editor),
      ];
    }

    final result = [
      describe(),
      for (final json in input['steps']! as List<Object?>) ...[
        () {
          step(json! as List<Object?>);
          return describe();
        }(),
      ],
    ];
    editor.dispose();
    for (final text in texts) {
      text.dispose();
    }
    _store.dispose();
    return result;
  }
}
