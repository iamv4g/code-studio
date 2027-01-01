import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart';

void main() {
  test('a browser has nothing that searches beside the editor', () {
    expect(expressionSearcherInBackground == null, kIsWeb);
  });
}
