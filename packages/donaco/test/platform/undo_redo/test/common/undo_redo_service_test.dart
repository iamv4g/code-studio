// Upstream: src/vs/platform/undoRedo/test/common/undoRedoService.test.ts
import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

/// Answers every question at once.
class _DialogService({
  final bool confirmed = true,

  /// The index of the button. Null cancels.
  final int? button = 0,

  /// The same for the questions after the first one.
  final int? nextButton = 0,
}) implements IDialogService {
  final List<String> messages = [];

  @override
  Future<bool> confirm({
    required String message,
    required String primaryButton,
    required String cancelButton,
  }) async {
    messages.add(message);
    return confirmed;
  }

  @override
  Future<T> prompt<T>({
    required String message,
    required List<({String label, T value})> buttons,
    required T cancelValue,
  }) async {
    final button = messages.isEmpty ? this.button : nextButton;
    messages.add(message);
    return button == null ? cancelValue : buttons[button].value;
  }
}

/// Gives the button that the user presses later.
class _LateDialogService(final Future<int> _button) extends _DialogService {
  @override
  Future<T> prompt<T>({
    required String message,
    required List<({String label, T value})> buttons,
    required T cancelValue,
  }) async => buttons[await _button].value;
}

class _NotificationService implements INotificationService {
  final List<Object> messages = [];

  @override
  void warn(String message) => messages.add(message);

  @override
  void error(Object error) => messages.add(error);

  @override
  void warnWithChoices(
    NotificationText message,
    List<({String label, void Function() run})> choices,
  ) => messages.add(message);
}

/// Counts its calls.
class _Element(
  @override final ResourceUri resource,
  @override final String label, {
  final FutureOr<void> Function()? onUndo,
}) implements IResourceUndoRedoElement {
  int undoCalls = 0;
  int redoCalls = 0;

  @override
  String get code => 'typing';

  @override
  bool get confirmBeforeUndo => false;

  @override
  FutureOr<void> undo() {
    undoCalls++;
    return onUndo?.call();
  }

  @override
  FutureOr<void> redo() {
    redoCalls++;
  }
}

class _WorkspaceElement(
  @override final List<ResourceUri> resources,
  @override final String label, {
  final FutureOr<IDisposable?> Function()? prepare,
  final FutureOr<void> Function()? onUndo,
}) implements IWorkspaceUndoRedoElement {
  int undoCalls = 0;
  int redoCalls = 0;
  late final List<_Element> parts = [
    for (final (i, resource) in resources.indexed)
      _Element(resource, '$label.${i + 1}'),
  ];

  @override
  String get code => 'typing';

  @override
  bool get confirmBeforeUndo => false;

  @override
  List<IResourceUndoRedoElement> Function()? get split =>
      () => parts;

  @override
  FutureOr<IDisposable?> prepareUndoRedo() => prepare?.call();

  @override
  FutureOr<void> undo() {
    undoCalls++;
    return onUndo?.call();
  }

  @override
  void redo() => redoCalls++;
}

typedef _Redo = FutureOr<void> Function(UndoRedoService service);

