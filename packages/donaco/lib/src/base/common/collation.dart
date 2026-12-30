import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collection/collection.dart';

import 'collation_data.dart';
import 'strings.dart';

/// Compares texts as a dictionary orders them, not by their code points: `a`, `A`,
/// `ä`, `b`, and signs before digits before letters.
///
/// It is the order of the Unicode CLDR for a language without rules of its own,
/// which English is. A text counts by three levels: first the letters, then their
/// accents, then upper and lower case. Two different texts are equal if they differ
/// only in how a letter is written, as one character or with its accents behind it,
/// or in characters without a weight, such as a control character.
///
/// Texts of ASCII are compared without the tables. Those take 380 KB once another
/// character comes, and go away with this object.
class Collation() {
  _Table? _table;
  _Reader? _first;
  _Reader? _second;

  /// Below 0 if [a] comes first, above 0 if [b] does.
  int compare(String a, String b) {
    var start = commonPrefixLength(a, b);
    if (start == a.length && start == b.length) return 0;
    final shorter = math.min(a.length, b.length);

    var i = start;
    var ofLetterCase = 0;
    for (; i < shorter; i++) {
      final unitA = a.codeUnitAt(i);
      final unitB = b.codeUnitAt(i);
      final weightA = _asciiWeight(unitA);
      final weightB = _asciiWeight(unitB);
      if (weightA == 0 || weightB == 0) break;
      if (weightA != weightB) return weightA - weightB;
      // The same letter: a small one is less.
      if (ofLetterCase == 0) ofLetterCase = unitB - unitA;
    }
    if (i == shorter) {
      if (a.length == b.length) return ofLetterCase;
      final longer = a.length > shorter ? a : b;
      if (_asciiWeight(longer.codeUnitAt(i)) != 0) return a.length - b.length;
    }

    // What comes before can count together with it.
    while (start > 0 && !(_isAlone(a, start) && _isAlone(b, start))) {
      start--;
    }
    final table = _table ??= _Table();
    final readerA = _first ??= _Reader(table);
    final readerB = _second ??= _Reader(table);
    for (final level in _Level.values) {
      readerA.start(a, start);
      readerB.start(b, start);
      while (true) {
        final weightA = readerA.next(level);
        final weightB = readerB.next(level);
        if (weightA != weightB) return weightA - weightB;
        if (weightA == 0) break;
      }
    }
    return 0;
  }

  /// Whether what is at [index] is known to count apart from what is before it. So
  /// does much behind [_kFirstOfTogether], but a long text of Han has no spaces.
  static bool _isAlone(String text, int index) =>
      index == text.length ||
      text.codeUnitAt(index) < _kFirstOfTogether ||
      _isHan(text.codeUnitAt(index));
}

/// What two texts differ in, from the first that counts to the last.
enum _Level { letter, accent, letterCase }

/// The first character that can count together with one before it: the point in the
/// middle, after an `l`.
const _kFirstOfTogether = 0xb7;

/// The weight on the first level of a character of ASCII, or 0.
int _asciiWeight(int unit) => unit < 0x80 ? _asciiWeights[unit] : 0;

/// The weight of each character of ASCII on the first level, or 0. Upper and lower
/// case of a letter have the same.
final Uint8List _asciiWeights = () {
  // The first one has none.
  const signs = '\x00\t\n\v\f\r _-,;:!?.\'"()[]{}@*/\\&#%`^+<=>|~\$0123456789';
  const letters = 'abcdefghijklmnopqrstuvwxyz';
  final weights = Uint8List(0x80);
  for (final (index, unit) in '$signs$letters'.codeUnits.indexed) {
    weights[unit] = index;
  }
  for (final unit in letters.codeUnits) {
    weights[unit - 0x20] = weights[unit];
  }
  return weights;
}();

/// Gives the weights of a text for one level after the other.
class _Reader(final _Table _table) {
  String _text = '';
  int _index = 0;

  // The elements that are still to come: some of the table.
  int _element = 0;
  int _elementEnd = 0;

  /// Parts of characters that come before the rest of the text, from [_part] on:
  /// taken apart as far as Unicode has it (NFD), and the marks in the order of their
  /// classes. Only what can count together with something else is written here.
  final List<int> _parts = [];
  int _part = 0;

