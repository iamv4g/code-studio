@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:fonaco/src/platform/immediate_frames.dart';

import '../support/test_engine.dart';

const _kMs = Duration(milliseconds: 1);

class _TestDrawer implements ImmediateFrameDrawer {
  @override
  bool isWanted = false;

  @override
  bool get isWorking => isWanted;

  @override
  void noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final time = TestTime();
  final engine = TestEngine(time);
  final text = ValueNotifier('');
  late final TestEngineBinding binding;

  /// What the last frame has built.
  String? built;

  /// Called while a frame is built.
  void Function()? onBuild;
  late bool hasMoreKeys;

  /// Called while the drawer looks for more keys.
  void Function()? onLook;
  late ImmediateFrameDrawer drawer;

  setUpAll(() async {
    time.zone.run(() {
      binding = TestEngineBinding(engine);
      runApp(
        ValueListenableBuilder(
          valueListenable: text,
          builder: (_, value, _) {
            onBuild?.call();
            built = value;
            return const SizedBox();
          },
        ),
      );
      binding.addPersistentFrameCallback((_) => engine.render(built));
    });
    await time.pass(_kMs * 100);
  });

  ImmediateFrameDrawer create() => time.zone.run(
    () => ImmediateFrameDrawer(
      hasMoreKeys: () {
        onLook?.call();
        return hasMoreKeys;
      },
      now: () => time.now.inMicroseconds,
    ),
  );

  setUp(() async {
    hasMoreKeys = false;
    engine.keepsPlace = true;
    drawer = create()..isWanted = true;
    await time.pass(_kMs * 1100);
    engine
      ..pictures.clear()
      ..lost.clear()
      ..beginCount = 0;
  });

  tearDown(() async {
    onBuild = null;
    onLook = null;
    drawer.isWanted = false;
    await time.pass(_kMs * 5000);
    expect(time.hasEvents, isFalse, reason: 'something runs at rest');
    expect(binding.timingsListenerCount, 0);
    expect(engine.hasRequest, isFalse);
  });

  var letterCount = 0;

  /// Types a letter, and gives the text with it.
  Future<String> type([Duration rest = Duration.zero]) async {
    final result = text.value = '${++letterCount}';
    drawer.ask();
    await time.pass(rest);
    return result;
  }

  List<Object?> contents() => [for (final it in engine.pictures) it.content];
  List<bool> immediate() => [for (final it in engine.pictures) it.isImmediate];

  /// Waits until just after a frame of the engine could begin.
  Future<void> untilTurn() async {
    final turn = TestEngine.turn.inMicroseconds;
    await time.pass(
      Duration(microseconds: turn - time.now.inMicroseconds % turn + 1000),
    );
  }

  test('a letter is drawn at once, and only once', () async {
    expect(drawer.isWorking, isTrue);
    await untilTurn();
    final start = time.now;
    final letter = await type(_kMs * 400);
    expect(engine.pictures, [(at: start, content: letter, isImmediate: true)]);
    expect(engine.lost, isEmpty);
    // That which the framework had asked for.
    expect(engine.beginCount, 1);
  });

  test('without asking a change comes with its frame, as always', () async {
    text.value = 'other';
    await time.pass(_kMs * 400);
    expect(contents(), ['other']);
    expect(immediate(), [false]);
  });

  // Windows gives a window its new size in the middle of the look, and the engine draws
  // it before the look is over. See also the next test.
  for (final isSecondLetter in [false, true]) {
    final what = isSecondLetter ? 'and a letter after it' : '';
    test('a frame that comes during the look is the picture $what', () async {
      await untilTurn();
      onLook = () {
        onLook = null;
        engine
          ..beginNow(time.now)
          ..drawNow();
        if (isSecondLetter) {
          text.value = '${++letterCount}';
        }
      };
      final letter = await type(_kMs * 400);
      expect(contents(), [letter, if (isSecondLetter) text.value]);
      expect(immediate(), everyElement(isFalse));
      expect(engine.lost, isEmpty);
      expect(drawer.isWorking, isTrue);
      await untilTurn();
      await type();
      expect(immediate().last, isTrue);
    });
  }

