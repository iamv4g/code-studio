import 'package:code_studio_tools/mutants.dart';
import 'package:test/test.dart';

void main() {
  test('creates one fault per place', () {
    const source = '''
// a < b in a comment
List<int> f(int a, int b) {
  if (a < b && true) return [a + 1];
  return ['a < b'.length];
}
''';
    final mutants = createMutants(source);
    expect(mutants.map((mutant) => mutant.id), [
      'f: a < b && true => !(a < b && true) #1',
      'f: a < b => a <= b #1',
      'f: a < b && true => a < b || true #1',
      'f: true => false #1',
      'f: a + 1 => a - 1 #1',
      'f: 1 => 2 #1',
    ]);
    expect(mutants[1].apply(source), contains('if (a <= b && true)'));
    expect(mutants[1].line, 3);
  });

  test('drops the wrap to 32 bits', () {
    const source = 'int f(int a) => a.toSigned(32);';
    expect(createMutants(source).first.apply(source), 'int f(int a) => a;');
  });

  test('numbers equal faults of a member', () {
    final ids = createMutants('bool f(int a) => a > 0 || a > 0;')
        .map((mutant) => mutant.id);
    expect(
      ids,
      containsAll(['f: a > 0 => a >= 0 #1', 'f: a > 0 => a >= 0 #2']),
    );
  });

  group('Part', () {
    test('has each fault in one part', () {
      final all = [for (var i = 0; i < 10; i++) i];
      final parts = [for (var i = 1; i <= 4; i++) Part.parse('$i/4').of(all)];
      expect(parts, [
        [0, 1],
        [2, 3, 4],
        [5, 6],
        [7, 8, 9],
      ]);
      expect(Part.parse('1/1').of(all), all);
    });

    test('loses no fault when there are more parts than faults', () {
      for (var length = 0; length < 20; length++) {
        final all = [for (var i = 0; i < length; i++) i];
        expect([
          for (var i = 1; i <= 8; i++) ...Part.parse('$i/8').of(all),
        ], all);
      }
    });

    test('takes no part that does not exist', () {
      expect(() => Part.parse('0/4'), throwsArgumentError);
      expect(() => Part.parse('5/4'), throwsArgumentError);
      expect(() => Part.parse('x/4'), throwsFormatException);
    });
  });
}
