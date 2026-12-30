import 'dart:typed_data';

/// Writes numbers and bytes one after the other, for a [PackReader].
class PackWriter {
  final BytesBuilder _bytes = BytesBuilder();

  /// Writes [value], which has at most 32 bits, in as few bytes as it needs. One
  /// that is negative needs the most.
  void number(int value) {
    var rest = value & 0xffffffff;
    while (rest > 0x7f) {
      _bytes.addByte(rest & 0x7f | 0x80);
      rest >>= 7;
    }
    _bytes.addByte(rest);
  }

  void bytes(List<int> bytes) => _bytes.add(bytes);

  /// Writes what each of [parts] has, so that each can be found alone.
  void section(List<PackWriter> parts) {
    number(parts.length);
    for (final part in parts) {
      number(part._bytes.length);
    }
    for (final part in parts) {
      bytes(part._bytes.toBytes());
    }
  }

  Uint8List toBytes() => _bytes.toBytes();
}

/// Reads what a [PackWriter] wrote, from [at] to before [end].
class PackReader(final Uint8List bytes, var int at, final int end) {
  new of(Uint8List bytes) : this(bytes, 0, bytes.length);

  bool get isAtEnd => at == end;

  int number() {
    var byte = bytes[at++];
    if (byte < 0x80) return byte;
    var result = byte & 0x7f;
    for (var shift = 7; ; shift += 7) {
      byte = bytes[at++];
      result |= (byte & 0x7f) << shift;
      if (byte < 0x80) return result;
    }
  }

  /// All numbers to the [end].
  List<int> numbers() {
    final result = <int>[];
    while (!isAtEnd) {
      result.add(number());
    }
    return result;
  }

  /// The next [length] bytes alone. This one goes on behind them.
  PackReader part(int length) => PackReader(bytes, at, at += length);
}

/// The parts of a `PackWriter.section`, each of which is found at once. [reader] goes
/// on behind them.
class PackSection(PackReader reader) {
  final Uint8List _bytes = reader.bytes;

  /// Where the parts begin, and where the last one ends.
  final Uint32List _starts = Uint32List(reader.number() + 1);

  this {
    for (var i = 1; i < _starts.length; i++) {
      _starts[i] = _starts[i - 1] + reader.number();
    }
    final first = reader.at;
    for (var i = 0; i < _starts.length; i++) {
      _starts[i] += first;
    }
    reader.at = _starts.last;
  }

  int get length => _starts.length - 1;

  PackReader operator [](int index) =>
      PackReader(_bytes, _starts[index], _starts[index + 1]);
}