  test('it looks for more keys at once, and not within a timer', () async {
    await untilTurn();
    var count = 0;
    onLook = () => count++;
    text.value = '${++letterCount}';
    drawer.ask();
    expect(count, 1);
    await time.pass(_kMs * 400);
    expect(count, 1);
    expect(immediate(), [true]);
  });

  test('nothing new needs no picture', () async {
    drawer.ask();
    await time.pass(_kMs * 400);
    expect(engine.pictures, isEmpty);
    expect(engine.beginCount, 0);
  });

  test('a second letter in the same turn comes with the frame', () async {
    await untilTurn();
    final letters = [await type(_kMs * 5), await type(_kMs * 400)];
    expect(contents(), letters);
    expect(immediate(), [true, false]);
    engine.pictures.clear();
    await type();
    await time.pass(_kMs * 400);
    expect(immediate(), [true]);
  });

  test('all letters of one step of the program are one picture', () async {
    await untilTurn();
    await type();
    engine.pictures.clear();
    await time.pass(_kMs * 100);
    engine.pictures.clear();
    text.value = 'a';
    drawer.ask();
    text.value = 'ab';
    drawer.ask();
    await time.pass(_kMs * 400);
    expect(contents(), ['ab']);
    expect(immediate(), [true]);
  });

  test(
    'a key that is held down: each letter at once, no more pictures',
    () async {
      final letters = [for (var i = 0; i < 30; i++) await type(_kMs * 33)];
      await time.pass(_kMs * 400);
      expect(contents(), letters);
      expect(immediate(), everyElement(isTrue));
      expect(engine.beginCount, 30);
    },
  );

  test('a held key finds back after a picture between', () async {
    await untilTurn();
    await type(_kMs * 5);
    for (var i = 0; i < 10; i++) {
      await type(_kMs * 33);
    }
    expect(immediate().skip(3), everyElement(isTrue));
    await time.pass(_kMs * 400);
  });

  test(
    'very fast keys: no picture more than the frames, but the first',
    () async {
      late String last;
      await untilTurn();
      final start = time.now;
      for (var i = 0; i < 100; i++) {
        last = await type(_kMs * 7);
      }
      await time.pass(_kMs * 400);
      expect(engine.lost, isEmpty);
      expect(contents().last, last);
      final turns = _kMs * 700 ~/ TestEngine.turn.inMicroseconds;
      expect(
        engine.pictures.length,
        lessThanOrEqualTo(turns.inMicroseconds + 2),
      );
      expect(immediate().where((it) => it), hasLength(1));
      expect(start, lessThan(time.now));
      expect(engine.beginCount, lessThanOrEqualTo(engine.pictures.length + 1));
    },
  );

  test(
    'keys that come together are drawn when the last one is there',
    () async {
      await untilTurn();
      hasMoreKeys = true;
      await type(_kMs * 2);
      await type(_kMs * 2);
      expect(engine.pictures, isEmpty);
      hasMoreKeys = false;
      final last = await type(_kMs * 400);
      expect(contents(), [last]);
      expect(immediate(), [true]);
    },
  );

  test('if more keys wait at the end, the frame brings the text', () async {
    hasMoreKeys = true;
    final letter = await type(_kMs * 400);
    expect(contents(), [letter]);
    expect(immediate(), [false]);
  });

