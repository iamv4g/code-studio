import 'expression_cost.dart';

/// Ends a search for a regular expression before a user has to wait for it.
///
/// A [RegExp] cannot be stopped. So it gets only so much text at once that it is done in
/// time also in the worst case, and between two of these somebody looks at the clock.
class SearchBudget._(
  final ExpressionCost _cost, {
  required final bool matchCase,
  required final Duration limit,
}) {
  /// Null if [pattern] can take for ever.
  static SearchBudget? of(
    String pattern, {
    required bool matchCase,
    required Duration limit,
  }) {
    final cost = ExpressionCost.of(pattern);
    return cost == null ? null : ._(cost, matchCase: matchCase, limit: limit);
  }

  /// Of a [RegExp], which takes 13 ns for each on an M1 Pro, and 60 at most: that was
  /// measured with 60000 random expressions.
  static const _maxStepsOfPart = 1e6;
  static const _maxStepsOfLine = 2e6;

  static const _maxPartLength = 1 << 16;

  /// As many characters can be searched at once.
  late final int partLength = () {
    var length = _maxPartLength;
    while (length > 1 && _cost.stepsIn(length) > _maxStepsOfPart) {
      length ~/= 2;
    }
    return length;
  }();

  final _clock = Stopwatch()..start();

  /// Whether the search has to end without a result. It stays so.
  bool get isOver => _isOver;
  bool _isOver = false;

  /// Whether [text], which is searched next, can be done in time.
  bool allows(String text) {
    _isOver = _isOver || _clock.elapsed > limit || !_isShortEnough(text);
    return !_isOver;
  }

  bool _isShortEnough(String text) {
    if (text.length <= partLength) return true;
    if (_cost.isLinear) return _cost.stepsIn(text.length) <= _maxStepsOfLine;
    // To count the characters of a very long line takes too long itself.
    return text.length <= _maxPartLength &&
        _cost.stepsInText(text, matchCase: matchCase) <= _maxStepsOfLine;
  }

  /// Like [allows], for a text of [length] characters that cannot be searched in parts.
  bool allowsLength(int length) {
    _isOver =
        _isOver ||
        _clock.elapsed > limit ||
        _cost.stepsIn(length) > _maxStepsOfLine;
    return !_isOver;
  }
}
