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

  int compare(String a, String b) {
    final shorter = a.length < b.length ? a.length : b.length;
    var start = 0;
    while (start < shorter && a.codeUnitAt(start) == b.codeUnitAt(start)) {
      start++;
    }
    if (start == a.length && start == b.length) return 0;

    var firstDifference = 0;
    for (var i = start; ; i++) {
      final unitA = i < a.length ? a.codeUnitAt(i) : -1;
      final unitB = i < b.length ? b.codeUnitAt(i) : -1;
      if (unitA >= 0x80 || unitB >= 0x80) break;
      final weightA = unitA < 0 ? 0 : _asciiWeights[unitA];
      final weightB = unitB < 0 ? 0 : _asciiWeights[unitB];
      if (unitA < 0 || unitB < 0) {
        // The rest may have no weight.
        if (unitA < 0 && unitB < 0) return firstDifference;
        if (weightA == 0 && weightB == 0) break;
        return unitA < 0 ? -1 : 1;
      }
      if (weightA == 0 || weightB == 0) break;
      if (weightA != weightB) return weightA < weightB ? -1 : 1;
      if (firstDifference == 0 && unitA != unitB) {
        // The same letter: a small one is less.
        firstDifference = unitA > unitB ? -1 : 1;
      }
    }

    // A character can count together with those before it, but not one of ASCII and
    // no Han character.
    if (!_isStart(a, start) || !_isStart(b, start)) {
      do {
        start--;
      } while (start > 0 && !_isStart(a, start));
      if (start < 0) start = 0;
    }
    final table = _table ??= _Table();
    final readerA = _first ??= _Reader(table);
    final readerB = _second ??= _Reader(table);
    for (var level = 0; level < 3; level++) {
      readerA.start(a, start);
      readerB.start(b, start);
      while (true) {
        final weightA = readerA.next(level);
        final weightB = readerB.next(level);
        if (weightA != weightB) return weightA < weightB ? -1 : 1;
        if (weightA == 0) break;
      }
    }
    return 0;
  }

  static bool _isStart(String text, int index) {
    if (index >= text.length) return true;
    final unit = text.codeUnitAt(index);
    return unit < 0x80 || unit >= 0x4e00 && unit < 0xa000;
  }
}

