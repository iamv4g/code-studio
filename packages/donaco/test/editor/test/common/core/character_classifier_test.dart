// Upstream: src/vs/editor/test/common/core/characterClassifier.test.ts

import 'package:donaco/src/base/common/char_code.dart';
import 'package:donaco/src/editor/common/core/character_classifier.dart';
import 'package:test/test.dart';

void main() {
  group('CharacterClassifier', () {
    test('works', () {
      final classifier = CharacterClassifier(0);

      expect(classifier.get(-1), 0);
      expect(classifier.get(0), 0);
      expect(classifier.get(CharCode.a), 0);
      expect(classifier.get(CharCode.b), 0);
      expect(classifier.get(CharCode.z), 0);
      expect(classifier.get(255), 0);
      expect(classifier.get(1000), 0);
      expect(classifier.get(2000), 0);

      classifier.set(CharCode.a, 1);
      classifier.set(CharCode.z, 2);
      classifier.set(1000, 3);

      expect(classifier.get(-1), 0);
      expect(classifier.get(0), 0);
      expect(classifier.get(CharCode.a), 1);
      expect(classifier.get(CharCode.b), 0);
      expect(classifier.get(CharCode.z), 2);
      expect(classifier.get(255), 0);
      expect(classifier.get(1000), 3);
      expect(classifier.get(2000), 0);
    });
  });

  // Not in upstream's file.

  test('0 is stored below 256, and is the default from there', () {
    final classifier = CharacterClassifier(7)
      ..set(255, 0)
      ..set(256, 0);
    expect(classifier.get(255), 0);
    expect(classifier.get(256), 7);
  });

  test('clear brings the default back', () {
    final classifier = CharacterClassifier(7)
      ..set(CharCode.a, 1)
      ..set(1000, 1)
      ..clear();
    expect(classifier.get(CharCode.a), 7);
    expect(classifier.get(1000), 7);
  });

  test('CharacterSet', () {
    final set = CharacterSet()
      ..add(CharCode.a)
      ..add(1000);
    expect(set.has(CharCode.a), isTrue);
    expect(set.has(1000), isTrue);
    expect(set.has(CharCode.b), isFalse);
    set.clear();
    expect(set.has(CharCode.a), isFalse);
    expect(set.has(1000), isFalse);
  });
}
