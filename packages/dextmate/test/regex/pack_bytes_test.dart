import 'dart:typed_data';

import 'package:dextmate/src/regex/pack_bytes.dart';
import 'package:test/test.dart';

void main() {
  test('numbers of each length', () {
    const numbers = [
      ...[0, 1, 0x7f, 0x80, 0x3fff, 0x4000, 0x1fffff, 0x200000],
      ...[0xfffffff, 0x10000000, 0x7fffffff, 0x80000000, 0xffffffff],
    ];
    final writer = PackWriter();
    numbers.forEach(writer.number);
    final bytes = writer.toBytes();
    expect(bytes, hasLength(1 + 1 + 1 + 2 + 2 + 3 + 3 + 4 + 4 + 5 * 4));
    expect(PackReader.of(bytes).numbers(), numbers);
  });

  test('a negative number has 32 bits', () {
    final reader = PackReader.of((PackWriter()..number(-2)).toBytes());
    expect((Int32List(1)..[0] = reader.number()).single, -2);
  });

  test('the parts of a section are found alone', () {
    PackWriter part(List<int> bytes) => PackWriter()..bytes(bytes);
    final writer = PackWriter()
      ..number(9)
      ..section([
        part([1, 2]),
        part([]),
        part([3]),
      ])
      ..section([])
      ..number(7);
    final reader = PackReader.of(writer.toBytes());
    expect(reader.number(), 9);
    final section = PackSection(reader);
    expect(section.length, 3);
    expect(section[2].numbers(), [3]);
    expect(section[0].numbers(), [1, 2]);
    expect(section[1].isAtEnd, isTrue);
    expect(PackSection(reader).length, 0);
    expect((reader.number(), reader.isAtEnd), (7, true));
  });

  test('a part is read beside the rest', () {
    final reader = PackReader.of(Uint8List.fromList([1, 2, 3]));
    final part = reader.part(2);
    expect(reader.numbers(), [3]);
    expect(part.numbers(), [1, 2]);
  });
}
