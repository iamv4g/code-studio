import 'dart:collection';
import 'dart:typed_data';

import 'grammar_source.dart';
import 'pack_version.dart';
import 'raw_grammar.dart';
import 'regex/expression_pack.dart';
import 'regex/pack_bytes.dart';
import 'rule.dart';

const _kMark = 0x6d747864;
final _version = int.parse(kPackVersion, radix: 16);

/// The numbers of 32 bits in front: [_kMark], the [_version], the length of the whole
/// in bytes, and the checksum of what follows.
const _kHeadLength = 16;

/// What a value of the JSON is, in the lowest bits of its number.
enum _Kind {
  /// Null, false or true.
  constant,

  /// The number that a text says.
  number,
  text,
  map,
  list;

  static const bits = 3;
}

/// Stores the grammar [text] with the programs of its expressions, so that a line
/// needs neither its JSON nor a compiler. [text] is JSON, or a property list in XML.
///
/// The result is a copy of the grammar and never takes its place: another version of
/// this package cannot use it, and a `GrammarRegistry` then reads the text again. Who
/// keeps it has to know from which text it was made, and to make a new one when that
/// changes.
///
/// It takes as long as reading and compiling all expressions of the grammar, which
/// can be 100 ms and more. Throws a [FormatException] when [text] is no grammar.
Uint8List packGrammar(String text) {
  try {
    return _Packer().pack(text);
  } on StackOverflowError {
    throw const FormatException('The grammar has too many rules in each other');
  }
}

class _Packer {
  final Map<String, int> _texts = {};
  final ExpressionPacker _packer = ExpressionPacker();

  Uint8List pack(String text) {
    final source = GrammarText(text);
    final grammar = source.grammar;
    _addExpressions(grammar.json);
    final root = PackWriter();
    _entries(root, grammar.json);
    final hidden = PackWriter();
    grammar.hiddenNames.map(_textOf).forEach(hidden.number);

    final body = PackWriter()
      ..section([...source.included.map(_written)])
      ..section([root, hidden])
      ..section([..._texts.keys.map(_written)]);
    _packer.writeTo(body);
    final bytes = body.toBytes();
    final length = _kHeadLength + bytes.length;
    final result = Uint8List((length + 15) & ~15)..setAll(_kHeadLength, bytes);
    final head = Uint32List.sublistView(result);
    head[0] = _kMark;
    head[1] = _version;
    head[2] = result.length;
    head[3] = _checksumOf(head);
    return result;
  }

  int _textOf(String text) => _texts[text] ??= _texts.length;

  /// Those come first, so that the number of a text is also that of its expression.
  void _addExpressions(Object? node) {
    switch (node) {
      case final Map<String, Object?> map:
        for (final MapEntry(:key, :value) in map.entries) {
          if (value is String &&
              _expressionKeys.contains(key) &&
              !_texts.containsKey(value)) {
            final source = RegExpSource(value);
            // What stands in place of the references is only known in a line.
            if (_ends.contains(key) && source.hasBackReferences) continue;
            _textOf(value);
            _packer.add(ExpressionCache.read(source.text));
          }
          _addExpressions(value);
        }
      case final List<Object?> list:
        list.forEach(_addExpressions);
    }
  }

  static const _ends = {'end', 'while'};
  static const _expressionKeys = {'match', 'begin', ..._ends};

  void _entries(PackWriter writer, Map<String, Object?> map) =>
      map.forEach((key, value) {
        writer.number(_textOf(key));
        _value(writer, value);
      });

  void _value(PackWriter writer, Object? value) {
    void add(_Kind kind, int number) =>
        writer.number(number << _Kind.bits | kind.index);
    void addPart(_Kind kind, void Function(PackWriter part) write) {
      final part = PackWriter();
      write(part);
      final bytes = part.toBytes();
      add(kind, bytes.length);
      writer.bytes(bytes);
    }

    switch (value) {
      case null:
        add(.constant, 0);
      case final bool value:
        add(.constant, value ? 2 : 1);
      case final num value:
        add(.number, _textOf('$value'));
      case final String value:
        add(.text, _textOf(value));
      case final Map<String, Object?> map:
        addPart(.map, (part) => _entries(part, map));
      case final List<Object?> list:
        addPart(.list, (part) {
          for (final value in list) {
            _value(part, value);
          }
        });
      case _:
        throw ArgumentError.value(value, 'value', 'is not of JSON');
    }
  }

  static PackWriter _written(String text) {
    final units = text.codeUnits;
    final isWide = units.any((unit) => unit > 0xff);
    return PackWriter()
      ..number(isWide ? 1 : 0)
      ..bytes([
        for (final unit in units) ...[unit & 0xff, if (isWide) unit >> 8],
      ]);
  }
}