  group('a letter whose key goes up at once', () {
    void send(KeyEvent event) => expect(
      HardwareKeyboard.instance.handleKeyEvent(event),
      isFalse,
      reason: 'the key is for others',
    );
    void down(PhysicalKeyboardKey place, LogicalKeyboardKey key) => send(
      KeyDownEvent(physicalKey: place, logicalKey: key, timeStamp: .zero),
    );
    void up(PhysicalKeyboardKey place, LogicalKeyboardKey key) =>
        send(KeyUpEvent(physicalKey: place, logicalKey: key, timeStamp: .zero));

    test('is drawn when that has come', () async {
      await untilTurn();
      down(.keyA, .keyA);
      hasMoreKeys = true;
      final letter = await type(_kMs);
      expect(engine.pictures, isEmpty);
      hasMoreKeys = false;
      up(.keyA, .keyA);
      await time.pass(_kMs);
      expect(contents(), [letter]);
      expect(immediate(), [true]);
      // Not again with the next one.
      text.value = 'no letter';
      down(.keyB, .keyB);
      up(.keyB, .keyB);
      await time.pass(_kMs * 400);
      expect(immediate(), [true, false]);
      engine.warmUpZone = null;
      up(.keyB, .keyB);
      expect(engine.warmUpZone, isNull);
    });

    test('but not before a letter that has come too', () async {
      await untilTurn();
      hasMoreKeys = true;
      down(.keyA, .keyA);
      await type(_kMs);
      up(.keyA, .keyA);
      await time.pass(_kMs);
      hasMoreKeys = false;
      down(.keyB, .keyB);
      await time.pass(_kMs);
      expect(engine.pictures, isEmpty);
      final letter = await type(_kMs);
      up(.keyB, .keyB);
      await time.pass(_kMs * 400);
      expect(contents(), [letter]);
      expect(immediate(), [true]);
    });

    test('and is waited for only once', () async {
      await untilTurn();
      hasMoreKeys = true;
      await type();
      await type(_kMs);
      hasMoreKeys = false;
      down(.keyA, .keyA);
      up(.keyA, .keyA);
      await time.pass(_kMs * 100);
      expect(immediate(), [true]);
      engine.warmUpZone = null;
      down(.keyB, .keyB);
      up(.keyB, .keyB);
      expect(engine.warmUpZone, isNull);
    });
  });

  test('pictures in a series have no begin without a picture', () async {
    for (var i = 0; i < 60; i++) {
      text.value = 'wheel $i';
      await time.pass(TestEngine.turn);
    }
    expect(engine.beginCount, lessThanOrEqualTo(62));
    expect(engine.pictures, hasLength(60));
    // Then a letter is at once again.
    await time.pass(_kMs * 60);
    await type();
    expect(immediate().last, isTrue);
  });

  test('also not when they come slower than the frames', () async {
    for (var i = 0; i < 20; i++) {
      text.value = 'wheel $i';
      await time.pass(_kMs * 20);
    }
    expect(engine.beginCount, lessThanOrEqualTo(22));
  });

  test('a cursor that blinks: a place for the letter after it', () async {
    for (var i = 0; i < 4; i++) {
      text.value = 'blink $i';
      await time.pass(_kMs * 500);
    }
    expect(engine.pictures, hasLength(4));
    expect(engine.beginCount, 8);
    await type();
    expect(immediate(), [false, false, false, false, true]);
  });

  test(
    'nobody types for long: a cursor that blinks has only its frames',
    () async {
      Future<void> blink(int count) async {
        for (var i = 0; i < count; i++) {
          text.value = 'blink ${text.value}';
          await time.pass(_kMs * 500);
        }
      }

      await type(_kMs * 9900);
      engine.beginCount = 0;
      await blink(1);
      // The last place that is asked for.
      expect(engine.beginCount, 2);
      await blink(10);
      expect(engine.beginCount, 12);
      engine.pictures.clear();
      // Whoever types again has the first letter in a frame, and the others at once.
      await type(_kMs * 100);
      await type(_kMs * 100);
      expect(immediate(), [false, true]);
      engine.beginCount = 0;
      await blink(4);
      expect(engine.beginCount, 8);
    },
  );

