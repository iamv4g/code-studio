import 'package:donaco/src/base/common/hierarchical_kind.dart';
import 'package:test/test.dart';

// Upstream has no test of hierarchicalKind.ts.
void main() {
  group('HierarchicalKind', () {
    const refactor = HierarchicalKind('refactor');
    const extract = HierarchicalKind('refactor.extract');

    test('contains itself and the more precise ones', () {
      expect(refactor.contains(refactor), isTrue);
      expect(refactor.contains(extract), isTrue);
      expect(extract.contains(refactor), isFalse);
      expect(refactor.contains(const HierarchicalKind('refactoring')), isFalse);
      expect(refactor.contains(const HierarchicalKind('source')), isFalse);
      expect(refactor.contains(.empty), isFalse);
    });

    test('empty contains all, none only itself', () {
      for (final kind in [
        refactor,
        HierarchicalKind.none,
        HierarchicalKind.empty,
      ]) {
        expect(HierarchicalKind.empty.contains(kind), isTrue);
      }
      expect(HierarchicalKind.none.contains(.none), isTrue);
      expect(HierarchicalKind.none.contains(refactor), isFalse);
      expect(HierarchicalKind.none.contains(.empty), isFalse);
    });

    test('intersects in both directions', () {
      expect(refactor.intersects(extract), isTrue);
      expect(extract.intersects(refactor), isTrue);
      expect(extract.intersects(const HierarchicalKind('refactor.b')), isFalse);
    });

    test('append', () {
      expect(refactor.append('extract'), extract);
      expect(HierarchicalKind.empty.append('refactor.extract'), extract);
    });
  });
}
