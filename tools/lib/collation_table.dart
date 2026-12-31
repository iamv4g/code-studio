/// Packs the order of all characters, from the root collation of CLDR.
library;

import 'dart:math';

/// The weights of an element for its three levels, 0 if it has none for one.
typedef _Element = (int primary, int secondary, int tertiary);

/// Writes the file from `allkeys_CLDR.txt`, and from `UnicodeData.txt` of the
/// same version of Unicode.
String writeCollationTable({required String keys, required String characters}) {
  final entries = _readKeys(keys);
  final primaries = _ranks([
    for (final (_, elements) in entries)
      for (final (primary, _, _) in elements)
        if (primary < _kFirstImplicit) primary,
  ]);
  if (primaries.length >= _kImplicitBase) throw StateError('Too many weights');
  final secondaries = _ranks([
    for (final (_, elements) in entries)
      for (final (_, secondary, _) in elements) secondary,
  ]);
  final tertiaries = _ranks([
    for (final (_, elements) in entries)
      for (final (_, _, tertiary) in elements) tertiary,
  ]);

  // The weights of the lower levels, the most frequent ones first.
  final counts = <(int, int), int>{};
  for (final (_, elements) in entries) {
    for (final (_, secondary, tertiary) in elements) {
      final lower = (secondaries[secondary]!, tertiaries[tertiary]!);
      counts[lower] = (counts[lower] ?? 0) + 1;
    }
  }
  final lowers = counts.keys.toList()
    ..sort((a, b) {
      final byCount = counts[b]!.compareTo(counts[a]!);
      if (byCount != 0) return byCount;
      return a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1);
    });
  final lowerIndex = {for (final (i, lower) in lowers.indexed) lower: i};

  (int, int) pack(_Element element) {
    final (primary, secondary, tertiary) = element;
    return (
      primaries[primary] ?? primary - _kFirstImplicit + _kImplicitBase,
      lowerIndex[(secondaries[secondary]!, tertiaries[tertiary]!)]!,
    );
  }

  final single = <(int, List<(int, int)>)>[
    for (final (characters, elements) in entries)
      if (characters.length == 1)
        (characters.single, elements.map(pack).toList()),
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  final table = _Numbers();
  var next = 0;
  var last = 0;
  void addElements(List<(int, int)> elements) {
    for (final (primary, lower) in elements) {
      table
        ..addSigned(primary - last)
        ..add(lower);
      last = primary;
    }
  }

  for (var i = 0; i < single.length;) {
    final (character, elements) = single[i];
    table.add(character - next);
    if (elements.length == 1) {
      final (primary, lower) = elements.single;
      var (length, step) = (1, 0);
      for (final candidate in [0, 1]) {
        var n = 1;
        while (i + n < single.length) {
          final (otherCharacter, others) = single[i + n];
          if (otherCharacter != character + n ||
              others.length > 1 ||
              others.single != (primary + candidate * n, lower)) {
            break;
          }
          n++;
        }
        if (n > length) (length, step) = (n, candidate);
      }
      table.add(1 + 2 * (length - 1) + step);
      addElements(elements);
      last += step * (length - 1);
      next = character + length;
      i += length;
    } else {
      table
        ..add(0)
        ..add(elements.length);
      addElements(elements);
      next = character + 1;
      i++;
    }
  }

  final byCharacter = {for (final (character, e) in single) character: e};
  final swapped = <int, List<int>>{};
  final contractions = _Numbers();
  final written = <List<int>>[];
  last = 0;
  for (final (characters, elements) in entries) {
    if (characters.length == 1) continue;
    final packed = elements.map(pack).toList();
    if (characters case [final first, final second]
        when '$packed' ==
            '${[...byCharacter[second]!, ...byCharacter[first]!]}') {
      (swapped[first] ??= []).add(second);
      continue;
    }
    written.add(characters);
    contractions.add(characters.length);
    characters.forEach(contractions.add);
    contractions.add(packed.length);
    for (final (primary, lower) in packed) {
      contractions
        ..addSigned(primary - last)
        ..add(lower);
      last = primary;
    }
  }
  // `collation.dart` looks for the longest one step by step.
  final together = {for (final characters in written) '$characters'};
  for (final characters in written) {
    final beginning = characters.sublist(0, characters.length - 1);
    if (beginning.length > 1 && !together.contains('$beginning')) {
      throw StateError('$characters is there, but not $beginning.');
    }
  }
  final lowerNumbers = _Numbers();
  for (final (secondary, tertiary) in lowers) {
    lowerNumbers
      ..add(secondary)
      ..add(tertiary);
  }
  final marks = _Numbers();
  next = 0;
  for (final (first, last, combiningClass) in _readClasses(characters)) {
    marks
      ..add(first - next)
      ..add(last - first)
      ..add(combiningClass);
    next = last + 1;
  }
  final swaps = _Numbers();
  for (final (vowels, consonants) in _byConsonants(swapped)) {
    for (final characters in [vowels, consonants]) {
      swaps.add(characters.length);
      characters.forEach(swaps.add);
    }
  }
  final decompositions = _Numbers();
  next = 0;
  last = 0;
  for (final (character, parts) in _readDecompositions(characters)) {
    decompositions
      ..add(character - next)
      ..addSigned(parts.first - last)
      ..add(parts.length - 1);
    parts.skip(1).forEach(decompositions.add);
    next = character;
    last = parts.first;
  }
  return '''
// Generated by `dart run tools/collation_table.dart` from allkeys_CLDR.txt of the
// Unicode CLDR and UnicodeData.txt of Unicode. Do not edit.

/// The version of Unicode of these tables.
const kCollationVersion = '${_versionOf(keys)}';

/// The weights of the second and the third level that occur together.
const kLowerWeights =${_literal('$lowerNumbers')};

/// The elements of each character, `collation.dart` reads them.
const kElements =${_literal('$table')};

/// The elements of characters that count together.
const kContractions =${_literal('$contractions')};

/// The characters that combine with the one before them, with their class: those of
/// several classes count in the order of these, however they are written.
const kCombiningClasses =${_literal('$marks')};

/// The vowels that are written before the consonant after which they count: their
/// number, themselves, and the same for the first and last ones of these consonants.
const kSwapped =${_literal('$swaps')};

/// The parts of the characters that are the same as several others, such as a letter
/// with its accent.
const kDecompositions =${_literal('$decompositions')};
''';
}

