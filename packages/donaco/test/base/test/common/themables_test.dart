import 'package:donaco/src/base/common/themables.dart';
import 'package:test/test.dart';

// Upstream has no tests for themables.ts. These functions keep the compiler from
// making one constant of two equal values.
ThemeColor _color(String id) => ThemeColor(id);
ThemeIcon _icon(String id, [String? color]) =>
    ThemeIcon(id, color: color == null ? null : ThemeColor(color));

void main() {
  test('ThemeColor compares its id', () {
    expect(_color('a'), _color('a'));
    expect(_color('a').hashCode, _color('a').hashCode);
    expect(_color('a'), isNot(_color('b')));
    expect(_color('a'), isNot(_icon('a')));
  });

  test('ThemeIcon compares its id and its color', () {
    final icon = _icon('a', 'red');
    expect(icon, _icon('a', 'red'));
    expect(icon.hashCode, _icon('a', 'red').hashCode);
    expect(icon, isNot(_icon('b', 'red')));
    expect(icon, isNot(_icon('a', 'blue')));
    expect(icon, isNot(_icon('a')));
  });

  test('toString', () {
    expect('${_color('a')}', 'ThemeColor(a)');
    expect('${_icon('a')}', 'ThemeIcon(a)');
    expect('${_icon('a', 'red')}', 'ThemeIcon(a, red)');
  });
}
