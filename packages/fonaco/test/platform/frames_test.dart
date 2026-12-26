import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/platform/frames.dart';

void main() {
  testWidgets('calls once at the next frame, unless it is given up', (
    tester,
  ) async {
    final calls = <String>[];
    scheduleAtNextFrame(() => calls.add('first'));
    scheduleAtNextFrame(() => calls.add('second')).dispose();
    expect(tester.binding.hasScheduledFrame, isTrue);
    expect(calls, isEmpty);
    await tester.pump();
    expect(calls, ['first']);
    await tester.pump();
    expect(calls, ['first']);
  });
}