/// The vowels with the same consonants, and the first and last ones of these.
Iterable<(List<int>, List<int>)> _byConsonants(Map<int, List<int>> swapped) {
  final result = <String, (List<int>, List<int>)>{};
  for (final MapEntry(key: vowel, value: consonants) in swapped.entries) {
    final ranges = _rangesOf(consonants);
    (result['$ranges'] ??= ([], ranges)).$1.add(vowel);
  }
  return result.values;
}

List<int> _rangesOf(List<int> characters) {
  characters.sort();
  final result = <int>[];
  for (final character in characters) {
    if (result.isNotEmpty && result.last == character - 1) {
      result.last = character;
    } else {
      result.addAll([character, character]);
    }
  }
  return result;
}

/// Weights from here on are not in the file for each character, but computed from
/// the character: a part for each `_Group` of `collation.dart`, in which the order is
/// that of the code points.
const _kFirstImplicit = 0x10000000;
const _kImplicitBase = 0x10000;
const _kGroupSize = 0x110000;
const _kHan = 4;
const _kLast = 7;

List<(List<int>, List<_Element>)> _readKeys(String keys) {
  final line = RegExp(r'^([0-9A-F ]+?)\s*;\s*((?:\[[^\]]*\])+)');
  final element = RegExp(r'\[[.*]([0-9A-F]+)\.([0-9A-F]+)\.([0-9A-F]+)\]');
  int hex(String text) => int.parse(text, radix: 16);
  final result = <(List<int>, List<_Element>)>[];
  for (final text in keys.split('\n')) {
    final match = line.firstMatch(text);
    if (match == null) continue;
    final elements = <_Element>[];
    for (final part in element.allMatches(match[2]!)) {
      final weights = (hex(part[1]!), hex(part[2]!), hex(part[3]!));
      final (primary, secondary, tertiary) = weights;
      if (primary >= 0xFFFD) {
        // The two that stand behind everything.
        elements.add((
          _kFirstImplicit + _kLast * _kGroupSize + primary,
          secondary,
          tertiary,
        ));
      } else if (elements.lastOrNull
          case (
            final lead && >= 0xFB00 && < 0x10000,
            final leadSecondary,
            final leadTertiary,
          )
          when primary >= 0x8000) {
        // Two weights of a Han character: its upper and its lower bits.
        final group = lead < 0xFB80 ? _kHan : _kHan + 1;
        final base = lead < 0xFB80 ? 0xFB40 : 0xFB80;
        if (lead < 0xFB40 || lead >= 0xFBC0) throw StateError(text);
        elements.last = (
          _kFirstImplicit +
              group * _kGroupSize +
              ((lead - base) << 15 | primary & 0x7FFF),
          leadSecondary,
          leadTertiary,
        );
      } else {
        elements.add(weights);
      }
    }
    result.add((match[1]!.split(' ').map(hex).toList(), elements));
  }
  return result;
}

