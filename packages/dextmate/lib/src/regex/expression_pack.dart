import 'dart:typed_data';

import 'char_set.dart';
import 'expression.dart';
import 'next_mask.dart';
import 'pack_bytes.dart';
import 'program.dart';

/// Writes expressions with their programs, for an [ExpressionPack].
///
/// Expressions of a grammar are often made of the same sets and masks. Each of these
/// is written once.
class ExpressionPacker {
  final List<PackWriter> _expressions = [];
  final _Parts _tables = _Parts();
  final _Parts _sets = _Parts();

  /// Adds [expression], or that there is none.
  void add(Expression? expression) {
    final writer = PackWriter();
    _expressions.add(writer);
    if (expression == null) return;
    final program = expression.program;
    var places = 0;
    for (final (index, (place, isStart)) in _kPlaces.indexed) {
      if (expression.canMatchAt(place, isStart: isStart)) places |= 1 << index;
    }
    final Program(:masks, :code) = program;
    writer
      ..number(places)
      ..number(
        (expression.looksBackAtStart ? 1 : 0) |
            (program.isTriedOncePerLine ? 2 : 0),
      )
      ..number(_mask(expression.first))
      ..number(_mask(expression.behindWord))
      ..number(_mask(expression.behindBlanks))
      ..number(expression.needed.length);
    expression.needed.map(_mask).forEach(writer.number);
    writer
      ..number(program.groupCount)
      ..number(program.registerCount)
      ..number(_table(program.first))
      ..number(masks.length ~/ NextKind.count);
    for (var at = 0; at < masks.length; at += NextKind.count) {
      writer.number(
        _table(Uint8List.sublistView(masks, at, at + NextKind.count)),
      );
    }
    writer.number(program.sets.length);
    for (final table in program.sets) {
      writer.number(_set(table.set));
    }
    writer.number(code.length);
    // Most are small, and the smallest is -1.
    for (final number in code) {
      writer.number(number + 1);
    }
  }

  int _mask(NextMask mask) => _table(mask.toBytes());

  /// One byte for each [NextKind], of which many beside each other are the same.
  int _table(Uint8List bytes) {
    final writer = PackWriter();
    for (var from = 0, to = 1; from < bytes.length; from = to++) {
      while (to < bytes.length && bytes[to] == bytes[from]) {
        to++;
      }
      writer
        ..number(bytes[from])
        ..number(to - from);
    }
    return _tables.add(writer);
  }

  int _set(CharSet set) {
    final bounds = set.bounds;
    final writer = PackWriter()..number(bounds.length);
    var last = 0;
    for (final bound in bounds) {
      writer.number(bound - last);
      last = bound;
    }
    return _sets.add(writer);
  }

  void writeTo(PackWriter writer) => writer
    ..section(_tables._parts)
    ..section(_sets._parts)
    ..section(_expressions);
}

/// Parts of which no two are the same.
class _Parts {
  final List<PackWriter> _parts = [];
  final Map<String, int> _indices = {};

  int add(PackWriter part) =>
      _indices[String.fromCharCodes(part.toBytes())] ??= () {
        _parts.add(part);
        return _parts.length - 1;
      }();
}

final _kPlaces = [
  for (final place in Place.values) ...[(place, false), (place, true)],
];

/// The expressions that an [ExpressionPacker] wrote.
///
/// They match as if they were read from their sources, without the work of reading
/// and compiling them. Only what is asked for is taken out of the bytes.
class ExpressionPack(PackReader reader) {
  final PackSection _tables = PackSection(reader);
  final PackSection _sets = PackSection(reader);
  final PackSection _expressions = PackSection(reader);
  late final List<NextMask?> _knownMasks = List.filled(_tables.length, null);
  late final List<CharTable?> _knownSets = List.filled(_sets.length, null);

  int get length => _expressions.length;

  /// Null if the one with this [index] was not valid.
  Expression? operator [](int index) {
    final reader = _expressions[index];
    return reader.isAtEnd ? null : Expression.of(_PackedFacts(this, reader));
  }

  NextMask _mask(int index) =>
      _knownMasks[index] ??= NextMask.ofBytes(_table(index));

  Uint8List _table(int index) {
    final result = Uint8List(NextKind.count);
    _fill(result, 0, index);
    return result;
  }

  /// Writes the table [index] into [bytes] from [at] on.
  void _fill(Uint8List bytes, int at, int index) {
    final reader = _tables[index];
    while (!reader.isAtEnd) {
      final value = reader.number();
      final end = at + reader.number();
      // The bytes are new, so that nothing has to be done for a 0.
      if (value != 0) bytes.fillRange(at, end, value);
      at = end;
    }
  }

  CharTable _set(int index) => _knownSets[index] ??= () {
    final reader = _sets[index];
    final bounds = Uint32List(reader.number());
    var last = 0;
    for (var i = 0; i < bounds.length; i++) {
      last = bounds[i] = last + reader.number();
    }
    return CharSet.ofBounds(bounds).table;
  }();
}

/// Reads what [ExpressionPacker.add] wrote.
class _PackedFacts(final ExpressionPack _pack, PackReader reader)
    implements IExpressionFacts {
  final int _places = reader.number();
  final int _flags = reader.number();
  final int _first = reader.number();
  final int _behindWord = reader.number();
  final int _behindBlanks = reader.number();

  /// It stands behind the rest, which every expression in use has to know, and is
  /// read when the program is asked for.
  final PackReader _reader = reader;

  @override
  final List<NextMask> needed = [
    for (var i = reader.number(); i > 0; i--) _pack._mask(reader.number()),
  ];

  @override
  NextMask get first => _pack._mask(_first);

  @override
  NextMask get behindWord => _pack._mask(_behindWord);

  @override
  NextMask get behindBlanks => _pack._mask(_behindBlanks);

  @override
  bool get looksBackAtStart => _flags & 1 != 0;

  @override
  bool canMatchAt(Place place, {required bool isStart}) =>
      _places >> (place.index * 2 + (isStart ? 1 : 0)) & 1 != 0;

  @override
  Program makeProgram() {
    final reader = _reader;
    final groupCount = reader.number();
    final registerCount = reader.number();
    final first = _pack._table(reader.number());
    final masks = Uint8List(reader.number() * NextKind.count);
    for (var at = 0; at < masks.length; at += NextKind.count) {
      _pack._fill(masks, at, reader.number());
    }
    final sets = [
      for (var i = reader.number(); i > 0; i--) _pack._set(reader.number()),
    ];
    final code = Int32List(reader.number());
    for (var i = 0; i < code.length; i++) {
      code[i] = reader.number() - 1;
    }
    return Program(
      code: code,
      groupCount: groupCount,
      registerCount: registerCount,
      sets: sets,
      masks: masks,
      first: first,
      isTriedOncePerLine: _flags & 2 != 0,
    );
  }
}
