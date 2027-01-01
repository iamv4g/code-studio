import 'package:donaco/donaco.dart';
import 'package:flutter/animation.dart' show Curves;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/margin_decorations/margin_hover.dart';

void main() {
  // The clock has run for a while.
  var now = 1000;
  final frames = <void Function()>[];
  var paints = 0;
  late MarginHover hover;

  setUp(() {
    now = 1000;
    frames.clear();
    paints = 0;
    hover = MarginHover(
      scheduleAtNextAnimationFrame: (callback) {
        frames.add(callback);
        return toDisposable(() => frames.remove(callback));
      },
      now: () => now,
      onNeedsPaint: () => paints++,
    );
    addTearDown(hover.dispose);
  });

  void nextFrame(int milliseconds) {
    now += milliseconds;
    final callbacks = [...frames];
    frames.clear();
    for (final callback in callbacks) {
      callback();
    }
  }

  test('nothing is seen before the mouse has come', () {
    for (final time in [0, 1000]) {
      now = time;
      expect((hover.isOver, hover.opacity), (false, 0));
    }
  });

  testWidgets('comes in half a second, and then no frame is asked for', (
    tester,
  ) async {
    expect(hover.opacity, 0);
    hover.change(isOver: true, isSeen: true);
    expect((hover.isOver, hover.opacity, paints), (true, 0, 1));
    nextFrame(125);
    expect(hover.opacity, closeTo(Curves.ease.transform(0.25), 1e-9));
    nextFrame(374);
    expect(hover.opacity, lessThan(1));
    expect(frames, hasLength(1));
    nextFrame(1);
    expect(hover.opacity, 1);
    expect(frames, isEmpty);
    expect(paints, 4);
  });

  testWidgets('goes back from where it is, in as much less time', (
    tester,
  ) async {
    hover.change(isOver: true, isSeen: true);
    nextFrame(125);
    final reached = hover.opacity;
    hover.change(isOver: false, isSeen: true);
    expect(hover.opacity, reached);
    expect(frames, hasLength(1));
    final time = 500 * reached;
    now += time.floor();
    expect(hover.opacity, inExclusiveRange(0, 0.01));
    now++;
    expect(hover.opacity, 0);

    hover.change(isOver: false, isSeen: false);
    hover.change(isOver: true, isSeen: true);
    nextFrame(125);
    hover.change(isOver: false, isSeen: true);
    nextFrame(100);
    final left = hover.opacity;
    hover.change(isOver: true, isSeen: true);
    now += (500 * (1 - left)).floor();
    expect(hover.opacity, inExclusiveRange(0.99, 1));
    now++;
    expect(hover.opacity, 1);
  });

  testWidgets('is there at once when nothing of it is seen, or '
      'when nothing may move', (tester) async {
    hover.change(isOver: true, isSeen: false);
    expect((hover.opacity, paints, frames.length), (1, 0, 0));
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    for (final features in const [
      FakeAccessibilityFeatures(disableAnimations: true),
      FakeAccessibilityFeatures(reduceMotion: true),
    ]) {
      tester.platformDispatcher.accessibilityFeaturesTestValue = features;
      for (final isOver in [false, true]) {
        paints = 0;
        hover.change(isOver: isOver, isSeen: true);
        expect(hover.opacity, isOver ? 1 : 0);
        expect((paints, frames.length), (1, 0));
      }
    }
  });
}