void main() {
  UndoRedoService createUndoRedoService([IDialogService? dialogService]) =>
      UndoRedoService(
        dialogService ?? _DialogService(),
        _NotificationService(),
      );

  group('UndoRedoService', () {
    test('simple single resource elements', () {
      final resource = ResourceUri.file('test.txt');
      final service = createUndoRedoService();

      expect(service.canUndo(resource), isFalse);
      expect(service.canRedo(resource), isFalse);
      expect(service.hasElements(resource), isFalse);
      expect(service.getLastElement(resource), isNull);

      final element1 = _Element(resource, 'typing 1');
      service.pushElement(element1);

      expect(element1.undoCalls, 0);
      expect(element1.redoCalls, 0);
      expect(service.canUndo(resource), isTrue);
      expect(service.canRedo(resource), isFalse);
      expect(service.hasElements(resource), isTrue);
      expect(service.getLastElement(resource), same(element1));

      service.undo(resource);
      expect(element1.undoCalls, 1);
      expect(element1.redoCalls, 0);
      expect(service.canUndo(resource), isFalse);
      expect(service.canRedo(resource), isTrue);
      expect(service.hasElements(resource), isTrue);
      expect(service.getLastElement(resource), isNull);

      service.redo(resource);
      expect(element1.undoCalls, 1);
      expect(element1.redoCalls, 1);
      expect(service.canUndo(resource), isTrue);
      expect(service.canRedo(resource), isFalse);
      expect(service.hasElements(resource), isTrue);
      expect(service.getLastElement(resource), same(element1));

      final element2 = _Element(resource, 'typing 2');
      service.pushElement(element2);

      expect(element1.undoCalls, 1);
      expect(element1.redoCalls, 1);
      expect(element2.undoCalls, 0);
      expect(element2.redoCalls, 0);
      expect(service.canUndo(resource), isTrue);
      expect(service.canRedo(resource), isFalse);
      expect(service.hasElements(resource), isTrue);
      expect(service.getLastElement(resource), same(element2));

      service.undo(resource);

      expect(element1.undoCalls, 1);
      expect(element1.redoCalls, 1);
      expect(element2.undoCalls, 1);
      expect(element2.redoCalls, 0);
      expect(service.canUndo(resource), isTrue);
      expect(service.canRedo(resource), isTrue);
      expect(service.hasElements(resource), isTrue);
      expect(service.getLastElement(resource), isNull);

      final element3 = _Element(resource, 'typing 2');
      service.pushElement(element3);

      expect(element1.undoCalls, 1);
      expect(element1.redoCalls, 1);
      expect(element2.undoCalls, 1);
      expect(element2.redoCalls, 0);
      expect(element3.undoCalls, 0);
      expect(element3.redoCalls, 0);
      expect(service.canUndo(resource), isTrue);
      expect(service.canRedo(resource), isFalse);
      expect(service.hasElements(resource), isTrue);
      expect(service.getLastElement(resource), same(element3));

      service.undo(resource);

      expect(element1.undoCalls, 1);
      expect(element1.redoCalls, 1);
      expect(element2.undoCalls, 1);
      expect(element2.redoCalls, 0);
      expect(element3.undoCalls, 1);
      expect(element3.redoCalls, 0);
      expect(service.canUndo(resource), isTrue);
      expect(service.canRedo(resource), isTrue);
      expect(service.hasElements(resource), isTrue);
      expect(service.getLastElement(resource), isNull);
    });

    test('multi resource elements', () async {
      final resource1 = ResourceUri.file('test1.txt');
      final resource2 = ResourceUri.file('test2.txt');
      final service = createUndoRedoService();

      final element1 = _WorkspaceElement([resource1, resource2], 'typing 1');
      service.pushElement(element1);

      for (final resource in [resource1, resource2]) {
        expect(service.canUndo(resource), isTrue);
        expect(service.canRedo(resource), isFalse);
        expect(service.hasElements(resource), isTrue);
        expect(service.getLastElement(resource), same(element1));
      }

      await service.undo(resource1);

      expect(element1.undoCalls, 1);
      expect(element1.redoCalls, 0);
      for (final resource in [resource1, resource2]) {
        expect(service.canUndo(resource), isFalse);
        expect(service.canRedo(resource), isTrue);
        expect(service.hasElements(resource), isTrue);
        expect(service.getLastElement(resource), isNull);
      }

      await service.redo(resource2);
      expect(element1.undoCalls, 1);
      expect(element1.redoCalls, 1);
      for (final part in element1.parts) {
        expect(part.undoCalls, 0);
        expect(part.redoCalls, 0);
      }
      for (final resource in [resource1, resource2]) {
        expect(service.canUndo(resource), isTrue);
        expect(service.canRedo(resource), isFalse);
        expect(service.hasElements(resource), isTrue);
        expect(service.getLastElement(resource), same(element1));
      }
    });

    test('UndoRedoGroup.None uses id 0', () {
      expect(UndoRedoGroup.none.id, 0);
      expect(UndoRedoGroup.none.nextOrder(), 0);
      expect(UndoRedoGroup.none.nextOrder(), 0);
    });

    test('restoreSnapshot preserves elements that match the snapshot', () {
      final resource = ResourceUri.file('test.txt');
      final service = createUndoRedoService();

      // Push three elements
      final element1 = _Element(resource, 'typing 1');
      final element2 = _Element(resource, 'typing 2');
      final element3 = _Element(resource, 'typing 3');
      [element1, element2, element3].forEach(service.pushElement);

      // Create snapshot after 3 elements: [element1, element2, element3]
      final snapshot = service.createSnapshot(resource);

      // Push more elements after the snapshot
      service
        ..pushElement(_Element(resource, 'typing 4'))
        ..pushElement(_Element(resource, 'typing 5'));

      // Verify we have 5 elements now
      var elements = service.getElements(resource);
      expect(elements.past, hasLength(5));
      expect(elements.future, isEmpty);

      // Restore snapshot - should remove element4 and element5, but keep
      // element1, element2, element3
      service.restoreSnapshot(snapshot);

      // Verify that elements matching the snapshot are preserved
      elements = service.getElements(resource);
      expect(elements.past, [same(element1), same(element2), same(element3)]);
      expect(elements.future, isEmpty);
    });

    ensureNoDisposablesAreLeakedInTestSuite();
  });

  // Our own. The scenario `undoRedo` covers the rest.
  group('UndoRedoService, what upstream does not test', () {
    final resource1 = ResourceUri.file('/test1.txt');
    final resource2 = ResourceUri.file('/test2.txt');

    test('ids of groups and sources are not 0', () {
      expect(UndoRedoSource.none.id, 0);
      expect(UndoRedoSource.none.nextOrder(), 0);
      final group = UndoRedoGroup();
      expect(group.id, isNot(0));
      expect([group.nextOrder(), group.nextOrder()], [1, 2]);
      final source = UndoRedoSource();
      expect(source.id, isNot(0));
      expect(UndoRedoSource().id, isNot(source.id));
      expect([source.nextOrder(), source.nextOrder()], [1, 2]);
    });

    test('cancel undoes nothing', () async {
      final dialogs = _DialogService(button: null);
      final service = createUndoRedoService(dialogs);
      final element = _WorkspaceElement([resource1, resource2], 'typing');
      service.pushElement(element);
      await service.undo(resource1);
      expect(dialogs.messages, [
        "Would you like to undo 'typing' across all files?",
      ]);
      expect(element.undoCalls, 0);
      expect(service.getLastElement(resource1), same(element));
      expect(service.getLastElement(resource2), same(element));
    });

    test('the second button undoes in one file', () async {
      final service = createUndoRedoService(_DialogService(button: 1));
      final element = _WorkspaceElement([resource1, resource2], 'typing');
      service.pushElement(element);
      await service.undo(resource1);
      final [part1, part2] = element.parts;
      expect((element.undoCalls, part1.undoCalls, part2.undoCalls), (0, 1, 0));
      expect(service.canUndo(resource1), isFalse);
      expect(service.getLastElement(resource2), same(part2));
    });

    test('undo from another source asks first', () async {
      final dialogs = _DialogService(confirmed: false);
      final service = createUndoRedoService(dialogs);
      final source = UndoRedoSource();
      final element = _Element(resource1, 'typing');
      service.pushElement(element, source: source);
      expect(service.canUndoSource(source), isTrue);
      await service.undo(resource1);
      expect(dialogs.messages, ["Would you like to undo 'typing'?"]);
      expect(element.undoCalls, 0);

      await service.undoSource(source);
      expect(dialogs.messages, hasLength(1));
      expect(element.undoCalls, 1);
      expect(service.canUndoSource(source), isFalse);
      expect(service.canRedoSource(source), isTrue);
    });

    test('an error drops the elements and is shown', () {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);

      final notifications = _NotificationService();
      final service = UndoRedoService(_DialogService(), notifications);
      service.pushElement(
        _Element(resource1, 'typing', onUndo: () => throw 'broken'),
      );
      service.undo(resource1);
      expect(errors, ['broken']);
      expect(notifications.messages, ['broken']);
      expect(service.hasElements(resource1), isFalse);
    });

    test('the label is read when the element is pushed', () async {
      final service = createUndoRedoService();
      var isRead = false;
      service.pushElement(_LateElement(resource1, () => isRead = true));
      expect(isRead, isTrue);
    });

    // The order in which independent calls end is not upstream's, so this is
    // what a caller can rely on.
    test('all is done when the future of undo completes', () async {
      final log = <String>[];
      Future<void> later(String entry) async {
        await Future<void>.delayed(.zero);
        log.add(entry);
      }

      final service = createUndoRedoService();
      final element = _WorkspaceElement(
        [resource1, resource2],
        'typing',
        prepare: () async {
          await later('prepared');
          return toDisposable(() => log.add('disposed'));
        },
        onUndo: () => later('undone'),
      );
      service.pushElement(element);

      await service.undo(resource1);
      expect(log, ['prepared', 'undone', 'disposed']);
      for (final resource in [resource1, resource2]) {
        expect(service.canUndo(resource), isFalse);
        expect(service.canRedo(resource), isTrue);
      }

      // No lock is left.
      await service.redo(resource2);
      expect(element.redoCalls, 1);
      expect(service.canUndo(resource1), isTrue);
    });

    group('an element whose files are all closed', () {
      final openFile = ResourceUri.file('/open.txt');

      void close(UndoRedoService service) {
        for (final resource in [resource1, resource2]) {
          service.setElementsValidFlag(resource, (_) => true, isValid: false);
        }
      }

      (UndoRedoService, _NotificationService, _WorkspaceElement) create({
        UndoRedoGroup? group,
        UndoRedoSource? source,
        IDialogService? dialogs,
      }) {
        final notifications = _NotificationService();
        final service = UndoRedoService(
          dialogs ?? _DialogService(),
          notifications,
        );
        final element = _WorkspaceElement([resource1, resource2], 'rename');
        service.pushElement(element, group: group, source: source);
        return (service, notifications, element);
      }

      void expectWarning(_NotificationService notifications, String action) =>
          expect(notifications.messages, [
            "Could not $action 'rename' across all files. The following files "
                'have been closed and modified on disk: ${resource1.fsPath}, '
                '${resource2.fsPath}.',
          ]);

      // Upstream never returns from these.
      void expectDropped(
        UndoRedoService service,
        _NotificationService notifications,
        String action,
      ) {
        expectWarning(notifications, action);
        expect(service.hasElements(resource1), isFalse);
        expect(service.hasElements(resource2), isFalse);
      }

      test('undo asks again, and cancel keeps the history', () async {
        final dialogs = _DialogService(nextButton: null);
        final (service, notifications, element) = create(dialogs: dialogs);
        close(service);
        await service.undo(resource1);
        expect(dialogs.messages, hasLength(2));
        expectWarning(notifications, 'undo');
        expect(element.undoCalls, 0);
        for (final resource in [resource1, resource2]) {
          expect(service.getLastElement(resource), same(element));
        }
      });

      test('undo asks again, and can undo one file', () async {
        final dialogs = _DialogService(nextButton: 1);
        final (service, notifications, element) = create(dialogs: dialogs);
        close(service);
        await service.undo(resource1);
        expect(dialogs.messages, hasLength(2));
        expectWarning(notifications, 'undo');
        expect(element.undoCalls, 0);
        expect([for (final part in element.parts) part.undoCalls], [1, 0]);
        expect(service.canRedo(resource1), isTrue);
        expect(service.getLastElement(resource2), same(element.parts[1]));
      });

      test('undo of one with a group, in one of them', () async {
        final (service, notifications, element) = create(
          group: UndoRedoGroup(),
        );
        close(service);
        await service.undo(resource1);
        expectDropped(service, notifications, 'undo');
        expect(element.undoCalls, 0);
      });

      test('redo in one of them', () async {
        final (service, notifications, element) = create();
        await service.undo(resource1);
        close(service);
        await service.redo(resource1);
        expectDropped(service, notifications, 'redo');
        expect(element.redoCalls, 0);
      });

      test('redo of their source', () async {
        final source = UndoRedoSource();
        final (service, notifications, element) = create(source: source);
        await service.undoSource(source);
        close(service);
        await service.redoSource(source);
        expectDropped(service, notifications, 'redo');
        expect(element.redoCalls, 0);
      });

      test('redo in an open file with the same group', () async {
        final group = UndoRedoGroup();
        final (service, notifications, element) = create(group: group);
        final grouped = _Element(openFile, 'grouped');
        service.pushElement(grouped, group: group);
        await service.undo(openFile);
        expect((grouped.undoCalls, element.undoCalls), (1, 1));
        close(service);
        await service.redo(openFile);
        expectDropped(service, notifications, 'redo');
        expect(element.redoCalls, 0);

        // The next one is not in the way of the dropped one.
        await service.redo(openFile);
        expect(grouped.redoCalls, 1);
        expect(notifications.messages, hasLength(1));
      });

      test('undo of one with a group, of their source', () async {
        final source = UndoRedoSource();
        final (service, notifications, element) = create(
          group: UndoRedoGroup(),
          source: source,
        );
        close(service);
        await service.undoSource(source);
        expectDropped(service, notifications, 'undo');
        expect(element.undoCalls, 0);
        expect(service.canUndoSource(source), isFalse);
      });

      test('undo in an open file with the same group', () async {
        final group = UndoRedoGroup();
        final (service, notifications, element) = create(group: group);
        final typing = _Element(openFile, 'typing');
        final grouped = _Element(openFile, 'grouped');
        service
          ..pushElement(typing)
          ..pushElement(grouped, group: group);
        close(service);
        await service.undo(openFile);
        expectDropped(service, notifications, 'undo');
        expect(element.undoCalls, 0);
        expect((grouped.undoCalls, typing.undoCalls), (1, 0));

        // The next one is not in the way of the dropped one.
        await service.undo(openFile);
        expect((grouped.undoCalls, typing.undoCalls), (1, 1));
        expect(notifications.messages, hasLength(1));
      });

      test('one that is gone does not take the next one with it', () async {
        final group = UndoRedoGroup();
        final (service, notifications, element) = create(group: group);
        final result = service.undo(resource1);
        // While it is prepared.
        for (final resource in [resource1, resource2]) {
          service.removeElements(resource);
        }
        final next = _Element(resource1, 'next');
        service.pushElement(next, group: group);
        await result;
        expect(notifications.messages, hasLength(1));
        expect((element.undoCalls, next.undoCalls), (0, 1));
        expect(service.canRedo(resource1), isTrue);
      });

      test('the same for redo', () async {
        final (service, notifications, element) = create();
        await service.undo(resource1);
        final result = service.redo(resource1);
        // While it is prepared.
        for (final resource in [resource1, resource2]) {
          service.removeElements(resource);
        }
        final next = _Element(resource1, 'next');
        service.pushElement(next);
        expect(service.undo(resource1), isNot(isA<Future<void>>()));
        await result;
        expect(notifications.messages, hasLength(1));
        expect((element.redoCalls, next.redoCalls), (0, 1));
        expect(service.canUndo(resource1), isTrue);
      });

      test('one that is open again is split as upstream does', () async {
        final (service, notifications, element) = create(
          group: UndoRedoGroup(),
        );
        close(service);
        service.setElementsValidFlag(resource2, (_) => true, isValid: true);
        await service.undo(resource2);
        expect(notifications.messages, hasLength(1));
        expect([for (final part in element.parts) part.undoCalls], [0, 1]);
        expect(service.getLastElement(resource1), same(element));
      });
    });

    test('a snapshot can end within the elements to redo', () async {
      final service = createUndoRedoService();
      final [first, second, third] = [
        for (final label in ['1', '2', '3']) _Element(resource1, label),
      ];
      service
        ..pushElement(first)
        ..pushElement(second);
      final snapshot = service.createSnapshot(resource1);
      service.pushElement(third);
      await service.undo(resource1);
      await service.undo(resource1);
      expect(service.getElements(resource1).future, [third, second]);

      service.restoreSnapshot(snapshot);
      expect(service.getElements(resource1).past, [first]);
      expect(service.getElements(resource1).future, [second]);
    });

    // Upstream tries this again until the stack overflows.
    group('redo of an element that a restored snapshot has removed', () {
      final group = UndoRedoGroup();
      final source = UndoRedoSource();
      final openFile = ResourceUri.file('/open.txt');

      for (final (name, redo) in <(String, _Redo)>[
        ('in its file', (service) => service.redo(resource1)),
        ('of its source', (service) => service.redoSource(source)),
        ('in a file with its group', (service) => service.redo(openFile)),
      ]) {
        test(name, () async {
          final notifications = _NotificationService();
          final service = UndoRedoService(_DialogService(), notifications);
          final kept = _Element(resource1, 'kept');
          service.pushElement(kept);
          final snapshot = service.createSnapshot(resource1);
          final element = _WorkspaceElement([resource1, resource2], 'rename');
          service
            ..pushElement(_Element(resource1, 'typing'))
            ..pushElement(_Element(resource2, 'typing'))
            ..pushElement(element, group: group, source: source)
            ..pushElement(_Element(openFile, 'grouped'), group: group);
          await service.undo(openFile);
          expect(element.undoCalls, 1);
          service.restoreSnapshot(snapshot);

          await redo(service);
          expect(notifications.messages, [
            "Could not redo 'rename' across all files. The following files "
                'have been closed and modified on disk: ${resource1.fsPath}.',
          ]);
          expect(element.redoCalls, 0);

          // The file keeps what the snapshot has.
          expect(service.canRedo(resource1), isFalse);
          expect(service.getElements(resource1).past, [kept]);
          await service.undo(resource1);
          expect(kept.undoCalls, 1);

          // The other file keeps its history and its part of the element.
          expect(service.canUndo(resource2), isTrue);
          await service.redo(resource2);
          expect([for (final part in element.parts) part.redoCalls], [0, 1]);
        });
      }
    });

    test('redo is prepared also when a file is closed', () async {
      var prepared = 0;
      final notifications = _NotificationService();
      final service = UndoRedoService(_DialogService(), notifications);
      final element = _WorkspaceElement(
        [resource1, resource2],
        'rename',
        prepare: () {
          prepared++;
          return null;
        },
      );
      service.pushElement(element);
      await service.undo(resource1);
      service.setElementsValidFlag(resource2, (_) => true, isValid: false);
      prepared = 0;
      await service.redo(resource1);
      expect(prepared, 1);
      expect(notifications.messages, hasLength(1));
      expect(element.redoCalls, 0);
    });

    group('such a redo while another undo', () {
      final resource3 = ResourceUri.file('/3.txt');

      test('waits for the user', () async {
        final answer = Completer<int>();
        final service = UndoRedoService(
          _LateDialogService(answer.future),
          _NotificationService(),
        );
        final snapshot = service.createSnapshot(resource1);
        final group = UndoRedoGroup();
        final other = _WorkspaceElement([resource1, resource3], 'other');
        service
          ..pushElement(_Element(resource1, 'typing'))
          ..pushElement(other)
          ..pushElement(
            _WorkspaceElement([resource1, resource2], 'rename'),
            group: group,
          );
        await service.undo(resource2);
        final undo = service.undo(resource3);
        service.restoreSnapshot(snapshot);
        await service.redo(resource1);
        expect(service.hasElements(resource1), isFalse);

        // Only in this file.
        answer.complete(1);
        await undo;
        expect([for (final part in other.parts) part.undoCalls], [0, 1]);
      });

      test('is prepared', () async {
        final prepared = Completer<IDisposable?>();
        final notifications = _NotificationService();
        final service = UndoRedoService(_DialogService(), notifications);
        final waiting = _WorkspaceElement(
          [resource1, resource3],
          'waiting',
          prepare: () => prepared.future,
        );
        service.pushElement(waiting, group: UndoRedoGroup());
        final snapshot = service.createSnapshot(resource1);
        service
          ..pushElement(_Element(resource1, 'typing'))
          ..pushElement(
            _WorkspaceElement([resource1, resource2], 'rename'),
            group: UndoRedoGroup(),
          );
        await service.undo(resource2);
        service.restoreSnapshot(snapshot);
        final undo = service.undo(resource3);
        await service.redo(resource1);
        prepared.complete(null);
        await undo;

        // As after every other change of a file.
        expect(
          notifications.messages.last,
          "Could not undo 'waiting' across all files because an undo or redo "
          'operation occurred in the meantime',
        );
        expect(waiting.undoCalls, 0);
        expect([for (final part in waiting.parts) part.undoCalls], [0, 1]);
      });
    });

    test('the same if the other file was removed and opened again', () async {
      final service = createUndoRedoService();
      final snapshot = service.createSnapshot(resource1);
      service
        ..pushElement(_Element(resource1, 'typing'))
        ..pushElement(_WorkspaceElement([resource1, resource2], 'rename'));
      await service.undo(resource1);
      service
        ..restoreSnapshot(snapshot)
        ..removeElements(resource2)
        ..pushElement(_Element(resource2, 'typing'));

      await service.redo(resource1);
      expect(service.hasElements(resource1), isFalse);
      expect(service.canUndo(resource2), isTrue);
    });

    test('a filter can push an element', () {
      final service = createUndoRedoService();
      final elements = [
        for (final label in ['a', 'b']) _Element(resource1, label),
      ];
      service.pushElement(elements[0]);
      final seen = <UndoRedoElement>[];
      service.setElementsValidFlag(resource1, (element) {
        seen.add(element);
        if (seen.length == 1) service.pushElement(elements[1]);
        return false;
      }, isValid: false);
      expect(seen, elements);
    });

    test('a computer for two schemes, the second disposed of first', () {
      final service = createUndoRedoService();
      final computer = _EmptyKey();
      final [first, second] = [
        for (final scheme in ['a', 'b'])
          service.registerUriComparisonKeyComputer(scheme, computer),
      ];
      second.dispose();
      expect(service.getUriComparisonKey(ResourceUri.parse('a:/x')), '');
      expect(service.getUriComparisonKey(ResourceUri.parse('b:/x')), 'b:/x');
      first.dispose();
      expect(service.getUriComparisonKey(ResourceUri.parse('a:/x')), 'a:/x');
    });

    test('a file is named by its path on the disk', () async {
      final notifications = _NotificationService();
      final service = UndoRedoService(_DialogService(), notifications);
      final others = [
        ResourceUri.parse('file://server/share/a'),
        ResourceUri.parse('test://server/share/b'),
      ];
      service.pushElement(
        _WorkspaceElement([resource1, ...others], 'rename'),
        group: UndoRedoGroup(),
      );
      for (final resource in others) {
        service.pushElement(_Element(resource, 'typing'));
      }
      await service.undo(resource1);
      expect(notifications.messages, [
        "Could not undo 'rename' across all files because changes were made to "
            '${others[0].fsPath}, /share/b',
      ]);
      expect(others[0].fsPath, isNot(others[0].path));
    });

    test('a computer for two schemes, disposed of twice for one', () {
      final service = createUndoRedoService();
      final computer = _EmptyKey();
      final [first, second] = [
        for (final scheme in ['a', 'b'])
          service.registerUriComparisonKeyComputer(scheme, computer),
      ];
      first
        ..dispose()
        ..dispose();
      expect(service.getUriComparisonKey(ResourceUri.parse('a:/x')), 'a:/x');
      expect(service.getUriComparisonKey(ResourceUri.parse('b:/x')), '');
      second.dispose();
    });

    // Upstream does nothing here, because '' is falsy.
    test('an empty comparison key is a key as any other', () {
      final service = createUndoRedoService();
      addTearDown(
        service
            .registerUriComparisonKeyComputer(resource1.scheme, _EmptyKey())
            .dispose,
      );
      final source = UndoRedoSource();
      final element = _Element(resource1, 'typing');
      service.pushElement(element, source: source);
      expect(service.canUndoSource(source), isTrue);
      service.undoSource(source);
      expect(element.undoCalls, 1);
      expect(service.canRedoSource(source), isTrue);
      service.redoSource(source);
      expect(element.redoCalls, 1);
    });

    test('undo twice while the element is being prepared', () async {
      final service = createUndoRedoService();
      final prepared = Completer<IDisposable?>();
      // With one resource it is an element of that resource.
      final element = _WorkspaceElement(
        [resource1],
        'typing',
        prepare: () => prepared.future,
      );
      service.pushElement(element);
      final results = [service.undo(resource1), service.undo(resource1)];
      expect(results, everyElement(isA<Future<void>>()));
      prepared.complete();
      for (final result in results) {
        await result;
      }
      // As upstream, which does not look at the stack again.
      expect(element.undoCalls, 2);
      expect(service.getElements(resource1).future, [element, element]);
    });
  });
}

class _EmptyKey implements IUriComparisonKeyComputer {
  @override
  String getComparisonKey(ResourceUri uri) => '';
}

class _LateElement(ResourceUri resource, final void Function() _onRead)
    extends _Element {
  this : super(resource, '');

  @override
  String get label {
    _onRead();
    return 'late';
  }
}