  group('without a text', () {
    test('nothing is asked and nothing drawn at once', () async {
      drawer.isWanted = false;
      expect(drawer.isWorking, isFalse);
      await type(_kMs * 500);
      text.value = 'other';
      await time.pass(_kMs * 500);
      expect(immediate(), [false, false]);
      // The first begin without a picture was asked for before.
      expect(engine.beginCount, 2);
      drawer.isWanted = true;
      await time.pass(_kMs * 50);
      engine.pictures.clear();
      await type();
      expect(immediate(), [true]);
    });

    test('no timer runs, also while pictures follow each other', () async {
      drawer.isWanted = false;
      for (var i = 0; i < 5; i++) {
        text.value = 'wheel $i';
        await time.pass(TestEngine.turn);
      }
      expect(time.hasEvents, isFalse);
    });

    test('a letter that was asked for just before still comes', () async {
      final letter = await type();
      engine.pictures.clear();
      await time.pass(_kMs * 50);
      text.value = '$letter+';
      drawer
        ..ask()
        ..isWanted = false;
      await time.pass(_kMs * 400);
      expect(contents(), ['$letter+']);
      expect(immediate(), [false]);
    });
  });

  test('nothing is drawn at once while a window changes its size', () async {
    final view = binding.platformDispatcher.implicitView!;
    addTearDown(view.resetPhysicalSize);
    await untilTurn();
    onLook = () => fail('the look can let another size in');
    for (var i = 0; i < 4; i++) {
      view.physicalSize = Size(800, 600.0 + i);
      await type(_kMs * 90);
    }
    expect(immediate(), everyElement(isFalse));
    expect(contents().last, text.value);
    // One for each picture and none for a place.
    expect(engine.beginCount, engine.pictures.length);
    onLook = null;
    // 90 of the 150 are over.
    await time.pass(_kMs * 70);
    await type(_kMs * 100);
    expect(immediate().last, isFalse, reason: 'there is no place yet');
    await type(_kMs * 100);
    expect(immediate().last, isTrue);
    expect(engine.lost, isEmpty);
  });

  test('150 ms after another size it draws at once again', () async {
    await untilTurn();
    var count = 0;
    onLook = () => count++;
    // Without the frame that comes with another size and takes the place.
    drawer.didChangeMetrics();
    await time.pass(_kMs * 150 - const Duration(microseconds: 1));
    drawer.ask();
    expect(count, 0);
    await time.pass(const Duration(microseconds: 1));
    await type(_kMs);
    expect(count, 1);
    expect(immediate(), [true]);
    expect(engine.lost, isEmpty);
  });

  test('a window without any size', () async {
    final view = engine.implicitView!;
    addTearDown(view.resetPhysicalSize);
    view.physicalSize = const Size(800, 0);
    await type(_kMs * 100);
    expect(immediate(), [false]);
    view.resetPhysicalSize();
    await time.pass(_kMs * 200);
    await type(_kMs * 100);
    await type();
    expect(immediate().last, isTrue);
  });

  group('an animation', () {
    late List<Duration> ticks;
    late Ticker ticker;

    setUp(() {
      ticks = [];
      ticker = Ticker(ticks.add);
      addTearDown(() => ticker.dispose());
    });

    test('goes on with each frame, and letters come with them', () async {
      unawaited(ticker.start());
      await time.pass(_kMs * 100);
      // The next frame, and no timer beside it.
      expect(time.eventCount, 1);
      engine.pictures.clear();
      ticks.clear();
      await untilTurn();
      final letters = [for (var i = 0; i < 20; i++) await type(_kMs * 40)];
      expect(contents(), containsAllInOrder(letters));
      expect(immediate(), everyElement(isFalse));
      expect(ticks, hasLength(engine.pictures.length));
      expect(engine.beginCount, lessThan(60));
      for (final (i, tick) in ticks.indexed.skip(1)) {
        expect((tick - ticks[i - 1]).inMilliseconds, inInclusiveRange(16, 17));
      }
      ticker.stop();
      await time.pass(_kMs * 400);
    });

    test('that starts with a letter after a pause starts at 0', () async {
      await time.pass(const Duration(seconds: 30));
      unawaited(ticker.start());
      await type(_kMs * 100);
      expect(immediate().first, isTrue);
      expect(ticks.first, Duration.zero);
      expect(ticks[1], lessThanOrEqualTo(TestEngine.turn * 2));
      for (final (i, tick) in ticks.indexed.skip(1)) {
        expect(tick, greaterThanOrEqualTo(ticks[i - 1]));
      }
      // None is lost when the begin was asked for before the letter was drawn.
      expect(ticks.length, inInclusiveRange(6, 8));
      ticker.stop();
      await time.pass(_kMs * 400);
    });
  });

