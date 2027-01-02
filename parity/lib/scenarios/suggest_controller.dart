import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_model.dart';

import '../scenario.dart';
import 'cursors.dart' show describeSelection;
import 'find_model.dart';
import 'suggest_model.dart';

/// Covers `suggestController.ts`, with the files for commit characters, for other items
/// after one was taken, and for what was typed over: what an item does to the text and
/// the cursors, and where the user is in the list. The widget of upstream is played by a
/// few lines that have its state.
class SuggestControllerScenario extends Scenario {
  const SuggestControllerScenario();

  @override
  String get name => 'suggestController';

  @override
  Object? generate(Rng rng) => generateSuggestSession(rng, isRich: true, (rng) {
    return switch (rng.below(20)) {
      0 || 1 => ['trigger', rng.below(2) == 0],
      2 || 3 => ['enter'],
      4 => ['accept', rng.below(2) == 0, rng.below(2) == 0],
      5 || 6 => ['next'],
      7 => ['previous'],
      8 => ['best'],
      9 => ['nextAlternative'],
      10 => ['previousAlternative'],
      11 => rng.below(2) == 0 ? ['hide'] : ['focus'],
      12 => [
        'cursors',
        [for (var i = 1 + rng.below(3); i >= 0; i--) 1 + rng.below(9)],
      ],
      13 => [
        'suggestOptions',
        {
          'acceptSuggestionOnEnter': ['on', 'smart', 'off'][rng.below(3)],
          'acceptSuggestionOnCommitCharacter': rng.below(4) > 0,
          'suggest': {
            'snippetsPreventQuickSuggestions': rng.below(2) == 0,
            'insertMode': ['insert', 'replace'][rng.below(2)],
            'selectionMode': [
              'always',
              'never',
              'whenTriggerCharacter',
              'whenQuickSuggestion', //
            ][rng.below(4)],
          },
        },
      ],
      _ => null,
    };
  });

  @override
  Object? run(Object? input) =>
      runWithTimers((work) => _Run(input! as Map<String, Object?>, work).run());
}

class _Run(final Map<String, Object?> _input, final PendingWork _work) {
  late final _session = SuggestSession(
    _input,
    _work,
    contributions: const [
      SnippetController.contribution,
      SuggestController.contribution,
    ],
  );
  late final _controller = SuggestController.of(_session.editor)!;

  Object? run() {
    final log = _session.log;
    _controller.model
      ..onDidTrigger.listen((event) => log.add(['trigger', event.isAuto]))
      ..onDidCancel.listen((event) => log.add(['cancel', event.isRetrigger]))
      ..onDidSuggest.listen((event) {
        final (:list, :trigger, :isFrozen) = event;
        // Nobody sees these, and upstream filters once more after it gave up.
        if (trigger.isShy) return;
        log.add([
          'suggest',
          [for (final item in list.items) item.completion.label],
          isFrozen,
          trigger.isAuto,
          trigger.isRefilter,
          trigger.kind.index,
          trigger.character,
        ]);
      });
    return _session.run(_do, more: _describe);
  }

  List<Object?> _describe() {
    final list = _controller.list;
    return [
      _session.editor.selections.map(describeSelection).toList(),
      list.state.name,
      list.focusedIndex,
      list.focused?.item.completion.label,
      _controller.hasAlternatives,
    ];
  }

  void _do(List<Object?> step) {
    final editor = _session.editor;
    switch (step) {
      case ['trigger', final bool isAuto]:
        _controller.model.trigger(SuggestTrigger(isAuto: isAuto));
      case ['cancel' || 'hide']:
        _controller.cancel();
      case ['enter']:
        if (_controller.acceptsOnEnter) {
          editor.runCommand('acceptSelectedSuggestion');
        }
      case ['accept', final bool keeps, final bool toggles]:
        if (_controller.list.focused != null) {
          _controller.acceptSelected(
            keepsAlternatives: keeps,
            togglesInsertMode: toggles,
          );
        }
      case ['next']:
        editor.runCommand('selectNextSuggestion');
      case ['previous']:
        editor.runCommand('selectPrevSuggestion');
      case ['focus']:
        editor.runCommand('focusSuggestion');
      case ['best']:
        if (!_controller.isVisible) _controller.acceptBest();
      case ['nextAlternative']:
        _controller.acceptNextAlternative();
      case ['previousAlternative']:
        _controller.acceptPreviousAlternative();
      case ['cursors', final List<Object?> columns]:
        final line = editor.position.lineNumber;
        editor.selections = [
          for (final column in columns)
            .fromPositions(
              _session.text.validatePosition(Position(line, column! as int)),
            ),
        ];
      case ['suggestOptions', final Map<String, Object?> options]:
        editor.updateOptions(.fromJson(options));
      default:
        throw ArgumentError.value(step, 'step');
    }
  }
}