  // Two characters to look up alone before all that, or -1: a vowel that counts after
  // the consonant behind it, and the parts of a syllable of Hangul after the first.
  int _second = -1;
  int _third = -1;

  void start(String text, int index) {
    _text = text;
    _index = index;
    _elementEnd = _element;
    _parts.clear();
    _part = 0;
    _second = _third = -1;
  }

  /// The next weight of [level] that is not 0, or 0 at the end.
  int next(_Level level) {
    while (true) {
      while (_element < _elementEnd) {
        final weight = _table.weightOf(_element++, level);
        if (weight != 0) return weight;
      }
      int character;
      if (_second >= 0) {
        character = _second;
        _second = _third;
        _third = -1;
      } else if (_part < _parts.length) {
        final node = _table.contractions[_parts[_part]];
        if (node != null && _readTogether(node)) continue;
        character = _parts[_part++];
      } else {
        if (_index >= _text.length) return 0;
        character = getNextCodePoint(_text, _text.length, _index);
        var end = _index + _unitsOf(character);
        if (_isHan(character)) {
          _index = end;
          return _computedWeight(character, level);
        }
        if (end < _text.length && _text.codeUnitAt(end) >= _kFirstOfTogether) {
          final next = getNextCodePoint(_text, _text.length, end);
          if (_table.contractions[character] case final node?) {
            if (!node.countsAfter(next)) {
              _readParts();
              continue;
            }
            // Thai has many of them, so they are not written into the parts.
            _second = character;
            character = next;
            end++;
          } else if (_table.classOf(next) != 0) {
            _readParts();
            continue;
          }
        }
        _index = end;
      }
      if (character >= 0xac00 && character < 0xd7a4) {
        // Two or three parts.
        final syllable = character - 0xac00;
        character = 0x1100 + syllable ~/ (28 * 21);
        _second = 0x1161 + syllable ~/ 28 % 21;
        if (syllable % 28 != 0) _third = 0x11a7 + syllable % 28;
      }
      final run = _table.runOf(character);
      if (run < 0) {
        final weight = _computedWeight(character, level);
        if (weight != 0) return weight;
        continue;
      }
      final length = _table.lengths[run];
      _element = _table.elements[run];
      if (length < 0) {
        _elementEnd = _element - length;
        continue;
      }
      final weight = _table.weightOf(_element, level);
      _elementEnd = _element;
      if (weight != 0) {
        return level == .letter && length.isOdd
            ? weight + character - _table.starts[run]
            : weight;
      }
    }
  }

  /// Adds the next character to [_parts] with the marks behind it.
  void _readParts() {
    _parts.removeRange(0, _part);
    _part = 0;
    final start = _parts.length;
    while (_index < _text.length) {
      final character = getNextCodePoint(_text, _text.length, _index);
      if (_parts.length > start && _table.classOf(character) == 0) break;
      _index += _unitsOf(character);
      _parts.addAll(_table.partsOf(character));
    }
    var firstMark = start;
    for (var i = start; i <= _parts.length; i++) {
      if (i < _parts.length && _table.classOf(_parts[i]) != 0) continue;
      if (i - firstMark > 1) {
        mergeSort(
          _parts,
          start: firstMark,
          end: i,
          compare: (a, b) => _table.classOf(a) - _table.classOf(b),
        );
      }
      firstMark = i + 1;
    }
  }