  test('time never goes back when a begin is late', () async {
    final stamps = <Duration>[];
    binding.addPersistentFrameCallback(
      (_) => stamps.add(binding.currentSystemFrameTimeStamp),
    );
    await untilTurn();
    // Asked for just before the turn, and drawn just after it.
    await time.pass(_kMs * 15);
    await type();
    text.value = 'late';
    engine.beginNow(time.now - _kMs * 100);
    engine.drawNow();
    expect(contents().last, 'late');
    await time.pass(_kMs * 100);
    for (final (i, stamp) in stamps.indexed.skip(1)) {
      expect(stamp, greaterThanOrEqualTo(stamps[i - 1]));
    }
    expect(stamps, hasLength(greaterThan(1)));
  });

  test(
    'a frame runs its phases in their order, with microtasks between',
    () async {
      final log = <String>[];
      binding
        ..scheduleFrameCallback((_) {
          log.add('begin');
          scheduleMicrotask(
            () => log.add('microtask ${binding.schedulerPhase.name}'),
          );
        })
        ..addPostFrameCallback((_) => log.add('after'));
      onBuild = () => log.add('build');
      await type();
      expect(log, ['begin', 'microtask midFrameMicrotasks', 'build', 'after']);
      expect(immediate(), [true]);
    },
  );

  test(
    'a begin of the engine between the two steps does not disturb',
    () async {
      var isLate = false;
      binding.scheduleFrameCallback((_) {
        // Wants the next frame, whose begin comes now.
        binding.scheduleFrameCallback((_) => isLate = true);
        engine
          ..beginNow(time.now + TestEngine.turn)
          ..drawNow();
      });
      final previous = FlutterError.onError;
      addTearDown(() => FlutterError.onError = previous);
      final errors = <Object>[];
      FlutterError.onError = (details) => errors.add(details.exception);
      final letter = await type(_kMs * 100);
      expect(contents(), [letter, letter]);
      expect(immediate(), [true, false]);
      expect(isLate, isTrue);
      expect(errors, isEmpty);
      expect(engine.lost, isEmpty);
    },
  );

  test('and one more comes for what wants it, also without a focus', () async {
    var isLate = false;
    binding.scheduleFrameCallback((_) {
      binding.scheduleFrameCallback((_) => isLate = true);
      engine
        ..beginNow(time.now + TestEngine.turn)
        ..drawNow();
      drawer.isWanted = false;
    });
    await type(_kMs * 100);
    expect(immediate(), [true, false]);
    expect(isLate, isTrue);
  });

  test('a frame that somebody else has begun is not disturbed', () async {
    text.value = 'begun';
    // Wants one more, so that one is asked for while this one is drawn.
    binding.scheduleFrameCallback((_) => binding.scheduleFrameCallback((_) {}));
    engine.beginNow(time.now + TestEngine.turn);
    text.value = 'typed';
    drawer.ask();
    await time.pass(_kMs);
    expect(engine.pictures, isEmpty);
    engine.drawNow();
    expect(contents(), ['typed']);
    expect(immediate(), [false]);
    await time.pass(_kMs * 100);
  });

  test('a frame in which this begins is drawn to its end', () async {
    drawer.isWanted = false;
    late final ImmediateFrameDrawer other;
    // As when an animation gives a text the focus.
    binding.scheduleFrameCallback((_) => other = create()..isWanted = true);
    text.value = 'focus';
    await time.pass(TestEngine.turn);
    expect(contents(), ['focus']);
    other.isWanted = false;
  });

