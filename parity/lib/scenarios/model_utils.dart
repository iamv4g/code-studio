import 'package:donaco/src/editor/common/model/fixed_array.dart';
import 'package:donaco/src/editor/common/model/indentation_guesser.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:donaco/src/editor/common/model/prefix_sum_computer.dart';
import 'package:donaco/src/editor/common/model/utils.dart';

import '../scenario.dart';

/// Covers `prefixSumComputer.ts`, `fixedArray.ts`, `indentationGuesser.ts` and
/// `utils.ts` of the text model.
class ModelUtilsScenario extends Scenario {
  const ModelUtilsScenario();

  static const _indents = ['', ' ', '  ', '    ', '\t', '\t', '  ', '   '];
  static const _contents = ['a', 'a,', 'a = 1,', '', '- a', 'a b', ' ', '\r\n'];

  @override
  String get name => 'modelUtils';

  @override
  Object? generate(Rng rng) {
    List<int> values(int max) => [
      for (var i = rng.below(max); i > 0; i--) rng.below(4),
    ];
    // Most texts use one kind of indentation.
    final unit = rng.below(_indents.length);
    return {
      'values': values(8),
      'operations': [
        for (var i = rng.below(8); i > 0; i--)
          [rng.below(4), rng.below(100), rng.below(5), values(4)],
      ],
      'lines': [
        for (var i = rng.below(12); i > 0; i--)
          [
            for (var j = rng.below(4); j > 0; j--)
              _indents[rng.below(4) == 0 ? rng.below(_indents.length) : unit],
            _contents[rng.below(_contents.length)],
          ].join(),
      ],
      'tabSize': 1 + rng.below(8),
      'insertSpaces': rng.below(2) == 0,
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final values = (input['values']! as List<Object?>).cast<int>();
    final lines = (input['lines']! as List<Object?>).cast<String>();
    final tabSize = input['tabSize']! as int;

    final lazy = PrefixSumComputer(.fromList(values));
    final constant = ConstantTimePrefixSumComputer([...values]);
    final array = FixedArray(7);
    final results = <Object?>[_sums(lazy, constant)];
    for (final operation in input['operations']! as List<Object?>) {
      final [kind as int, place as int, number as int, inserted as List] =
          operation! as List;
      final newValues = inserted.cast<int>();
      final index = place % (lazy.count + 1);
      switch (kind) {
        case 0:
          results.add(lazy.insertValues(index, .fromList(newValues)));
          constant.insertValues(index, newValues);
          array.insert(place % 8, number);
        case 1:
          results.add(lazy.removeValues(index, number));
          constant.removeValues(index, number);
          array.delete(place % 8, number);
        case _ when index < lazy.count:
          results.add(lazy.setValue(index, number));
          constant.setValue(index, number);
          array[place % 8] = number;
        default:
          array.replace(place % 8, number, newValues.length);
      }
      results
        // Of one value, so that most of the others are not computed yet
        ..add(lazy.count == 0 ? null : lazy.getPrefixSum(place % lazy.count))
        ..add([for (var i = 0; i < 16; i++) array[i]]);
      if (place.isEven) results.add(_sums(lazy, constant));
    }

    final (tabSize: guessed, :insertSpaces) = guessIndentation(
      (PieceTreeTextBufferBuilder()..acceptChunk(lines.join('\n')))
          .finish()
          .create(.lf),
      defaultTabSize: tabSize,
      defaultInsertSpaces: input['insertSpaces']! as bool,
    );
    return results
      ..add(_sums(lazy, constant))
      ..add([guessed, insertSpaces])
      ..add([for (final line in lines) computeIndentLevel(line, tabSize)]);
  }

  static List<Object?> _sums(
    PrefixSumComputer lazy,
    ConstantTimePrefixSumComputer constant,
  ) => [
    lazy.count,
    lazy.totalSum,
    constant.totalSum,
    for (var i = 0; i <= lazy.count; i++) ...[
      if (lazy.count > 0) lazy.getPrefixSum(i),
      constant.getPrefixSum(i),
    ],
    for (var sum = -1; sum < lazy.totalSum + 2; sum++)
      for (final (:index, :remainder) in [
        lazy.getIndexOf(sum),
        constant.getIndexOf(sum),
      ])
        '$index $remainder',
  ];
}
