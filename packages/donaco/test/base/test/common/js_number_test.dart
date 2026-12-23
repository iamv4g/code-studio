import 'package:donaco/src/base/common/js_number.dart';
import 'package:test/test.dart';

void main() {
  test('formatJsNumber', () {
    // What `String(value)` gives in JavaScript.
    final expected = {
      1.0: '1',
      -3.0: '-3',
      10.0: '10',
      0.5: '0.5',
      -2.25: '-2.25',
      0.1: '0.1',
      1e-7: '1e-7',
      9007199254740991.0: '9007199254740991',
      1e21: '1e+21',
      double.infinity: 'Infinity',
    };
    for (final MapEntry(key: value, value: text) in expected.entries) {
      expect(formatJsNumber(value), text);
    }
    expect(formatJsNumber(0), '0');
    expect(formatJsNumber(-0.0), '0');
    expect(formatJsNumber(double.nan), 'NaN');
  });
}
