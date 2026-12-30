import 'dart:typed_data';

import 'code_point_map.dart';
import 'letter_case_data.dart';
import 'platform.dart';
import 'strings.dart';

/// [text] in upper case, as `toUpperCase` of JavaScript gives it.
///
/// `toUpperCase` of Dart is the one of JavaScript in a browser. The VM only knows
/// letters whose other case is a single character, so that `straße` becomes
/// `STRAßE`, and none that came to Unicode in the last years.
String toUpperCase(String text) {
  if (isBasicAscii(text)) return text.toUpperCase();
  return kIsDart2js ? text.toUpperCase() : _upper.of(text);
}

/// [text] in lower case, as `toLowerCase` of JavaScript gives it.
///
/// Unlike that of the VM it also knows the sigma at the end of a word.
String toLowerCase(String text) {
  if (isBasicAscii(text)) return text.toLowerCase();
  return kIsDart2js ? text.toLowerCase() : _lower.of(text);
}

final _upper = _Case(_toUpper);
final _lower = _Case(_toLower, sigma: 'Σ');

/// One of the two cases, with what it was asked for.
class _Case(
  final String Function(String character) _change, {

  /// The letter that has another case at the end of a word.
  final String? _sigma,
}) {
  /// The other case of a code unit, or [_kLookAgain].
  late final _units = CodePointMap(_unitFor);

  /// That of characters with [_kLookAgain].
  final Map<String, String> _others = {};

  /// For a letter with several characters or a place that counts, and for a part of
  /// a pair. This one has several, and is the other case of none.
  static final int _kLookAgain = 'ŉ'.codeUnitAt(0);

  int _unitFor(int unit) {
    // It is in the tables too, as half of a letter.
    if (isLowSurrogate(unit)) return unit;
    final character = String.fromCharCode(unit);
    final other = _change(character);
    return isHighSurrogate(unit) ||
            character == _sigma ||
            other.length != character.length
        ? _kLookAgain
        : other.codeUnitAt(0);
  }

  String of(String text) {
    // Such as the first letter of a word.
    if (text.length == 1) {
      final other = _units[text.codeUnitAt(0)];
      if (other != _kLookAgain) return String.fromCharCode(other);
    }
    final units = Uint16List(text.length);
    // What is before `done`, if a letter became longer.
    StringBuffer? longer;
    var done = 0;
    for (var i = 0; i < text.length; i++) {
      final other = _units[text.codeUnitAt(i)];
      if (other != _kLookAgain) {
        units[i] = other;
        continue;
      }
      final character = String.fromCharCode(
        getNextCodePoint(text, text.length, i),
      );
      final others = character == _sigma && _endsWord(text, i)
          ? 'ς'
          : _others[character] ??= _change(character);
      if (others.length == character.length) {
        units.setAll(i, others.codeUnits);
      } else {
        (longer ??= StringBuffer())
          ..write(String.fromCharCodes(units, done, i))
          ..write(others);
        done = i + character.length;
      }
      i += character.length - 1;
    }
    final rest = String.fromCharCodes(units, done);
    return longer == null ? rest : (longer..write(rest)).toString();
  }
}

String _toUpper(String character) =>
    _find(character, kSmallLetters, kCapitalLetters) ??
    kOtherCapitals[character] ??
    character.toUpperCase();

String _toLower(String character) =>
    _find(character, kCapitalLetters, kSmallLetters) ??
    (character == 'İ' ? 'i\u0307' : character.toLowerCase());

/// What is in [others] at the place of [character] in [letters].
String? _find(String character, String letters, String others) {
  final index = letters.indexOf(character);
  return index < 0 ? null : others.substring(index, index + character.length);
}

/// What a character is for the end of a word.
enum _Role {
  /// Such as an accent or an apostrophe. It counts as if it were not there, also if
  /// it has a case.
  ignored,
  letter,
  other;

  static final _cased = RegExp(r'\p{Cased}', unicode: true);
  static final _caseIgnorable = RegExp(r'\p{Case_Ignorable}', unicode: true);

  static final _roles = CodePointMap(
    (codePoint) => 1 + _askFor(codePoint).index,
  );

  static _Role of(int codePoint) => values[_roles[codePoint] - 1];

  static _Role _askFor(int codePoint) {
    final character = String.fromCharCode(codePoint);
    if (_caseIgnorable.hasMatch(character)) return ignored;
    return _cased.hasMatch(character) ? letter : other;
  }
}

/// Whether the sigma at [index] ends a word: a letter comes before it and none after
/// it, without regard to characters such as an accent or an apostrophe.
bool _endsWord(String text, int index) {
  final before = CodePointIterator(text, index);
  var role = _Role.ignored;
  while (role == .ignored && before.offset > 0) {
    role = .of(before.prevCodePoint());
  }
  if (role != .letter) return false;
  final after = CodePointIterator(text, index + 1);
  role = .ignored;
  while (role == .ignored && !after.eol) {
    role = .of(after.nextCodePoint());
  }
  return role != .letter;
}
