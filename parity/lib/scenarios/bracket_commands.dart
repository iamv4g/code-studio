import 'package:donaco/donaco.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'indentation.dart' show TwoLanguages;
import 'lines_operations.dart' show LinesEditor;

/// Covers the commands of `contrib/bracketMatching`: runs them one after the other in
/// a view model, with several cursors.
class BracketCommandsScenario extends Scenario {
  const BracketCommandsScenario();

  @override
  String get name => 'bracketCommands';

  static const _texts = [
    ...['(', ')', '(', ')', '{', '}', '{', '}', '()', '[', ']', '(a)', '(b)'],
    ...['begin', 'end', ' ', ' ', 'a', 'b', 'xy', '😀', ' begin ', ' end '],
  ];

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    return {
      'lines': [
        for (var i = 1 + rng.below(4); i > 0; i--)
          [for (var j = rng.below(9); j > 0; j--) pick(_texts)].join(),
      ],
      'eol': rng.below(4) == 0 ? '\r\n' : '\n',
      'options': {
        if (rng.below(6) == 0) 'multiCursorMergeOverlapping': false,
        if (rng.below(16) == 0) 'readOnly': true,
      },
      'steps': [
        for (var i = 1 + rng.below(4); i > 0; i--) ...[
          [
            'select',
            [
              for (var j = 1 + rng.below(rng.below(2) == 0 ? 4 : 1); j > 0; j--)
                switch ((rng.below(4), rng.below(20))) {
                  (final line, final column) =>
                    rng.below(3) == 0
                        ? [line, column, rng.below(2), rng.below(20)]
                        : [line, column, 0, column],
                },
            ],
          ],
          for (var j = 1 + rng.below(3); j > 0; j--)
            switch (pick(BracketCommands.all)) {
              BracketCommands.selectToBracket => [
                BracketCommands.selectToBracket.id,
                pick(const [
                  null,
                  {'selectBrackets': true},
                  {'selectBrackets': false},
                ]),
              ],
              final command => [command.id, null],
            },
          if (rng.below(6) == 0) ['type', '('],
          if (rng.below(3) == 0) ['undo', null],
        ],
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    const configuration = LanguageConfiguration(
      brackets: [
        (open: '(', close: ')'),
        (open: '{', close: '}'),
        (open: '[', close: ']'),
        (open: 'begin', close: 'end'),
      ],
    );
    final service = TwoLanguages(const [configuration, configuration]);
    final model = createModel(
      (input['lines']! as List<Object?>).join(input['eol']! as String),
      service,
      languages: TwoLanguages.names,
    );
    final viewModel = createViewContext(
      model,
      input['options']! as Map<String, Object?>,
      service,
    ).viewModel..hasFocus = true;
    try {
      final editor = LinesEditor(
        model,
        viewModel,
        commands: BracketCommands.all,
      );
      return [
        for (final step in (input['steps']! as List).cast<List<Object?>>())
          editor.run(step),
      ];
    } finally {
      viewModel.dispose();
      model.dispose();
    }
  }
}