  test('what an application changes afterwards is not lost', () async {
    await untilTurn();
    void onText() => scheduleMicrotask(() {
      text.removeListener(onText);
      text.value = '${text.value} formatted';
    });
    text.addListener(onText);
    final letter = text.value = 'first';
    drawer.ask();
    await time.pass(_kMs);
    // Before the picture, so it is in the same one.
    expect(contents(), ['$letter formatted']);
    time.at(time.now + _kMs * 3, () => text.value = 'later');
    await time.pass(_kMs * 400);
    expect(contents(), ['first formatted', 'later']);
  });

  test('an error while it builds goes where it always goes', () async {
    final previous = FlutterError.onError;
    addTearDown(() => FlutterError.onError = previous);
    final errors = <Object>[];
    FlutterError.onError = (details) => errors.add(details.exception);
    final letters = <String>[];
    onBuild = () => throw StateError('no');
    await type(_kMs * 100);
    expect(errors, [isStateError]);
    onBuild = null;
    letters.add(await type(_kMs * 400));
    expect(contents().last, letters.last);
    expect(immediate(), [true, true]);
  });

  group('the engine and the framework want a picture by themselves:', () {
    test('a frame that nobody here has asked for', () async {
      // As `ForceRedraw` does.
      engine.scheduleFrame();
      await time.pass(_kMs * 100);
      expect(engine.pictures, hasLength(1));
    });

    test('after another size', () async {
      await type();
      engine.pictures.clear();
      time.zone.run(binding.handleMetricsChanged);
      await time.pass(TestEngine.turn);
      expect(immediate(), [false]);
      await time.pass(_kMs * 200);
      await type(_kMs * 100);
      await type();
      expect(immediate(), [false, false, true]);
    });

    test('hot reload', () async {
      time.zone.run(binding.scheduleWarmUpFrame);
      await time.pass(_kMs);
      expect(immediate(), [true]);
      // It has taken the place, and nobody has asked for another one yet.
      final letter = await type();
      expect(engine.lost, isEmpty);
      await time.pass(_kMs * 400);
      expect(contents().last, letter);
      expect(engine.lost, isEmpty);
    });
  });

  test('nothing is drawn while the window is hidden', () async {
    void set(List<AppLifecycleState> states) =>
        states.forEach(binding.handleAppLifecycleStateChanged);
    set([.inactive, .hidden]);
    await time.pass(_kMs * 100);
    engine
      ..pictures.clear()
      ..beginCount = 0;
    await type(_kMs * 500);
    // Another text gets the focus, and the first picture for trial has to wait too.
    final other = create()..isWanted = true;
    await time.pass(_kMs * 500);
    expect(engine.pictures, isEmpty);
    expect(engine.beginCount, 0);
    other.isWanted = false;
    set([.inactive, .resumed]);
    await time.pass(_kMs * 400);
    expect(contents().last, text.value);
    await type();
    expect(immediate().last, isTrue);
  });

