import 'package:code_studio_tools/constants.dart';
import 'package:test/test.dart';

void main() {
  test('constants of a file need the prefix k', () {
    expect(
      checkConstantNames('const kTen = 10; const int _kOne = 1;'),
      isEmpty,
    );
    expect(checkConstantNames('const ten = 10, kOne = 1;'), [
      'the constant ten of the file needs the prefix k',
    ]);
    expect(checkConstantNames('const _ten = 10;'), hasLength(1));
    expect(checkConstantNames('const key = 10;'), hasLength(1));
    expect(checkConstantNames('const markTen = 10;'), hasLength(1));
  });

  test('constants of a type may not have it', () {
    for (final type in [
      'class A',
      'enum A',
      'mixin A',
      'extension A on int',
      'extension type A(int value)',
    ]) {
      final start = type.startsWith('enum') ? 'a;' : '';
      expect(
        checkConstantNames('$type { $start static const ten = 10; }'),
        isEmpty,
      );
      expect(checkConstantNames('$type { $start static const kTen = 10; }'), [
        'the constant kTen of a class may not have the prefix k',
      ]);
    }
  });

  test('other variables are free', () {
    expect(
      checkConstantNames('''
final ten = 10;
var kind = 1;
class A {
  final kTen = 10;
  void f() {
    const one = 1;
  }
}
'''),
      isEmpty,
    );
  });
}
