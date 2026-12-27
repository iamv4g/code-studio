import 'dart:typed_data';

import 'package:donaco/donaco.dart';

import 'measure.dart';

class _Element(@override final ResourceUri resource)
    implements IResourceUndoRedoElement {
  static int calls = 0;

  @override
  String get label => 'typing';

  @override
  String get code => 'typing';

  @override
  bool get confirmBeforeUndo => false;

  @override
  void undo() => calls++;

  @override
  void redo() => calls++;
}

class const _Dialogs() implements IDialogService {
  @override
  Future<bool> confirm({
    required String message,
    required String primaryButton,
    required String cancelButton,
  }) => throw StateError('Nothing has to be confirmed');

  @override
  Future<T> prompt<T>({
    required String message,
    required List<({String label, T value})> buttons,
    required T cancelValue,
  }) => throw StateError('Nothing has to be asked');
}

class const _Notifications() implements INotificationService {
  @override
  void warn(String message) => throw StateError(message);

  @override
  void error(Object error) => throw StateError('$error');

  @override
  void warnWithChoices(
    NotificationText message,
    List<({String label, void Function() run})> choices,
  ) => throw StateError('$message');
}

/// The same work as in `undo.ts`.
void main() {
  final resource = ResourceUri.parse('file:///home/user/project/lib/main.dart');
  var sum = 0;
  for (final count in [10, 1000]) {
    final services = 1000 ~/ count;
    final elements = [for (var i = 0; i < count; i++) _Element(resource)];
    UndoRedoService create() {
      final service = UndoRedoService(const _Dialogs(), const _Notifications());
      elements.forEach(service.pushElement);
      return service;
    }

    measure('$count elements: push', 1000, (_) {
      for (var i = 0; i < services; i++) {
        sum += create().canUndo(resource) ? 1 : 0;
      }
    });
    final service = create();
    measure('$count elements: undo all and redo all', 2000, (_) {
      for (var i = 0; i < services; i++) {
        while (service.canUndo(resource)) {
          service.undo(resource);
        }
        while (service.canRedo(resource)) {
          service.redo(resource);
        }
      }
    });
    measure('$count elements: get the last one', 1000, (_) {
      for (var i = 0; i < 1000; i++) {
        sum += service.getLastElement(resource) == null ? 0 : 1;
      }
    });
  }

  for (final count in [10, 1000]) {
    final words = 1000 ~/ count;
    List<TextChange> type() {
      var changes = [const TextChange(100, '', 100, 'x')];
      for (var i = 1; i < count; i++) {
        changes = compressConsecutiveTextChanges(changes, [
          TextChange(100 + i, '', 100 + i, 'x'),
        ]);
      }
      return changes;
    }

    measure('type $count characters into one change', 1000, (_) {
      for (var i = 0; i < words; i++) {
        sum += type().single.newLength;
      }
    });
  }
  for (final count in [10, 1000]) {
    // Each in its place in a large text, all in one element of the undo stack
    var random = 1;
    final edits = [
      for (var i = 0; i < count; i++)
        TextChange(
          (random = random * 48271 % 2147483647) % 1000000,
          '',
          random % 1000000,
          'x',
        ),
    ];
    measure('edit $count scattered places in one element', count, (_) {
      List<TextChange>? changes;
      for (final edit in edits) {
        changes = compressConsecutiveTextChanges(changes, [edit]);
      }
      sum += changes!.length;
    });
  }
  // The changes that a formatter makes in 1000 lines, and then in others.
  final format = [
    for (var i = 0; i < 1000; i++) TextChange(40 * i, '\t', 41 * i, '  '),
  ];
  final next = [
    for (var i = 0; i < 1000; i++)
      TextChange(41 * i + 20, 'a', 41 * i + 20, 'b'),
  ];
  measure('join 1000 changes with 1000 others', 1000, (_) {
    sum += compressConsecutiveTextChanges(format, next).length;
  });
  final bytes = Uint8List(
    format.fold(0, (size, change) => size + change.writeSize),
  );
  measure('write 1000 changes and read them', 1000, (_) {
    var offset = 0;
    for (final change in format) {
      offset = change.write(bytes, offset);
    }
    final read = <TextChange>[];
    for (var offset = 0; offset < bytes.length;) {
      final (:change, :end) = TextChange.read(bytes, offset);
      read.add(change);
      offset = end;
    }
    for (final change in read) {
      sum += change.newLength;
    }
  });
  keep(sum + _Element.calls);
  check('changes', compressConsecutiveTextChanges(format, next).join().length);
}
