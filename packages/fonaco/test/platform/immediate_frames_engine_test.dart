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

  /// Waits until [isDone], or for 20 seconds: the computer can have much else to do.
  Future<void> until(bool Function() isDone) async {
    for (var i = 0; i < 400 && !isDone(); i++) {
      await wait(50);
    }
  }

  /// Waits until the engine has told of [count] pictures.
  Future<List<bool>> reports(int count) async {
    await until(() => reported.length >= count);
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
    // The first picture, and those that Flutter makes of itself at the start.
    await reports(1);
    while ((await reports(0)).isNotEmpty) {}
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
      await until(() => emptyCount > 0);
      await wait(50);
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

  test('no letter is lost, and some are drawn at once', () async {
    final drawer = ImmediateFrameDrawer(hasMoreKeys: () => false)
      ..isWanted = true;
    expect(await reports(1), [true]);
    expect(drawer.isWorking, isTrue);
    for (var i = 0; i < 10; i++) {
      text.value += 'a';
      drawer.ask();
      await wait(60);
    }
    // One that comes just when a frame begins is in that frame.
    final letters = await reports(10);
    expect(letters, hasLength(10));
    expect(letters, contains(true));
    text.value += 'b';
    expect(await reports(1), [false]);
    text.value += 'c';
    drawer.ask();
    expect(await reports(1), hasLength(1));
    expect(drawer.isWorking, isTrue);
    drawer.isWanted = false;
  });
}
