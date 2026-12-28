import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart';

void main() {
  /// The questions that wait for an answer, and all that were asked.
  late List<Completer<bool>> questions;
  late SystemScreenReader reader;
  late List<bool> told;
  void listener() => told.add(reader.value);

  setUp(() {
    questions = [];
    told = [];
    reader = SystemScreenReader(
      ask: () {
        final question = Completer<bool>();
        questions.add(question);
        return question.future;
      },
    );
    addTearDown(reader.dispose);
  });

  Future<void> answer(WidgetTester tester, bool value) async {
    questions.last.complete(value);
    await tester.pump();
  }

  void become(WidgetTester tester, AppLifecycleState state) =>
      tester.binding.handleAppLifecycleStateChanged(state);

  /// Runs [body] with a listener, on a desktop.
  void testReader(
    String name,
    Future<void> Function(WidgetTester tester) body, {
    TargetPlatform platform = .linux,
    bool hasSemantics = true,
    bool isForWeb = true,
  }) => testWidgets(
    name,
    (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        reader.addListener(listener);
        await body(tester);
      } finally {
        reader.removeListener(listener);
        debugDefaultTargetPlatformOverride = null;
      }
    },
    semanticsEnabled: hasSemantics,
    skip: kIsWeb && !isForWeb,
  );

  for (final platform in <TargetPlatform>[.macOS, .windows, .linux]) {
    testReader('asks ${platform.name} at the start', (tester) async {
      expect(questions, hasLength(1));
      expect(reader.value, isFalse);
      await answer(tester, true);
      expect(reader.value, isTrue);
      expect(told, [true]);
    }, platform: platform);
  }

  testReader('nobody hears that there is still none', (tester) async {
    await answer(tester, false);
    reader.refresh();
    await answer(tester, false);
    expect(told, isEmpty);
  });

  testReader('asks nobody while the semantics are off', (tester) async {
    expect(questions, isEmpty);
    reader.refresh();
    expect(questions, isEmpty);
    final semantics = tester.ensureSemantics();
    expect(questions, hasLength(1));
    await answer(tester, true);
    semantics.dispose();
    expect(reader.value, isFalse);
    expect(told, [true, false]);
  }, hasSemantics: false);

  testReader('an answer after the semantics went off does not count', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    semantics.dispose();
    await answer(tester, true);
    expect(reader.value, isFalse);
  }, hasSemantics: false);

  testReader('asks again when the application comes to the front', (
    tester,
  ) async {
    await answer(tester, false);
    become(tester, .inactive);
    expect(questions, hasLength(1));
    become(tester, .resumed);
    expect(questions, hasLength(2));
    await answer(tester, true);
    expect(told, [true]);
  });

  testReader('asks one thing at a time, and the last one counts', (
    tester,
  ) async {
    reader
      ..refresh()
      ..refresh();
    expect(questions, hasLength(1));
    await answer(tester, true);
    expect(told, isEmpty);
    expect(questions, hasLength(2));
    await answer(tester, false);
    expect(questions, hasLength(2));
    expect(told, isEmpty);
    reader.refresh();
    await answer(tester, true);
    expect(told, [true]);
  });

  testReader('an error means that there is none', (tester) async {
    await answer(tester, true);
    reader.refresh();
    questions.last.completeError(StateError('no bus'));
    await tester.pump();
    expect(told, [true, false]);
    reader.refresh();
    expect(questions, hasLength(3));
  });

  testReader(
    'a phone is not asked, its engine says it',
    (tester) async {
      await tester.pump();
      expect(questions, isEmpty);
      expect(reader.value, isFalse);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      expect(told, [true]);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures();
      await tester.pump();
      expect(told, [true, false]);
    },
    platform: .android,
    isForWeb: false,
  );

  testReader('a listener that leaves when it is told leaves nothing', (
    tester,
  ) async {
    reader.removeListener(listener);
    late final void Function() leave;
    leave = () => reader.removeListener(leave);
    reader.addListener(leave);
    // The first question was for the listener before.
    await answer(tester, false);
    await answer(tester, true);
    expect(reader.value, isTrue);

    reader.addListener(listener);
    await answer(tester, true);
    final count = questions.length;
    become(tester, .resumed);
    await answer(tester, true);
    expect(questions, hasLength(count + 1));
  });

  testWidgets('without a listener it asks nothing', (tester) async {
    debugDefaultTargetPlatformOverride = .linux;
    try {
      reader.refresh();
      expect(questions, isEmpty);
      reader
        ..addListener(listener)
        ..addListener(listener);
      expect(questions, hasLength(1));
      reader.removeListener(listener);
      become(tester, .resumed);
      await answer(tester, false);
      expect(questions, hasLength(2));
      reader.removeListener(listener);
      await answer(tester, true);
      expect(reader.value, isFalse);
      become(tester, .resumed);
      expect(questions, hasLength(2));
      // From the start again
      reader.addListener(listener);
      expect(questions, hasLength(3));
      reader.removeListener(listener);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
