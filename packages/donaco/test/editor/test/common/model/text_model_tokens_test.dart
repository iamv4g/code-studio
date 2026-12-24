// Upstream: src/vs/editor/test/common/model/textModelTokens.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model_tokens.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

void main() {
  group('RangePriorityQueueImpl', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('addRange', () {
      final ranges = <OffsetRange>[];
      void expectRanges(List<String> expected) =>
          expect(ranges.map((range) => '$range'), expected);

      OffsetRange(0, 2).addTo(ranges);
      OffsetRange(10, 13).addTo(ranges);
      OffsetRange(20, 24).addTo(ranges);
      expectRanges(['[0, 2)', '[10, 13)', '[20, 24)']);

      OffsetRange(2, 10).addTo(ranges);
      expectRanges(['[0, 13)', '[20, 24)']);

      OffsetRange(14, 19).addTo(ranges);
      expectRanges(['[0, 13)', '[14, 19)', '[20, 24)']);

      OffsetRange(10, 22).addTo(ranges);
      expectRanges(['[0, 24)']);

      OffsetRange(-1, 29).addTo(ranges);
      expectRanges(['[-1, 29)']);

      OffsetRange(-10, -5).addTo(ranges);
      expectRanges(['[-10, -5)', '[-1, 29)']);
    });

    test('addRangeAndResize', () {
      final queue = RangePriorityQueue()
        ..addRange(OffsetRange(0, 20))
        ..addRange(OffsetRange(100, 120))
        ..addRange(OffsetRange(200, 220));
      void expectRanges(List<String> expected) =>
          expect(queue.ranges.map((range) => '$range'), expected);

      // disjoint
      queue.addRangeAndResize(25, 27, 0);
      expectRanges(['[0, 20)', '[98, 118)', '[198, 218)']);

      queue.addRangeAndResize(19, 20, 0);
      expectRanges(['[0, 19)', '[97, 117)', '[197, 217)']);

      queue.addRangeAndResize(19, 97, 0);
      expectRanges(['[0, 39)', '[119, 139)']);

      queue.addRangeAndResize(-1000, 1000, 0);
      expectRanges([]);
    });
  });
}
