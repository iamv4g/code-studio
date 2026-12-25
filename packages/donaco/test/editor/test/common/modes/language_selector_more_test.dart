import 'package:donaco/src/editor/common/language_selector.dart';
import 'package:test/test.dart';

void main() {
  test('a filter that says nothing else is a usual one', () {
    const filter = LanguageFilter(language: 'dart');
    expect(filter.hasAccessToAllModels, isFalse);
    expect(filter.isExclusive, isFalse);
    expect(filter.isBuiltin, isFalse);
  });
}
