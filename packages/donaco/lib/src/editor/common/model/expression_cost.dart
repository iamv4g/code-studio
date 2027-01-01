import 'dart:math';

import 'package:meta/meta.dart';

/// How many steps a regular expression can take in the worst text.
///
/// A [RegExp] goes back and tries another way when something does not match, and cannot be
/// stopped. This looks at the source only, and counts ways that no text can have: the
/// steps are never more, and can be far fewer.
class ExpressionCost._(
  final List<_Part> _parts,
  final _Cost _cost,

  /// More than 1 for a long expression, which can go through much of itself at each place.
  final double _lengthFactor,
) {
  /// Null if the number of steps can double with each character, as with `(a+)+b`.
  static ExpressionCost? of(String pattern) {
    final parser = _Parser(pattern);
    final cost = parser.parse();
    // More steps than anybody has time for, and too many to count.
    return cost == null || cost.power > 100
        ? null
        : ._(parser.parts, cost, max(1, pattern.length / 16));
  }

  /// Whether twice the text takes only twice the steps.
  bool get isLinear => _cost.power == 0;

  /// The steps in a text of [length] characters, from each of them on.
  double stepsIn(int length) {
    var steps = _cost.factor * _lengthFactor;
    for (var i = 1; i <= _cost.power + 1; i++) {
      // So many ways there are to put that many edges between the characters.
      steps *= (length + i - 1) / i;
    }
    return steps;
  }

  /// Like [stepsIn], but knows [text]: `foo.*bar` can only begin where an `f` is, and
  /// only goes on where a `b` is. [text] is one line.
  double stepsInText(String text, {required bool matchCase}) {
    if (_parts.isEmpty) return stepsIn(text.length);
    final length = text.length.toDouble();
    final counts = <String, double>{};
    double count(String? literal) => literal == null
        ? length
        : counts[literal] ??= RegExp(
            RegExp.escape(literal),
            caseSensitive: matchCase,
            unicode: true,
          ).allMatches(text).length.toDouble();

    var steps = _lengthFactor;
    for (var i = _parts.length - 1; i >= 0; i--) {
      final _Part(:cost, :isRepetition) = _parts[i];
      if (isRepetition) {
        final next = i + 1 < _parts.length ? _parts[i + 1].literal : null;
        steps = length + count(next) * steps;
      } else {
        steps *= cost.factor * pow(length, cost.power);
      }
    }
    // Only at one place of a line.
    if (_parts.first.isStart) return steps;
    return count(_parts.first.literal) * steps;
  }
}

/// The steps from one place on: [factor] times the length of the text to the [power].
@immutable
class const _Cost(
  final double factor,
  final int power, {

  /// Whether there is only one way to match from one place on. Then something can repeat
  /// it, and the ways do not multiply.
  required final bool isSingle,
}) {
  static const one = _Cost(1, 0, isSingle: true);

  _Cost operator *(_Cost next) => .new(
    factor * next.factor,
    power + next.power,
    isSingle: isSingle && next.isSingle,
  );
}

/// A part of a sequence.
@immutable
class const _Part(
  final _Cost cost, {

  /// The character that it is, if it is one of ASCII.
  final String? literal,

  /// Whether it repeats one character, a class or the like as often as there are some.
  final bool isRepetition = false,

  /// Whether it is `^`.
  final bool isStart = false,
});

/// Reads the source of a regular expression that is valid with the flag `u`.
class _Parser(final String _source) {
  int _at = 0;

  /// Those of the whole expression, if it has only one alternative.
  List<_Part> parts = const [];

  _Cost? parse() => _parseAlternatives(isWhole: true);

  bool _takes(String text) {
    final isThere = _source.startsWith(text, _at);
    if (isThere) _at += text.length;
    return isThere;
  }

  _Cost? _parseAlternatives({bool isWhole = false}) {
    final sequences = [_parseSequence(isWhole: isWhole)];
    while (_takes('|')) {
      sequences.add(_parseSequence(isWhole: isWhole));
    }
    if (sequences.contains(null)) return null;
    final costs = [
      for (final sequence in sequences.nonNulls)
        sequence.fold(_Cost.one, (cost, part) => cost * part.cost),
    ];
    if (costs.length == 1) {
      if (isWhole) parts = sequences.single!;
      return costs.single;
    }
    final firsts = {
      for (final sequence in sequences.nonNulls)
        ?sequence.firstOrNull?.literal?.toLowerCase(),
    };
    // What begins with another character each time has only one way.
    final isDistinct = firsts.length == costs.length;
    final factors = costs.map((cost) => cost.factor);
    return .new(
      factors.reduce(isDistinct ? max : (a, b) => a + b),
      costs.map((cost) => cost.power).reduce(max),
      isSingle: isDistinct && costs.every((cost) => cost.isSingle),
    );
  }