  /// Whether the next part, the one of [node], counts together with what comes
  /// behind it.
  bool _readTogether(_Contractions node) {
    // As many as come one after the other. Whatever begins something that counts
    // together counts together itself.
    var together = node;
    var end = _part + 1;
    while (together.next.isNotEmpty) {
      if (end == _parts.length) {
        if (_index == _text.length) break;
        final before = _part;
        _readParts();
        end -= before;
      }
      final next = together.next[_parts[end]];
      if (next == null) break;
      together = next;
      end++;
    }

    // A mark also counts with them if others are between, none of them of its class.
    int? last;
    for (var i = end; i < _parts.length && together.next.isNotEmpty;) {
      final combiningClass = _table.classOf(_parts[i]);
      if (combiningClass == 0) break;
      final next = combiningClass == last ? null : together.next[_parts[i]];
      if (next == null) {
        last = combiningClass;
        i++;
      } else {
        together = next;
        _parts.removeAt(i);
      }
    }
    if (!identical(together, node)) {
      _part = end;
      _element = together.element;
      _elementEnd = _element + together.count;
      return true;
    }

    if (node.consonants.isNotEmpty) {
      if (_part + 1 == _parts.length) _readParts();
      if (_part + 1 < _parts.length && node.countsAfter(_parts[_part + 1])) {
        // The consonant is the next part.
        _second = _parts[_part++];
      }
    }
    return false;
  }
}

/// What counts together after some characters.
class _Contractions {
  /// By the character that comes next.
  final Map<int, _Contractions> next = {};

  /// The elements of the characters until here. The first character has them in the
  /// runs of the table.
  late int element;
  late int count;

  /// The consonants before which this one is written and after which it counts.
  Set<int> consonants = const {};

  bool countsAfter(int character) => consonants.contains(character);
}

/// The elements of all characters, and what counts together.
class _Table {
  new() {
    var read = _Numbers(kLowerWeights);
    final lowers = <int>[];
    while (!read.isAtEnd) {
      lowers.add(read.next() << 5 | read.next());
    }

    final primaries = <int>[];
    final lower = <int>[];
    var primary = 0;
    void readElements(int count) {
      for (var i = 0; i < count; i++) {
        primaries.add(primary += read.nextSigned());
        lower.add(lowers[read.next()]);
      }
    }

    read = _Numbers(kElements);
    final starts = <int>[];
    final lengths = <int>[];
    final elements = <int>[];
    var character = 0;
    while (!read.isAtEnd) {
      starts.add(character += read.next());
      elements.add(primaries.length);
      final run = read.next() - 1;
      if (run < 0) {
        final count = read.next();
        lengths.add(-count);
        readElements(count);
        character++;
      } else {
        lengths.add(run);
        readElements(1);
        character += 1 + (run >> 1);
        if (run.isOdd) primary += run >> 1;
      }
    }

    read = _Numbers(kContractions);
    primary = 0;
    while (!read.isAtEnd) {
      final characters = [for (var i = read.next(); i > 0; i--) read.next()];
      final count = read.next();
      var node = contractions[characters.first] ??= .new();
      for (final character in characters.skip(1)) {
        node = node.next[character] ??= .new();
      }
      node
        ..element = primaries.length
        ..count = count;
      readElements(count);
    }
    read = _Numbers(kCombiningClasses);
    character = 0;
    while (!read.isAtEnd) {
      final first = character + read.next();
      final last = first + read.next();
      final combiningClass = read.next();
      for (character = first; character <= last; character++) {
        _classes[character] = combiningClass;
      }
    }
    read = _Numbers(kSwapped);
    while (!read.isAtEnd) {
      List<int> readAll() => [
        for (var i = read.next(); i > 0; i--) read.next(),
      ];
      final vowels = readAll();
      final consonants = {
        for (final [first, last] in readAll().slices(2))
          for (var character = first; character <= last; character++) character,
      };
      for (final vowel in vowels) {
        (contractions[vowel] ??= .new()).consonants = consonants;
      }
    }
    read = _Numbers(kDecompositions);
    character = 0;
    primary = 0;
    while (!read.isAtEnd) {
      character += read.next();
      final parts = [primary += read.nextSigned()];
      for (var i = read.next(); i > 0; i--) {
        parts.add(read.next());
      }
      _parts[character] = parts;
      if (_classes[parts.first] case final combiningClass?) {
        _classes[character] = combiningClass;
      }
    }

    this.starts = Int32List.fromList(starts);
    this.lengths = Int16List.fromList(lengths);
    this.elements = Uint16List.fromList(elements);
    _primaries = Int32List.fromList(primaries);
    _lowers = Uint16List.fromList(lower);
  }

  /// The first character of each run, in order.
  late final Int32List starts;