  group('trust', () {
    test('there is one picture for trial, which shows nothing new', () async {
      drawer.isWanted = false;
      await time.pass(_kMs * 100);
      text.value = 'known';
      await time.pass(_kMs * 100);
      engine.pictures.clear();
      drawer = create()..isWanted = true;
      expect(drawer.isWorking, isFalse);
      await time.pass(_kMs * 30);
      expect(contents(), ['known']);
      expect(immediate(), [true]);
      expect(drawer.isWorking, isFalse);
      final letter = await type(_kMs * 100);
      expect(contents(), ['known', letter]);
      expect(immediate(), [true, false]);
      await time.pass(_kMs * 1000);
      expect(drawer.isWorking, isTrue);
      expect(engine.pictures, hasLength(2));
    });

    test('no letter is lost in an engine that keeps no place', () async {
      drawer.isWanted = false;
      await time.pass(_kMs * 100);
      drawer = create()..isWanted = true;
      engine
        ..keepsPlace = false
        ..pictures.clear();
      await time.pass(_kMs * 100);
      expect(engine.lost, [text.value]);
      final letters = [for (var i = 0; i < 40; i++) await type(_kMs * 50)];
      expect(contents(), containsAllInOrder(letters));
      // The picture for trial, which had nothing new. No letter was lost.
      expect(engine.lost, hasLength(1));
      expect(drawer.isWorking, isFalse);
    });

    test('it does not wait for keys, as it shows nothing new', () async {
      drawer.isWanted = false;
      hasMoreKeys = true;
      final other = create()..isWanted = true;
      await time.pass(_kMs * 1200);
      expect(other.isWorking, isTrue);
      other.isWanted = false;
    });

    test('that picture waits while there is something new', () async {
      drawer.isWanted = false;
      await time.pass(_kMs * 100);
      await untilTurn();
      engine.pictures.clear();
      drawer = create()..isWanted = true;
      // Comes between the begin without a picture and the one for trial.
      final begin = engine.onBeginFrame!;
      engine.onBeginFrame = (at) {
        begin(at);
        text.value = 'new';
        engine.onBeginFrame = begin;
      };
      await time.pass(_kMs * 200);
      expect(contents(), ['new', 'new']);
      expect(immediate(), [false, true]);
    });

    test('a lost picture is drawn again, and it ends', () async {
      await type(_kMs * 100);
      engine.keepsPlace = false;
      // This one still has the place of the begin before.
      await type(_kMs * 100);
      engine.pictures.clear();
      final letter = await type(_kMs * 1200);
      expect(engine.lost, [letter]);
      expect(engine.pictures, isEmpty);
      await time.pass(_kMs * 100);
      expect(contents(), [letter]);
      expect(immediate(), [false]);
      expect(drawer.isWorking, isFalse);
      // Not once more while that is in doubt.
      final next = await type(_kMs * 1300);
      expect(contents(), [letter, next]);
      expect(engine.lost, hasLength(1));
      expect(binding.timingsListenerCount, 0);
      engine
        ..keepsPlace = true
        ..pictures.clear()
        ..beginCount = 0;
      await type(_kMs * 100);
      await type(_kMs * 5000);
      expect(immediate(), [false, false]);
      expect(engine.beginCount, 2);
      // Also for the next text.
      drawer
        ..isWanted = false
        ..isWanted = true;
      await time.pass(_kMs * 2000);
      expect(engine.beginCount, 2);
      expect(drawer.isWorking, isFalse);
    });

    test('the last of many letters is not missing for longer', () async {
      for (var i = 0; i < 20; i++) {
        await type(_kMs * 100);
      }
      engine.keepsPlace = false;
      await type(_kMs * 100);
      engine.pictures.clear();
      final letter = await type(_kMs * 1300);
      expect(engine.lost, [letter]);
      expect(contents(), [letter]);
    });

    test('nobody hears of the pictures at rest', () async {
      expect(binding.timingsListenerCount, 0);
      await type();
      expect(binding.timingsListenerCount, 1);
      await time.pass(_kMs * 1100);
      expect(binding.timingsListenerCount, 0);
      expect(time.hasEvents, isFalse);
    });

    test('it goes on for as long as somebody types', () async {
      for (var i = 0; i < 60; i++) {
        await type(_kMs * 100);
      }
      expect(drawer.isWorking, isTrue);
      expect(immediate(), everyElement(isTrue));
      expect(engine.pictures, hasLength(60));
    });

    test('one that is lost between two others is noticed', () async {
      await type(_kMs * 100);
      engine.losesNext = true;
      final letter = await type(_kMs * 100);
      expect(engine.lost, [letter]);
      await type(_kMs * 2000);
      expect(immediate(), [true, true]);
      expect(drawer.isWorking, isFalse);
      expect(binding.timingsListenerCount, 0);
    });

    test(
      'a report that comes late, as after a sleep, ends the doubt',
      () async {
        final letter = await type(_kMs * 100);
        engine.holdReports();
        await time.pass(const Duration(hours: 1));
        expect(drawer.isWorking, isFalse);
        expect(contents(), [letter, letter]);
        await type(_kMs * 100);
        expect(immediate(), [true, false, false]);
        engine.releaseReports();
        await time.pass(_kMs * 1100);
        expect(drawer.isWorking, isTrue);
        await type(_kMs * 100);
        expect(immediate(), [true, false, false, true]);
      },
    );

    test('it waits until the application shows something', () async {
      drawer.isWanted = false;
      binding.isDeferred = true;
      final other = create()..isWanted = true;
      await time.pass(_kMs * 100);
      expect(binding.timingsListenerCount, 0);
      binding.isDeferred = false;
      time.zone.run(binding.scheduleFrame);
      await time.pass(_kMs * 1200);
      expect(other.isWorking, isTrue);
      other.isWanted = false;
    });

    test('that picture comes too when the focus goes and is back', () async {
      drawer.isWanted = false;
      final other = create()..isWanted = true;
      engine
        ..beginNow(time.now)
        ..drawNow();
      other.isWanted = false;
      await time.pass(_kMs * 10);
      other.isWanted = true;
      await time.pass(_kMs * 1200);
      expect(other.isWorking, isTrue);
      other.isWanted = false;
    });
  });