/// Writes the file with the characters that Unicode has, for the comparison with
/// upstream, from the same files as [writeCollationTable].
String writeAssignedCharacters({
  required String keys,
  required String characters,
}) {
  final ends = <int>[];
  for (final line in characters.split('\n')) {
    if (line.split(';') case [final code, final name, _, ...]) {
      final character = int.parse(code, radix: 16);
      // Of a large block only the first and the last one have a line.
      if (ends.lastOrNull == character || name.endsWith(', Last>')) {
        ends.last = character + 1;
      } else {
        ends.addAll([character, character + 1]);
      }
    }
  }
  var last = 0;
  final numbers = _Numbers();
  for (final end in ends) {
    numbers.add(end - last);
    last = end;
  }
  return '''
// Generated by `dart run tools/collation_table.dart` from UnicodeData.txt of
// Unicode ${_versionOf(keys)}. Do not edit.

/// The characters that this version has, `unicode_versions.dart` reads them.
const kAssignedCharacters =${_literal('$numbers')};
''';
}

String _versionOf(String keys) =>
    RegExp(r'^@version (\S+)', multiLine: true).firstMatch(keys)![1]!;

/// The characters whose class is not 0, in order.
List<(int first, int last, int combiningClass)> _readClasses(
  String characters,
) {
  final result = <(int, int, int)>[];
  for (final line in characters.split('\n')) {
    if (line.split(';') case [final code, _, _, final field, ...]
        when field != '0') {
      final character = int.parse(code, radix: 16);
      final combiningClass = int.parse(field);
      if (result.lastOrNull case (final first, final last, final lastClass)
          when last == character - 1 && lastClass == combiningClass) {
        result.last = (first, character, combiningClass);
      } else {
        result.add((character, character, combiningClass));
      }
    }
  }
  return result;
}

/// The characters that Unicode takes apart (NFD), in order, each with its last
/// parts. Those of which only another character comes are left out if that is no
/// mark: they have its weights in the other file.
List<(int character, List<int> parts)> _readDecompositions(String characters) {
  final parts = <int, List<int>>{};
  final marks = <int>{};
  for (final line in characters.split('\n')) {
    if (line.split(';') case [
      final code,
      _,
      _,
      final field,
      _,
      final text,
      ...,
    ]) {
      final character = int.parse(code, radix: 16);
      if (field != '0') marks.add(character);
      if (text.isNotEmpty && !text.startsWith('<')) {
        parts[character] = [
          for (final part in text.split(' ')) int.parse(part, radix: 16),
        ];
      }
    }
  }
  Iterable<int> partsOf(int character) =>
      parts[character]?.expand(partsOf) ?? [character];
  return [
    for (final character in parts.keys)
      if (partsOf(character).toList() case final all
          when all.length > 1 || marks.contains(character))
        (character, all),
  ];
}

Map<int, int> _ranks(List<int> weights) => {
  // 0 stays 0, and there is always one.
  for (final (i, weight) in ({0, ...weights}.toList()..sort()).indexed)
    weight: i,
};

/// Numbers as text. A small one is a single character.
class _Numbers {
  final _text = StringBuffer();

  void add(int number) {
    for (var rest = number; ;) {
      if (rest < _kLastDigits) {
        _text.writeCharCode(_kFirstDigit + rest);
        return;
      }
      rest -= _kLastDigits;
      _text.writeCharCode(_kFirstDigit + _kLastDigits + rest % _kOtherDigits);
      rest ~/= _kOtherDigits;
    }
  }

  void addSigned(int number) => add(number < 0 ? -2 * number - 1 : 2 * number);

  @override
  String toString() => '$_text';
}

/// The characters from `(` to `~`: the first ones end a number.
const _kFirstDigit = 0x28;
const _kLastDigits = 60;
const _kOtherDigits = 0x7F - _kFirstDigit - _kLastDigits;

String _literal(String text) {
  const width = 73;
  return [
    for (var i = 0; i < text.length; i += width)
      "\n    r'${text.substring(i, min(i + width, text.length))}'",
  ].join();
}
