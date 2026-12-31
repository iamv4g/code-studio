/// The engine of Flutter itself, as the tests have it: with a new version these show
/// whether it still does what `ImmediateFrames` needs.
@TestOn('vm')
library;

import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/platform/immediate_frames.dart';

void main() {
  final text = ValueNotifier('');
  late final WidgetsBinding binding;

  /// Of each picture that the engine has told of, whether it was drawn at once.
  final reported = <bool>[];

  Future<void> wait(int milliseconds) =>
      Future.delayed(Duration(milliseconds: milliseconds));

  /// Waits until the engine has told of [count] pictures, or for 5 seconds.
  Future<List<bool>> reports(int count) async {
    for (var i = 0; i < 100 && reported.length < count; i++) {
      await wait(50);
    }
    // Would bring one too many.
    await wait(200);
    final result = [...reported];
    reported.clear();
    return result;
  }

  setUpAll(() async {
    binding = WidgetsFlutterBinding.ensureInitialized();
    runApp(
      ValueListenableBuilder(
        valueListenable: text,
        builder: (_, value, _) =>
            Text(value, textDirection: .ltr, style: const TextStyle()),
      ),
    );
    binding.addTimingsCallback(
      (all) => reported.addAll([
        for (final timing in all) timing.vsyncOverhead == Duration.zero,
      ]),
    );
    await wait(500);
    reported.clear();
  });

  test(
    'an engine with a place draws at once, and one without does not',
    () async {
      final dispatcher = PlatformDispatcher.instance;
      final (begin, draw) = (dispatcher.onBeginFrame, dispatcher.onDrawFrame);
      void drawNow() => dispatcher.scheduleWarmUpFrame(
        beginFrame: () => binding.handleBeginFrame(null),
        drawFrame: binding.handleDrawFrame,
      );
      drawNow();
      expect(await reports(0), isEmpty);
      var emptyCount = 0;
      dispatcher
        ..onBeginFrame = ((_) => emptyCount++)
        ..onDrawFrame = (() {})
        ..scheduleFrame();
      await wait(100);
      dispatcher
        ..onBeginFrame = begin
        ..onDrawFrame = draw;
      expect(emptyCount, 1);
      drawNow();
      expect(await reports(1), [true]);
      // It has taken the place.
      drawNow();
      expect(await reports(0), isEmpty);
      binding.scheduleFrame();
      expect(await reports(1), [false]);
    },
  );

  test('letters are drawn at once', () async {
    final drawer = ImmediateFrameDrawer(hasMoreKeys: () => false)
      ..isWanted = true;
    var beginCount = 0;
    final dispatcher = PlatformDispatcher.instance;
    final begin = dispatcher.onBeginFrame!;
    dispatcher.onBeginFrame = (time) {
      begin(time);
      beginCount++;
    };
    expect(await reports(1), [true]);
    expect(drawer.isWorking, isTrue);
    for (var i = 0; i < 10; i++) {
      final count = beginCount;
      text.value += 'a';
      drawer.ask();
      while (beginCount == count) {
        await wait(5);
      }
    }
    expect(await reports(10), List.filled(10, true));
    text.value += 'b';
    expect(await reports(1), [false]);
    text.value += 'c';
    drawer.ask();
    expect(await reports(1), [true]);
    expect(drawer.isWorking, isTrue);
    drawer.isWanted = false;
  });
}