/// Mixes the length and all numbers behind the head. Another number at one place
/// always gives another result.
///
/// Four sums at once take a third of the time of one, because none waits for another.
int _checksumOf(Uint32List numbers) {
  var a = numbers[2];
  var (b, c, d) = (1, 2, 3);
  for (var i = _kHeadLength >> 2; i < numbers.length; i += 4) {
    a = _mix(a, numbers[i]);
    b = _mix(b, numbers[i + 1]);
    c = _mix(c, numbers[i + 2]);
    d = _mix(d, numbers[i + 3]);
  }
  return _mix(_mix(_mix(a, b), c), d);
}

/// Different for each [sum] with the same [number], and for each [number] with the same
/// [sum].
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
int _mix(int sum, int number) {
  // Less than 2^53, so that it is the same on the web.
  final result = ((sum ^ number) * 0x12d3d) & 0xffffffff;
  return result ^ result >> 15;
}

/// What [packGrammar] gave, of which only what a line needs is read.
class PackedGrammar._(PackReader reader, final ExpressionCache _expressions)
    implements IGrammarSource {
  /// Its expressions go into [expressions] when a rule with them is read.
  ///
  /// Throws a [FormatException] if [bytes] are not a whole pack of this version. That
  /// is found out here and at once: a line could not wait for the text of the grammar.
  factory(Uint8List bytes, ExpressionCache expressions) {
    // A part of a file can begin at a place where no number may stand.
    if (bytes.offsetInBytes & 3 != 0) bytes = Uint8List.fromList(bytes);
    if (bytes.length < _kHeadLength || bytes.length & 15 != 0) {
      throw const FormatException('The pack is not whole');
    }
    final head = Uint32List.sublistView(bytes);
    if (head[0] != _kMark) throw const FormatException('This is no pack');
    if (head[1] != _version) {
      throw const FormatException('The pack is of another version');
    }
    if (head[2] != bytes.length || head[3] != _checksumOf(head)) {
      throw const FormatException('The pack is not whole');
    }
    return PackedGrammar._(
      PackReader(bytes, _kHeadLength, bytes.length),
      expressions,
    );
  }

  @override
  final Set<String> included = () {
    final names = PackSection(reader);
    return {for (var i = 0; i < names.length; i++) _textFrom(names[i])};
  }();

  /// Behind the includes, which are read first.
  final PackReader _rest = reader;

  @override
  late final RawGrammar grammar = RawGrammar(_Pack(_rest, _expressions).root);
}

String _textFrom(PackReader reader) {
  final isWide = reader.number() == 1;
  final PackReader(:bytes, :at, :end) = reader;
  if (!isWide) return String.fromCharCodes(bytes, at, end);
  return String.fromCharCodes([
    for (var i = at; i < end; i += 2) bytes[i] | bytes[i + 1] << 8,
  ]);
}

/// The parts of a pack behind its includes.
class _Pack(PackReader reader, final ExpressionCache _cache) {
  final PackSection _roots = PackSection(reader);
  final PackSection _texts = PackSection(reader);
  final ExpressionPack _expressions = ExpressionPack(reader);
  late final List<String?> _known = List.filled(_texts.length, null);

  late final Map<String, Object?> root = _PackedRoot(this, _roots[0]);

  Set<String> get hiddenNames => {..._roots[1].numbers().map(text)};

  String text(int index) => _known[index] ??= () {
    final result = _textFrom(_texts[index]);
    if (index < _expressions.length) {
      _cache.offer(RegExpSource(result).text, () => _expressions[index]);
    }
    return result;
  }();

  Object? value(PackReader reader) {
    final number = reader.number();
    final rest = number >> _Kind.bits;
    return switch (_Kind.values[number & (1 << _Kind.bits) - 1]) {
      .constant => const [null, false, true][rest],
      .number => num.parse(text(rest)),
      .text => text(rest),
      .map => _PackedMap(this, reader.part(rest)),
      .list => () {
        final part = reader.part(rest);
        final result = <Object?>[];
        while (!part.isAtEnd) {
          result.add(value(part));
        }
        return result;
      }(),
    };
  }
}

/// An object of the JSON. The objects in it are read when one of them is asked for,
/// and are the same each time: they stand for the rules.
class _PackedMap(final _Pack _pack, final PackReader _reader)
    extends UnmodifiableMapBase<String, Object?> {
  late final Map<String, Object?> _entries = () {
    final result = <String, Object?>{};
    while (!_reader.isAtEnd) {
      final key = _pack.text(_reader.number());
      result[key] = _pack.value(_reader);
    }
    return result;
  }();

  @override
  Object? operator [](Object? key) => _entries[key];

  @override
  Iterable<String> get keys => _entries.keys;
}

class _PackedRoot(super._pack, super._reader)
    extends _PackedMap
    implements IHiddenNames {
  @override
  late final Set<String> hiddenNames = _pack.hiddenNames;
}