  group('the static option', () {
    late _TestDrawer fake;

    setUp(() => ImmediateFrames.drawer = fake = _TestDrawer());

    tearDown(() {
      ImmediateFrames.isEnabled = false;
      ImmediateFrames.drawer = null;
    });

    test('is wanted while it is on and a text has the focus', () {
      expect(ImmediateFrames.isEnabled, isFalse);
      final first = ImmediateFrames.addText();
      expect(fake.isWanted, isFalse);
      ImmediateFrames.isEnabled = true;
      expect(ImmediateFrames.isEnabled, isTrue);
      expect(fake.isWanted, isTrue);
      expect(ImmediateFrames.isWorking, isTrue);
      final second = ImmediateFrames.addText();
      first.dispose();
      expect(fake.isWanted, isTrue);
      second.dispose();
      expect(fake.isWanted, isFalse);
      final third = ImmediateFrames.addText();
      expect(fake.isWanted, isTrue);
      ImmediateFrames.isEnabled = false;
      expect(fake.isWanted, isFalse);
      third.dispose();
    });
  });

  test(
    'frames run where it was switched on, not where the focus came',
    () async {
      final previous = ImmediateFrames.hasMoreKeys;
      ImmediateFrames.hasMoreKeys = () => false;
      addTearDown(() {
        ImmediateFrames.isEnabled = false;
        ImmediateFrames.drawer = null;
        ImmediateFrames.hasMoreKeys = previous;
      });
      ImmediateFrames.addText().dispose();
      expect(ImmediateFrames.drawer, isNull, reason: 'it is off');
      final main = time.zone.fork();
      main.run(() => ImmediateFrames.isEnabled = true);
      expect(ImmediateFrames.drawer, isNull, reason: 'there is no text');
      final added = time.zone.fork().run(ImmediateFrames.addText);
      final first = ImmediateFrames.drawer;
      expect(first, isNotNull);
      ImmediateFrames.addText().dispose();
      expect(ImmediateFrames.drawer, same(first));
      engine
        ..beginNow(time.now)
        ..drawNow();
      expect(engine.warmUpZone, same(main));
      added.dispose();
    },
  );

  test('elsewhere than on Windows nothing happens', () {
    final (begin, draw) = (engine.onBeginFrame, engine.onDrawFrame);
    ImmediateFrames.isEnabled = true;
    addTearDown(() => ImmediateFrames.isEnabled = false);
    final added = ImmediateFrames.addText();
    expect(ImmediateFrames.isEnabled, isTrue);
    expect(ImmediateFrames.drawer, isNull);
    expect(ImmediateFrames.isWorking, isFalse);
    expect(engine.onBeginFrame, same(begin));
    expect(engine.onDrawFrame, same(draw));
    ImmediateFrames.ask();
    added.dispose();
  }, skip: Platform.isWindows);
}
