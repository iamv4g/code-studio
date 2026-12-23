import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers every member of `ColumnRange` and `RangeSingleLine`.
class ColumnRangeScenario extends Scenario {
  const ColumnRangeScenario();

  @override
  String get name => 'columnRange';

  @override
  Object? generate(Rng rng) => [
    for (var i = 0; i < 5; i++) coordinate(rng),
    // Often one line.
    rng.below(2),
    rng.below(6) - 2,
    rng.below(4),
  ];

  @override
  Object? run(Object? input) {
    final [a0, a1, b0, b1, line, lines, start, length] =
        (input! as List<Object?>).cast<int>();
    final other = ColumnRange(b0, b0 + length);
    final range = Range(line, b0, line + lines, b1);
    final single = RangeSingleLine.fromRange(range);
    return [
      attempt(() {
        final columns = ColumnRange(a0, a1);
        return [
          _columns(columns),
          columns == other,
          columns == ColumnRange(a0, a1),
          columns.toRange(line).toJson(),
          _offsets(columns.toZeroBasedOffsetRange()),
          RangeSingleLine(line, columns).toRange().toJson(),
        ];
      }),
      _columns(ColumnRange.fromOffsetRange(OffsetRange(start, start + length))),
      single == null
          ? null
          : [
              single.lineNumber,
              _columns(single.columnRange),
              single.toRange().toJson(),
            ],
    ];
  }

  static Object _columns(ColumnRange range) => {
    'startColumn': range.startColumn,
    'endColumnExclusive': range.endColumnExclusive,
  };

  static Object _offsets(OffsetRange range) => {
    'start': range.start,
    'endExclusive': range.endExclusive,
  };
}
