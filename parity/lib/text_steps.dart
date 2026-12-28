import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';

import 'scenario.dart';
import 'scenarios/view_model.dart' show ChangingConfiguration;

/// What happens to a text in an editor that shows something beside it, for the
/// scenarios of what that is. `parity/upstream/textSteps.ts` has the same.
class TextSteps(
  final TextModel _model,
  final ViewModel _viewModel,
  final ChangingConfiguration _configuration,
) {
  static const _texts = [
    ...['a', 'bc ', 'def', ' ', '\t', '😀', '漢', 'abcdefgh'],
    ...['\n', '\n', '\n', '\n\t', '\n  ', '\n\n'],
  ];

  static String text(Rng rng, int length) => [
    for (var i = rng.below(length); i > 0; i--)
      _texts[rng.below(_texts.length)],
  ].join();

  static List<int> numbers(Rng rng, int count) => [
    for (var i = 0; i < count; i++) rng.below(1000000),
  ];

  static Map<String, Object?> settings(Rng rng) => {
    for (final MapEntry(:key, value: values) in const <String, List<Object>>{
      'wordWrap': ['off', 'wordWrapColumn', 'wordWrapColumn'],
      'wordWrapColumn': [3, 5, 8],
      'wrappingIndent': ['none', 'same', 'indent'],
      'padding': [
        {'top': 7, 'bottom': 3},
        {'top': 0},
      ],
    }.entries)
      if (rng.below(2) == 0) key: values[rng.below(values.length)],
  };

  /// What a step of the [kind] needs.
  static Map<String, Object?> generate(Rng rng, String kind) => {
    'numbers': numbers(rng, 3 + 2 * rng.below(2)),
    'text': text(rng, kind == 'value' ? 30 : 6),
    'settings': settings(rng),
  };

  List<String> _injected = [];

  void run(Map<String, Object?> step) {
    final numbers = (step['numbers']! as List<Object?>).cast<int>();
    final [first, second, third, ...] = numbers;
    switch (step['kind']) {
      case 'edit':
        final offsets = [
          for (final number in numbers) number % (_model.getValueLength() + 1),
        ]..sort();
        _model.pushEditOperations(null, [
          for (var i = 0; i + 1 < offsets.length; i += 2)
            if (i == 0 || offsets[i] > offsets[i - 1])
              SingleEditOperation(
                range: .fromPositions(
                  _model.getPositionAt(offsets[i]),
                  _model.getPositionAt(offsets[first % 3 == 0 ? i + 1 : i]),
                ),
                text: i % 4 == 0 ? step['text']! as String : 'x',
              ),
        ], (_) => null);
      case 'undo':
        _model.undo();
      case 'hide':
        _viewModel.setHiddenAreas(
          [
            for (var i = 1; i + 1 < numbers.length; i += 2)
              if (1 + numbers[i] % _model.lineCount case final from)
                Range(from, 1, from + numbers[i + 1] % 4, 1),
          ]..sort(Range.compareRangesUsingStarts),
        );
      case 'inject':
        _injected = _model.deltaDecorations(_injected, [
          for (final number in numbers)
            ModelDeltaDecoration(
              range: .fromPositions(
                _model.getPositionAt(number % (_model.getValueLength() + 1)),
              ),
              options: ModelDecorationOptions(
                description: 'injected',
                showIfCollapsed: true,
                after: InjectedTextOptions(
                  content: '123'.substring(number % 3),
                ),
              ),
            ),
        ]);
      case 'configure':
        _viewModel.setHiddenAreas(_viewModel.hiddenAreas);
        _configuration.update(
          step['settings']! as Map<String, Object?>,
          40 + first % 200,
          second.isEven ? 10 + third % 20 : 19,
        );
      case 'value':
        _model.setValue(step['text']! as String);
    }
  }
}