  List<_Part>? _parseSequence({required bool isWhole}) {
    final result = <_Part>[];
    var isBounded = true;
    while (_at < _source.length && !_isAt('|') && !_isAt(')')) {
      final part = _parseAtom();
      if (part == null) {
        isBounded = false;
        _takeQuantifier();
        continue;
      }
      switch (_takeQuantifier()) {
        case null:
          result.add(part);
        case (:final min, max: null):
          if (!part.cost.isSingle) {
            isBounded = false;
          } else if (isWhole && min <= 1 && _isAtEndOfWhole) {
            // Nothing comes behind for which it would have to give something back.
            result.add(part);
          } else {
            final _Cost(:factor, :power) = part.cost;
            result.add(
              .new(
                .new(factor, power + 1, isSingle: false),
                isRepetition: factor == 1 && power == 0,
              ),
            );
          }
        case (:final min, :final max?):
          if (!part.cost.isSingle &&
              (max > 100 || part.cost.power * max > 100)) {
            isBounded = false;
          } else {
            result.add(.new(_repeat(part.cost, min, max)));
          }
      }
    }
    return isBounded ? result : null;
  }

  static _Cost _repeat(_Cost cost, double min, double max) {
    if (max == 0) return .one;
    if (cost.isSingle) {
      return .new(cost.factor * (max + 1), cost.power, isSingle: min == max);
    }
    return .new(
      pow(cost.factor + 1, max).toDouble(),
      cost.power * max.toInt(),
      isSingle: false,
    );
  }

  bool _isAt(String text) => _source.startsWith(text, _at);

  bool get _isAtEndOfWhole => _at == _source.length || _isAt('|');

  /// Reads one part without its quantifier. Null if it has no bound.
  _Part? _parseAtom() {
    final char = _source[_at++];
    switch (char) {
      case '(':
        return _parseGroup();
      case '[':
        while (!_takes(']')) {
          _at += _isAt(r'\') ? 2 : 1;
        }
        return const .new(.one);
      case r'\':
        return _parseEscape();
      case '^':
        return const .new(.one, isStart: true);
      case r'$' || '.':
        return const .new(.one);
      case _:
        return .new(.one, literal: char.codeUnitAt(0) < 0x80 ? char : null);
    }
  }

  _Part? _parseGroup() {
    final looksAround = _source.startsWith(_lookAround, _at);
    if (_takes('?')) {
      // Up to what is in it: (?:  (?=  (?<!  (?<name>  (?i-s:
      _at = _source.indexOf(_endOfGroupStart, _at) + 1;
    }
    final cost = _parseAlternatives();
    _at++;
    if (cost == null) return null;
    // What looks around is never tried again in another way.
    return .new(
      looksAround ? .new(cost.factor, cost.power, isSingle: true) : cost,
    );
  }

  static final _lookAround = RegExp(r'\?<?[=!]');
  static final _endOfGroupStart = RegExp('[:=!>]');

  _Part _parseEscape() {
    final char = _source[_at++];
    switch (char) {
      case 'k' || '1' || '2' || '3' || '4' || '5' || '6' || '7' || '8' || '9':
        // Compares all that the group has matched.
        _at = char == 'k'
            ? _source.indexOf('>', _at) + 1
            : _source.indexOf(_noDigit, _at);
        return const .new(.new(1, 1, isSingle: true));
      case 'p' || 'P':
        _at = _source.indexOf('}', _at) + 1;
      case 'u' when _isAt('{'):
        _at = _source.indexOf('}', _at) + 1;
      case 'u':
        _at += 4;
      case 'x':
        _at += 2;
      case 'c':
        _at++;
      case _ when !_letter.hasMatch(char) && char != '0':
        return .new(.one, literal: char);
    }
    return const .new(.one);
  }

  static final _noDigit = RegExp(r'\D|$');
  static final _letter = RegExp('[a-zA-Z]');

  /// Null if there is none. Without a `max` it goes on for ever.
  ({double min, double? max})? _takeQuantifier() {
    final ({double min, double? max}) result;
    if (_takes('*')) {
      result = (min: 0, max: null);
    } else if (_takes('+')) {
      result = (min: 1, max: null);
    } else if (_takes('?')) {
      result = (min: 0, max: 1);
    } else if (_counts.matchAsPrefix(_source, _at) case final match?) {
      _at = match.end;
      // Not `int.parse`, for which a number can be too large.
      final min = double.parse(match[1]!);
      result = (
        min: min,
        max: match[2] == null
            ? min
            : match[3] == ''
            ? null
            : double.parse(match[3]!),
      );
    } else {
      return null;
    }
    // The shortest one first, which are as many ways.
    _takes('?');
    return result;
  }

  static final _counts = RegExp(r'\{(\d+)(,(\d*))?\}');
}
