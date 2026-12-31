import 'package:code_studio_parity/cursor_setup.dart';
import 'package:code_studio_parity/scenarios/indentation.dart';
import 'package:code_studio_parity/scenarios/lines_operations.dart';
import 'package:donaco/donaco.dart';

import 'measure.dart';

/// The same work as in `smartSelect.ts`: expands the selection around a cursor in the
/// middle of a text, all of which is in one pair of brackets.
void main() {
  const configuration = LanguageConfiguration(
    brackets: [
      (open: '(', close: ')'),
      (open: '{', close: '}'),
      (open: '[', close: ']'),
    ],
  );
  final service = TwoLanguages(const [configuration, configuration]);
  for (final lines in const [1000, 100000]) {
    final model = createModel(
      [
        '{',
        for (var i = 0; i < lines; i += 5) ...[
          'function f$i(a, b) {',
          '    if (a > $i) {',
          '        const someValue$i = compute_it(${i * 7919 % 10007}, "text");',
          '    }',
          '}',
        ],
        '}',
      ].join('\n'),
      service,
      languages: TwoLanguages.names,
    );
    final viewModel = createViewContext(model, const {}, service).viewModel;
    final editor = LinesEditor(
      model,
      viewModel,
      commands: SmartSelectCommands.all,
    );
    final line = lines ~/ 10 * 5 + 4;
    final start = [Selection(line, 20, line, 20)];
    void expand(int times) {
      viewModel.setSelections(kProgramSource, start, .notSet);
      for (var i = 0; i < times; i++) {
        editor.execute(SmartSelectCommands.expand.id);
      }
    }

    measure('$lines lines: the first time', 1, (_) => expand(1));
    measure('$lines lines: 10 times', 1, (_) => expand(10));
    expand(10);
    check('selection in $lines lines', viewModel.selections.single);
    viewModel.dispose();
    model.dispose();
  }
}
