import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/text_model_bracket_pairs.dart';
import 'package:donaco/src/editor/contrib/smart_select/browser/bracket_selections.dart';
import 'package:test/test.dart';

/// Each question about a place takes 12 ms.
class _Brackets(final _Clock _clock) implements IBracketPairsTextModelPart {
  final List<(Position, int?)> questions = [];

  @override
  List<(Range, Range)> getPairsAround(
    Position position, [
    Duration? maxDuration,
  ]) {
    questions.add((position, maxDuration?.inMilliseconds));
    _clock.elapsed += const Duration(milliseconds: 12);
    return [(const Range(1, 1, 1, 2), const Range(1, 9, 1, 10))];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Clock() implements Stopwatch {
  @override
  Duration elapsed = .zero;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Model(@override final IBracketPairsTextModelPart bracketPairs)
    implements ITextModel {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('all places together have one limit of time', () {
    final clock = _Clock();
    final brackets = _Brackets(clock);
    final positions = [for (var i = 3; i < 7; i++) Position(1, i)];
    final selections = bracketSelections(
      _Model(brackets),
      positions,
      stopwatch: clock,
    );
    // The last one has no time left, and gets only what is close to it.
    expect(brackets.questions, [
      for (final (i, position) in positions.indexed)
        (position, const [30, 18, 6, -6][i]),
    ]);
    expect(
      selections,
      List.filled(4, const [Range(1, 2, 1, 9), Range(1, 1, 1, 10)]),
    );
  });
}
