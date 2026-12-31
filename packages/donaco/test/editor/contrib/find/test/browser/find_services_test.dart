import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

void main() {
  test('begins without a choice and without anything that was typed', () {
    final memory = FindMemory();
    expect(memory.choices, (
      isRegex: false,
      wholeWord: false,
      matchCase: false,
      preserveCase: false,
    ));
    expect(memory.searches, isEmpty);
    expect(memory.replacements, isEmpty);
  });
}
