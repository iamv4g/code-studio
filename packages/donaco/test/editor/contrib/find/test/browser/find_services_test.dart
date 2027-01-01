import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

void main() {
  test('begins without a choice', () {
    final memory = FindMemory();
    expect(memory.choices, (
      isRegex: false,
      wholeWord: false,
      matchCase: false,
      preserveCase: false,
    ));
  });
}
