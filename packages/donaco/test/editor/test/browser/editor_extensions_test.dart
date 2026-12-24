import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/editor_extensions.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:test/test.dart';

import 'test_code_editor.dart';

/// Writes down what it gets.
class _Command(
  super.id,
  final List<Object?> log, {
  final bool Function()? canRun,
  final FutureOr<void> Function()? body,
}) extends EditorCommand<int?> {
  @override
  bool isEnabled(ICommandEditor editor) => canRun?.call() ?? true;

  @override
  ({int? arguments})? parseArguments(Object? json) =>
      json is int? ? (arguments: json) : null;

  @override
  FutureOr<void> run(ICommandEditor editor, int? arguments, String source) {
    log.add((id, arguments));
    return body?.call();
  }
}

void main() {
  late TestCodeEditor editor;
  late List<Object?> log;

  void testWithEditor(String name, FutureOr<void> Function() body) =>
      test(name, () async {
        log = [];
        final done = Completer<void>();
        withTestCodeEditor('text', (testEditor) {
          editor = testEditor;
          // Without a wait this runs to its end while the editor is there.
          final result = body();
          done.complete(result);
        });
        await done.future;
      });

  test('isTruthy takes for true what JavaScript does', () {
    for (final json in [null, false, 0, 0.0, -0.0, double.nan, '']) {
      expect(isTruthy(json), false, reason: '$json');
    }
    for (final json in <Object>[
      ...[true, 1, -1, 0.5, '0', 'false', <Object>[], <String, Object>{}],
    ]) {
      expect(isTruthy(json), true, reason: '$json');
    }
  });

  group('a command', () {
    testWithEditor('runs with its arguments', () {
      final command = _Command('a', log);
      expect(command.execute(editor, 1), (
        status: CommandStatus.ran,
        completion: null,
      ));
      expect(command.executeJson(editor, 2).status, CommandStatus.ran);
      // No arguments are valid here.
      expect(command.executeJson(editor).status, CommandStatus.ran);
      expect(log, [('a', 1), ('a', 2), ('a', null)]);
    });

    testWithEditor('does not run with arguments that it does not know', () {
      final result = _Command('a', log).executeJson(editor, 'x');
      expect(result.status, CommandStatus.invalidArguments);
      expect(log, isEmpty);
    });

    testWithEditor('does not run while it is disabled', () {
      final command = _Command('a', log, canRun: () => false);
      expect(command.execute(editor, 1).status, CommandStatus.disabled);
      expect(command.executeJson(editor, 1).status, CommandStatus.disabled);
      expect(command.executeJson(editor, 'x').status, CommandStatus.disabled);
      expect(log, isEmpty);
    });

    testWithEditor(
      'can take longer, and tells its end and its error',
      () async {
        final end = Completer<void>();
        final slow = _Command('a', log, body: () => end.future);
        final result = slow.execute(editor, null);
        expect(result.status, CommandStatus.ran);
        var ended = false;
        final completion = result.completion!.then((_) => ended = true);
        await Future<void>.value();
        expect(ended, isFalse);
        end.complete();
        await completion;
        expect(ended, isTrue);

        final failing = _Command('b', log, body: () async => throw 'later');
        await expectLater(
          failing.execute(editor, null).completion,
          throwsA('later'),
        );
      },
    );

    testWithEditor('throws an error at once if it does not take longer', () {
      final command = _Command('a', log, body: () => throw 'now');
      expect(() => command.execute(editor, null), throwsA('now'));
    });
  });

  group('the registry', () {
    testWithEditor('runs commands by their names', () {
      final registry = EditorCommandRegistry([
        _Command('a', log),
        _Command('b', log),
      ]);
      expect(registry.execute('b', editor, 3).status, CommandStatus.ran);
      expect(
        registry.execute('b', editor, 'x').status,
        CommandStatus.invalidArguments,
      );
      expect(registry.execute('c', editor).status, CommandStatus.unknown);
      expect(log, [('b', 3)]);
    });

    testWithEditor('has one command for a name', () {
      final registry = EditorCommandRegistry([_Command('a', log)]);
      expect(() => registry.register(_Command('a', log)), throwsArgumentError);
      final registration = registry.register(_Command('b', log));
      registration.dispose();
      expect(registry['b'], isNull);
      registry.register(_Command('b', log));
      expect(registry['b'], isNotNull);
    });

    testWithEditor('gives a replaced command back', () {
      final original = _Command('a', log);
      final first = _Command('a', log);
      final second = _Command('a', log);
      final registry = EditorCommandRegistry([original]);
      final registrations = [
        registry.register(first, replace: true),
        registry.register(second, replace: true),
      ];
      expect(registry['a'], same(second));
      // The one below the last goes away first.
      registrations.first.dispose();
      expect(registry['a'], same(second));
      registrations.last.dispose();
      expect(registry['a'], same(original));
      registrations.last.dispose();
      expect(registry['a'], same(original));
    });

    testWithEditor('can have the same command twice', () {
      final command = _Command('a', log);
      final registry = EditorCommandRegistry([command]);
      registry.register(command, replace: true).dispose();
      expect(registry['a'], same(command));
    });
  });

  group('the binding of a key', () {
    const left = KeyPress(.leftArrow);
    const right = KeyPress(.rightArrow);

    setUp(() {
      final previous = operatingSystem;
      addTearDown(() => operatingSystem = previous);
    });

    testWithEditor('is the one with the greatest weight that can run', () {
      var canRun = true;
      final bindings = [
        KeyBinding(_Command('low', log), const [left], weight: 0),
        KeyBinding(_Command('high', log, canRun: () => canRun), const [
          right,
          left,
        ], weight: 1),
        KeyBinding(_Command('other', log), const [right], weight: 0),
      ];
      String? find(KeyPress key) =>
          findKeyBinding(bindings, key, editor)?.command.id;
      expect(find(left), 'high');
      expect(find(right), 'high');
      canRun = false;
      expect(find(left), 'low');
      expect(find(right), 'other');
      expect(find(const KeyPress(.leftArrow, shift: true)), isNull);
    });

    testWithEditor('has an order also for the same weight', () {
      KeyBinding binding(String id, int argument) => KeyBinding(
        _Command(id, log),
        const [left],
        weight: 0,
        arguments: argument,
      );
      final [a, b, laterB] = [
        binding('a', 1),
        binding('b', 2),
        binding('b', 3),
      ];
      expect(findKeyBinding([a, b, laterB], left, editor), same(laterB));
      expect(findKeyBinding([b, laterB, a], left, editor), same(laterB));
    });

    testWithEditor('can be another one on macOS', () {
      final bindings = [
        KeyBinding(
          _Command('a', log),
          const [left],
          mac: const [right],
          weight: 0,
        ),
      ];
      for (final system in OperatingSystem.values) {
        operatingSystem = system;
        final isMac = system == .macintosh;
        expect(
          findKeyBinding(bindings, left, editor),
          isMac ? isNull : isNotNull,
        );
        expect(
          findKeyBinding(bindings, right, editor),
          isMac ? isNotNull : isNull,
        );
      }
    });

    testWithEditor('can be left out for a screen reader on Windows', () {
      final bindings = [
        KeyBinding(
          _Command('a', log),
          const [left],
          weight: 0,
          isOffForScreenReaderOnWindows: true,
        ),
      ];
      for (final system in OperatingSystem.values) {
        operatingSystem = system;
        expect(findKeyBinding(bindings, left, editor), isNotNull);
        expect(
          findKeyBinding(bindings, left, editor, hasScreenReader: true),
          system == .windows ? isNull : isNotNull,
        );
      }
    });

    test('keys are equal with the same modifiers', () {
      const key = KeyPress(.leftArrow, ctrlCmd: true, alt: true);
      // ignore: prefer_const_constructors
      expect(key, KeyPress(.leftArrow, ctrlCmd: true, alt: true));
      const keys = [
        KeyPress(.leftArrow),
        KeyPress(.rightArrow),
        KeyPress(.leftArrow, ctrlCmd: true),
        KeyPress(.leftArrow, shift: true),
        KeyPress(.leftArrow, alt: true),
        KeyPress(.leftArrow, winCtrl: true),
      ];
      for (final a in keys) {
        expect(keys.where((b) => a == b), [a]);
      }
    });
  });
}
