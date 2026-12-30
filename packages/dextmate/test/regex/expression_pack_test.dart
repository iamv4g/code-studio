import 'package:dextmate/src/regex/case_folding.dart';
import 'package:dextmate/src/regex/char_set.dart';
import 'package:dextmate/src/regex/expression.dart';
import 'package:dextmate/src/regex/expression_pack.dart';
import 'package:dextmate/src/regex/pack_bytes.dart';
import 'package:dextmate/src/regex/program.dart';
import 'package:test/test.dart';

import 'listing.dart';
import 'patterns.dart';

ExpressionPack _packed(Iterable<Expression?> expressions) {
  final packer = ExpressionPacker();
  expressions.forEach(packer.add);
  final writer = PackWriter();
  packer.writeTo(writer);
  final reader = PackReader.of(writer.toBytes());
  final result = ExpressionPack(reader);
  expect(reader.isAtEnd, isTrue);
  return result;
}

/// All that a scanner and a machine ask an expression for.
List<Object?> _allOf(Expression expression) {
  final Program(
    :code,
    :groupCount,
    :registerCount,
    :sets,
    :masks,
    :first,
    :isTriedOncePerLine,
  ) = expression.program;
  return [
    for (final mask in [
      expression.first,
      expression.behindWord,
      expression.behindBlanks,
      ...expression.needed,
    ])
      mask.toBytes(),
    expression.looksBackAtStart,
    for (final place in Place.values)
      for (final isStart in [false, true])
        expression.canMatchAt(place, isStart: isStart),
    [code, groupCount, registerCount, masks, first, isTriedOncePerLine],
    [for (final table in sets) table.set],
  ];
}

void main() {
  test('expressions are the same as before', () {
    final pack = _packed(kPatterns.map(Expression.new));
    expect(pack.length, kPatterns.length);
    for (final (index, pattern) in kPatterns.indexed) {
      expect(
        _allOf(pack[index]!),
        _allOf(Expression(pattern)),
        reason: pattern,
      );
    }
  });

  test('the patterns here have each instruction', () {
    expect(
      kInstructionNames.difference({
        for (final pattern in kPatterns)
          ...instructionsOf(Expression(pattern).program),
      }),
      isEmpty,
    );
  });

  test('says where one is not valid', () {
    final pack = _packed([Expression('a'), null, Expression('b')]);
    expect([for (var i = 0; i < 3; i++) pack[i] != null], [true, false, true]);
    expect(pack[2]!.program.code, Expression('b').program.code);
  });

  test('sets and masks that are the same are one', () {
    final pack = _packed([Expression(r'\d+a'), Expression(r'b\d*')]);
    final [a, b] = [pack[0]!, pack[1]!];
    expect(b.program.sets.single, same(a.program.sets.single));
    expect(a.first, same(a.needed.last));
  });

  test('the largest and the smallest sets', () {
    final pack = _packed([
      Expression(r'\p{Any}+'),
      Expression(r'\p{L}+'),
      Expression('(?i)[ſ]+'),
    ]);
    expect(pack[0]!.program.sets.single.set, CharSet.any);
    expect(pack[1]!.program.sets.single.hasOther(0x4e00), isTrue);
    expect(
      pack[2]!.program.sets.single.set,
      CaseFolding.equalTo('ſ'.runes.single),
    );
  });
}
