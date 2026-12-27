import 'dart:async';

import 'package:donaco/src/editor/browser/editor_extensions.dart';
import 'package:test/test.dart';

import 'test_code_editor.dart';

/// Writes down what it gets.
class _Command(
  super.id,
  final List<Object?> log, {
  final bool Function()? isOn,
  final FutureOr<void> Function()? body,
}) extends EditorCommand<int?> {
  @override
  bool isEnabled(ICommandEditor editor) => isOn?.call() ?? true;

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
      final command = _Command('a', log, isOn: () => false);
      expect(command.execute(editor, 1).status, CommandStatus.disabled);
      expect(command.executeJson(editor, 1).status, CommandStatus.disabled);
      expect(command.executeJson(editor, 'x').status, CommandStatus.disabled);
      expect(log, isEmpty);
    });

    testWithEditor('can take longer, and tells its end', () async {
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
    });

    testWithEditor('tells its error if it takes longer', () async {
      final failing = _Command('b', log, body: () async => throw 'later');
      await expectLater(
        failing.execute(editor, null).completion,
        throwsA('later'),
      );
    });

    testWithEditor('does not run in an editor that has ended', () async {
      final command = _Command('a', log);
      expect(command.execute(editor, null).status, CommandStatus.ran);
      final calls = log.toList();
      await Future<void>.value();
      expect(editor.viewModel.isDisposed, isTrue);
      expect(command.execute(editor, null).status, CommandStatus.disabled);
      expect(command.executeJson(editor).status, CommandStatus.disabled);
      expect(log, calls);
    });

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
}
