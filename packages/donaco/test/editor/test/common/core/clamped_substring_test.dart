import 'package:donaco/src/editor/common/core/clamped_substring.dart';
import 'package:test/test.dart';

void main() {
  test('clampedSubstring', () {
    expect('abcd'.clampedSubstring(1, 3), 'bc');
    expect('abcd'.clampedSubstring(3, 1), 'bc');
    expect('abcd'.clampedSubstring(2, 9), 'cd');
    expect('abcd'.clampedSubstring(-2, 1), 'a');
    expect('abcd'.clampedSubstring(9, 2), 'cd');
    expect('abcd'.clampedSubstring(5, 9), '');
    expect(''.clampedSubstring(0, 1), '');
  });
}