  /// How many characters come behind the first one of a run, times 2, and 1 more if
  /// each of them has the next weight. Below 0 the run is one character with so many
  /// elements.
  late final Int16List lengths;

  /// The first element of each run.
  late final Uint16List elements;

  /// The weights of each element on the first level, and on the others.
  late final Int32List _primaries;
  late final Uint16List _lowers;

  /// What counts together, by its first character.
  final Map<int, _Contractions> contractions = {};

  /// The parts of the characters that Unicode takes apart, as far as it does.
  final Map<int, List<int>> _parts = {};

  /// The class of each combining character, or of its first part.
  final Map<int, int> _classes = {};

  int classOf(int character) =>
      character < 0x300 ? 0 : _classes[character] ?? 0;

  List<int> partsOf(int character) => _parts[character] ?? [character];

  int weightOf(int element, _Level level) => switch (level) {
    .letter => _primaries[element],
    .accent => _lowers[element] >> 5,
    .letterCase => _lowers[element] & 0x1f,
  };

  /// The run that has [character], or -1.
  int runOf(int character) =>
      character < _runs.length ? _runs[character] : _findRun(character);

  /// The run of each character before the signs, for the letters of most scripts.
  late final Int16List _runs = .fromList(.generate(0x2000, _findRun));

  int _findRun(int character) {
    var low = 0;
    var high = starts.length;
    while (high - low > 1) {
      final middle = (low + high) >> 1;
      if (starts[middle] <= character) {
        low = middle;
      } else {
        high = middle;
      }
    }
    final length = lengths[low];
    return character - starts[low] <= (length < 0 ? 0 : length >> 1) ? low : -1;
  }
}

/// The weight of a character that has none in the table. On the first level it is
/// behind all others, in the order of [_Group] and then of the code points.
int _computedWeight(int character, _Level level) {
  if (level != .letter) return _kCommonWeight;
  if (_isHan(character)) return _Group.han.start + character;
  for (final (first, last, group) in _kComputed) {
    if (character >= first && character <= last) return group.start + character;
  }
  return _Group.unknown.start + character;
}

bool _isHan(int character) => character >= 0x4e00 && character < 0xa000;

/// How many code units a character takes.
int _unitsOf(int character) => character.bitLength > 16 ? 2 : 1;

/// Characters whose order is that of their code points. Behind them are only two
/// that `tools/lib/collation_table.dart` writes into the table.
enum _Group {
  tangut,
  tangutComponents,
  nushu,
  khitan,
  han,

  /// Han that came to Unicode later.
  hanExtensions,

  /// No character, or one for private use.
  unknown;

  int get start => 0x10000 + index * 0x110000;
}

const _kComputed = <(int first, int last, _Group group)>[
  (0x3400, 0x4dbf, .hanExtensions),
  (0x17000, 0x187ff, .tangut),
  (0x18800, 0x18aff, .tangutComponents),
  (0x18b00, 0x18cd5, .khitan),
  (0x18cff, 0x18cff, .khitan),
  (0x18d00, 0x18d1e, .tangut),
  (0x18d80, 0x18df2, .tangutComponents),
  (0x1b170, 0x1b2fb, .nushu),
  (0x20000, 0x2a6df, .hanExtensions),
  (0x2a700, 0x2b81d, .hanExtensions),
  (0x2b820, 0x2cead, .hanExtensions),
  (0x2ceb0, 0x2ebe0, .hanExtensions),
  (0x2ebf0, 0x2ee5d, .hanExtensions),
  (0x30000, 0x3134a, .hanExtensions),
  (0x31350, 0x33479, .hanExtensions),
];

/// The weight of a letter without an accent, and of a small one.
const _kCommonWeight = 1;

/// Reads numbers as `tools/lib/collation_table.dart` writes them.
class _Numbers(final String _text) {
  int _index = 0;

  bool get isAtEnd => _index == _text.length;

  int next() {
    var number = 0;
    for (var place = 1; ; place *= 27) {
      final digit = _text.codeUnitAt(_index++) - 0x28;
      number += digit * place;
      if (digit < 60) return number;
    }
  }

  int nextSigned() {
    final number = next();
    return number.isOdd ? -(number >> 1) - 1 : number >> 1;
  }
}