/// The weight of each character of ASCII on the first level, or 0. Upper and lower
/// case of a letter have the same.
final Uint8List _asciiWeights = () {
  const signs = '\t\n\v\f\r _-,;:!?.\'"()[]{}@*/\\&#%`^+<=>|~\$0123456789';
  final weights = Uint8List(0x80);
  for (var i = 0; i < signs.length; i++) {
    weights[signs.codeUnitAt(i)] = i + 1;
  }
  for (var i = 0; i < 26; i++) {
    weights[0x41 + i] = weights[0x61 + i] = signs.length + 1 + i;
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
    _elementEnd = _element = 0;
    _parts.clear();
    _part = 0;
    _second = _third = -1;
  }

  /// The next weight of [level] that is not 0, or 0 at the end.
  int next(int level) {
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
        var end = _index + (character >= 0x10000 ? 2 : 1);
        if (character >= 0x4e00 && character < 0xa000) {
          _index = end;
          return level == 0 ? _Group.han.start + character : _kCommonWeight;
        }
        if (end < _text.length && _text.codeUnitAt(end) >= 0xb7) {
          final next = getNextCodePoint(_text, _text.length, end);
          if (_table.canGoOn.contains(character)) {
            final node = _table.contractions[character];
            if (node == null || !node.countsAfter(next)) {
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
        return level == 0 && length.isOdd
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
      _index += character >= 0x10000 ? 2 : 1;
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
    // As many as come one after the other.
    _Contractions? longest;
    var end = _part + 1;
    var i = end;
    for (_Contractions? next = node; next != null; i++) {
      if (next.count > 0) {
        longest = next;
        end = i;
      }
      if (next.next.isEmpty) break;
      if (i == _parts.length) {
        if (_index == _text.length) break;
        final before = _part;
        _readParts();
        i -= before;
        end -= before;
      }
      next = next.next[_parts[i]];
    }

    // A mark also counts with them if others are between, none of them of its class.
    var together = longest ?? node;
    var last = 0;
    for (var i = end; i < _parts.length && together.next.isNotEmpty;) {
      final combiningClass = _table.classOf(_parts[i]);
      if (combiningClass == 0) break;
      final next = combiningClass == last ? null : together.next[_parts[i]];
      if (next != null && next.count > 0) {
        together = longest = next;
        _parts.removeAt(i);
      } else {
        last = combiningClass;
        i++;
      }
    }
    if (longest != null) {
      _part = end;
      _element = longest.element;
      _elementEnd = _element + longest.count;
      return true;
    }

    if (node.consonants.isNotEmpty && _part + 1 == _parts.length) {
      _readParts();
    }
    if (_part + 1 < _parts.length && node.countsAfter(_parts[_part + 1])) {
      // The consonant is the next part.
      _second = _parts[_part++];
    }
    return false;
  }
}

/// What counts together after some characters.
class _Contractions {
  /// By the character that comes next.
  final Map<int, _Contractions> next = {};

  /// The elements of the characters until here, if they count together.
  int element = 0;
  int count = 0;

  /// The first and last ones of the consonants before which this one is written and
  /// after which it counts.
  List<int> consonants = const [];

  bool countsAfter(int character) {
    for (var i = 0; i < consonants.length; i += 2) {
      if (character >= consonants[i] && character <= consonants[i + 1]) {
        return true;
      }
    }
    return false;
  }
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
      final consonants = readAll();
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
    }
    canGoOn.addAll(contractions.keys);
    for (final MapEntry(key: character, value: parts) in _parts.entries) {
      if (_classes[parts.first] case final combiningClass?) {
        _classes[character] = combiningClass;
      }
      if (_goOn(parts)) {
        canGoOn.add(character);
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

  /// The characters that can count together with one behind them that is no mark.
  final Set<int> canGoOn = {};

  /// The parts of the characters that Unicode takes apart, as far as it does.
  final Map<int, List<int>> _parts = {};

  /// The class of each combining character, or of its first part.
  final Map<int, int> _classes = {};

  int classOf(int character) =>
      character < 0x300 ? 0 : _classes[character] ?? 0;

  List<int> partsOf(int character) => _parts[character] ?? [character];

  /// Whether the last of [parts] begin something that counts together with more.
  bool _goOn(List<int> parts) {
    for (var i = 0; i < parts.length; i++) {
      var node = contractions[parts[i]];
      for (final part in parts.skip(i + 1)) {
        node = node?.next[part];
      }
      if (node != null && node.next.isNotEmpty) return true;
    }
    return false;
  }

  int weightOf(int element, int level) => switch (level) {
    0 => _primaries[element],
    1 => _lowers[element] >> 5,
    _ => _lowers[element] & 0x1f,
  };

  /// The run that has [character], or -1.
  int runOf(int character) =>
      character < _runs.length ? _runs[character] : _findRun(character);

  /// The run of each character before the signs, for the letters of most scripts.
  late final Int16List _runs = () {
    final runs = Int16List(0x2000);
    for (var i = 0; i < runs.length; i++) {
      runs[i] = _findRun(i);
    }
    return runs;
  }();

  int _findRun(int character) {
    var low = 0;
    var high = starts.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (starts[middle] <= character) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    final run = low - 1;
    final length = lengths[run];
    return character - starts[run] <= (length < 0 ? 0 : length >> 1) ? run : -1;
  }
}

/// The weight of a character that has none in the table. On the first level it is
/// behind all others, in the order of [_Group] and then of the code points.
int _computedWeight(int character, int level) {
  if (level > 0) return _kCommonWeight;
  for (final (first, last, group) in _kComputed) {
    if (character >= first && character <= last) return group.start + character;
  }
  return _Group.unknown.start + character;
}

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
  (0x4e00, 0x9fff, .han),
  // Twelve in a block for compatibility that are not there for it.
  (0xfa0e, 0xfa29, .han),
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
    return number.isOdd ? -(number + 1 >> 1) : number >> 1;
  }
}
