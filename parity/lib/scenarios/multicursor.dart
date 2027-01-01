import 'package:donaco/donaco.dart';

import '../scenario.dart';
import 'find_controller.dart';
import 'find_model.dart';

/// Covers the commands for the places with what is selected, beside the find box that
/// shares the text to look for with them.
class MulticursorScenario extends Scenario {
  const MulticursorScenario();

  static const _commands = [
    ...['editor.action.addSelectionToNextFindMatch'],
    ...['editor.action.addSelectionToNextFindMatch'],
    ...['editor.action.addSelectionToPreviousFindMatch'],
    ...['editor.action.moveSelectionToNextFindMatch'],
    ...['editor.action.moveSelectionToPreviousFindMatch'],
    ...['editor.action.selectHighlights'],
  ];

  static const _modes = ['findOptions', 'caseSensitive', 'caseInsensitive'];

  static const _findCommands = [
    ...['actions.find', 'actions.find', 'closeFindWidget'],
    ...['toggleFindCaseSensitive', 'toggleFindWholeWord', 'toggleFindRegex'],
    ...['toggleFindInSelection', 'editor.action.nextMatchFindAction'],
  ];

  @override
  String get name => 'multicursor';

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    final input =
        const FindControllerScenario().generate(rng)! as Map<String, Object?>;
    final settings = input['settings']! as Map<String, Object?>;
    if (rng.below(2) == 0) settings['selectedTextMatchMode'] = pick(_modes);
    if (rng.below(6) == 0) settings['multiCursorLimit'] = 1 + rng.below(6);
    if (rng.below(8) == 0) settings['multiCursorMergeOverlapping'] = false;
    if (rng.below(12) == 0) settings['selectionHighlight'] = false;
    if (rng.below(3) == 0) settings['selectionHighlightMultiline'] = true;
    if (rng.below(8) == 0) {
      settings['selectionHighlightMaxLength'] = rng.below(5);
    }
    if (rng.below(6) == 0) settings['occurrencesHighlight'] = 'off';
    input['hasSymbolMarks'] = rng.below(4) == 0;
    input['steps'] = [
      for (var i = 2 + rng.below(12); i > 0; i--)
        switch (rng.below(24)) {
          < 11 => ['multicursor', pick(_commands)],
          < 15 => [
            'select',
            [
              for (var i = 1 + rng.below(5) ~/ 3; i > 0; i--)
                FindModelScenario.generateRange(rng, 5),
            ],
            rng.below(2) == 0,
          ],
          < 18 => ['run', pick(_findCommands)],
          18 => [
            'change',
            FindModelScenario.generateChange(rng),
            rng.below(3) > 0,
          ],
          19 => switch (rng.below(4)) {
            0 => ['undo'],
            1 => [
              'edit',
              FindModelScenario.generateRange(rng, 5),
              pick(const ['foo', '', '\n']),
            ],
            _ => [
              'type',
              pick(const ['a', 'foo', '\n']),
            ],
          },
          20 => [
            'options',
            {'selectedTextMatchMode': pick(_modes)},
          ],
          21 => ['wait'],
          22 => [
            'enter',
            pick(const ['find', null]),
          ],
          _ => [
            'show',
            pick(const [0, 1, null]),
          ],
        },
    ];
    return input;
  }

  @override
  Object? run(Object? input) =>
      runWithTimers((work) => _Run(input! as Map<String, Object?>, work).run());
}

class const _SymbolMarks() implements IDocumentHighlightProvider {
  @override
  Object? noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Run(super.input, super._work) extends FindControllerRun {
  @override
  bool doStep(CodeEditor editor, FindController find, List<Object?> step) {
    switch (step) {
      case ['multicursor', final String id]:
        editor.services.commands.execute(id, editor);
      case ['options', final Map<String, Object?> options]:
        editor.updateOptions(.fromJson(options));
      case ['enter', final String? field]:
        find.focusedField = field == null ? null : .find;
        onFocus(editor, find.focusedField);
      default:
        return false;
    }
    return true;
  }

  @override
  void onFocus(CodeEditor editor, FindField? field) {
    _hasTextFocus = field == null;
    onShow(editor);
  }

  @override
  void onShow(CodeEditor editor) {
    if (editor.hasOpenText) editor.viewModel.hasFocus = _hasTextFocus;
  }

  bool _hasTextFocus = true;

  /// Without the one for which every text has marks for symbols.
  @override
  List<EditorContribution<IDisposable>> get contributions => [
    for (final it in super.contributions)
      if (it != WordHighlighter.contribution) it,
  ];

  @override
  void prepare(CodeEditor editor) {
    if (input['hasSymbolMarks']! as bool) {
      editor.services.languageFeatures.documentHighlight.register(
        const LanguageFilter(language: '*'),
        const _SymbolMarks(),
      );
    }
  }

  @override
  Object? describeMore(CodeEditor editor) => [
    _hasTextFocus,
    if (editor.hasOpenText)
      [
        for (final ModelDecoration(:range, :options)
            in editor.text.getAllDecorations())
          if (options.description.startsWith('selection-highlight'))
            '${options.description} $range',
      ]..sort(),
  ];
}
