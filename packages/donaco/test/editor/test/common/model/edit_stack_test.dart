// Upstream: src/vs/editor/test/common/model/editStack.test.ts
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/edit_stack.dart';
import 'package:donaco/src/editor/common/text_model_edit_source.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../buffer_text_model.dart';

Object _describe(SingleModelEditStackData data) => [
  data.beforeVersionId,
  data.afterVersionId,
  data.beforeEol,
  data.afterEol,
  data.beforeCursorState,
  data.afterCursorState,
  data.changes,
];

void main() {
  group('EditStack', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('issue #118041: unicode character undo bug', () {
      final stackData = SingleModelEditStackData(
        beforeVersionId: 1,
        afterVersionId: 2,
        beforeEol: .lf,
        afterEol: .lf,
        beforeCursorState: const [Selection(10, 2, 10, 2)],
        afterCursorState: const [Selection(10, 1, 10, 1)],
        changes: const [TextChange(428, '\ufeff', 428, '')],
      );

      final buff = stackData.serialize();
      final actual = SingleModelEditStackData.deserialize(buff);

      expect(_describe(actual), _describe(stackData));
    });
  });

  // The tests below are our own.

  group('SingleModelEditStackData', () {
    test('keeps everything in its bytes', () {
      final data = SingleModelEditStackData(
        beforeVersionId: 0x01020304,
        afterVersionId: 7,
        beforeEol: .lf,
        afterEol: .crlf,
        beforeCursorState: const [Selection(1, 2, 3, 4), Selection(8, 7, 6, 5)],
        afterCursorState: null,
        changes: const [
          TextChange(1, 'a', 2, 'bc'),
          TextChange(9, '', 8, '😀'),
        ],
      );
      final bytes = data.serialize();
      expect(bytes.take(14), [1, 2, 3, 4, 0, 0, 0, 7, 0, 1, 0, 0, 0, 2]);
      final read = SingleModelEditStackData.deserialize(bytes);
      expect(read.afterCursorState, isEmpty);
      read.afterCursorState = null;
      expect(_describe(read), _describe(data));

      // Also from a part of a longer list
      final longer = Uint8List(bytes.length + 9)..setAll(5, bytes);
      final part = Uint8List.sublistView(longer, 5, 5 + bytes.length);
      expect(SingleModelEditStackData.deserialize(part).changes, data.changes);
    });

    void append(SingleModelEditStackData data, List<TextChange> changes) =>
        data.append(
          changes,
          afterEol: .lf,
          afterVersionId: 1,
          afterCursorState: null,
        );
    SingleModelEditStackData empty() => SingleModelEditStackData(
      beforeVersionId: 1,
      afterVersionId: 1,
      beforeEol: .lf,
      afterEol: .lf,
      beforeCursorState: null,
      afterCursorState: null,
      changes: [],
    );

    test('has what the compressor gives, also for typed text', () {
      var random = 1;
      int next(int limit) => (random = random * 48271 % 2147483647) % limit;
      for (var round = 0; round < 400; round++) {
        final data = empty();
        var expected = <TextChange>[];
        var text = 'some text';
        var cursor = next(text.length + 1);
        for (var i = 0; i < 30; i++) {
          if (next(12) == 0) {
            cursor = next(text.length + 1);
          }
          // Mostly typed at the cursor, or put in the place of what is before it
          final starts = [
            if (next(10) == 0) cursor ~/ 2,
            next(3) == 0 ? cursor - next(math.min(4, cursor + 1)) : cursor,
          ];
          final changes = <TextChange>[];
          var delta = 0;
          for (final (index, start) in starts.indexed) {
            final end = index == starts.length - 1 ? cursor : start;
            final inserted = const ['a', 'ộ', '', 'bcd'][next(4)];
            changes.add(
              TextChange(
                start,
                text.substring(start, end),
                start + delta,
                inserted,
              ),
            );
            delta += inserted.length - (end - start);
          }
          for (final change in changes.reversed) {
            text = text.replaceRange(
              change.oldPosition,
              change.oldEnd,
              change.newText,
            );
          }
          cursor = changes.last.newEnd;
          append(data, List.unmodifiable(changes));
          expected = compressConsecutiveTextChanges(expected, changes);
          if (next(8) == 0) {
            expect(data.changes, expected);
          }
        }
        expect(data.changes, expected);
      }
    });

    test('leaves the lists alone that it was given and that it gave', () {
      final data = empty();
      final first = [const TextChange(0, '', 0, 'x')];
      append(data, first);
      append(data, const [TextChange(1, '', 1, 'y')]);
      final read = data.changes;
      expect(read, const [TextChange(0, '', 0, 'xy')]);
      append(data, const [TextChange(2, '', 2, 'z')]);
      expect(data.changes, const [TextChange(0, '', 0, 'xyz')]);
      expect(read, const [TextChange(0, '', 0, 'xy')]);
      expect(first, const [TextChange(0, '', 0, 'x')]);
    });

    test('joins typed text with changes that it already had', () {
      // The first one has no effect, and the compressor leaves it out.
      const had = [TextChange(0, '', 0, ''), TextChange(3, '', 3, 'q')];
      const typed = [TextChange(4, '', 4, 'r')];
      final data = SingleModelEditStackData(
        beforeVersionId: 1,
        afterVersionId: 1,
        beforeEol: .lf,
        afterEol: .lf,
        beforeCursorState: null,
        afterCursorState: null,
        changes: had,
      );
      append(data, typed);
      expect(data.changes, const [TextChange(3, '', 3, 'qr')]);
      expect(data.changes, compressConsecutiveTextChanges(had, typed));
    });

    test('deletes the end of a text of any length', () {
      for (var length = 250; length < 270; length++) {
        for (var count = 1; count < 4; count++) {
          final text = [for (var i = 0; i < length; i++) '${i % 10}'].join();
          final start = length - count;
          final data = empty();
          append(data, [TextChange(0, '', 0, text)]);
          append(data, [TextChange(start, text.substring(start), start, '')]);
          expect(data.changes, [
            TextChange(0, '', 0, text.substring(0, start)),
          ]);
        }
      }
    });

    test('deletes a long text from its end', () {
      final text = [for (var i = 0; i < 300; i++) '$i,'].join();
      final data = empty();
      append(data, [TextChange(0, '', 0, text)]);
      for (var end = text.length; end > 1; end--) {
        append(data, [TextChange(end - 1, text[end - 1], end - 1, '')]);
        if (end % 100 == 0) {
          expect(data.changes.single.newText, text.substring(0, end - 1));
        }
      }
      expect(data.changes, const [TextChange(0, '', 0, '0')]);
      append(data, const [TextChange(0, '0', 0, '')]);
      expect(data.changes, isEmpty);
    });

    test('keeps each line ending in its place', () {
      for (final before in EndOfLineSequence.values) {
        for (final after in EndOfLineSequence.values) {
          final bytes = SingleModelEditStackData(
            beforeVersionId: 0,
            afterVersionId: 0,
            beforeEol: before,
            afterEol: after,
            beforeCursorState: null,
            afterCursorState: null,
            changes: const [],
          ).serialize();
          expect(bytes.sublist(8, 10), [before.index, after.index]);
          final read = SingleModelEditStackData.deserialize(bytes);
          expect((read.beforeEol, read.afterEol), (before, after));
        }
      }
    });

    test('joins the changes that are appended', () {
      final data = SingleModelEditStackData.create(_Model('a', 'a'), const [
        Selection(1, 1, 1, 1),
      ]);
      expect((data.beforeVersionId, data.afterVersionId), (1, 1));
      expect(data.afterCursorState, const [Selection(1, 1, 1, 1)]);
      for (final (i, text) in ['x', 'y'].indexed) {
        data.append(
          [TextChange(i, '', i, text)],
          afterEol: .crlf,
          afterVersionId: 2 + i,
          afterCursorState: null,
        );
      }
      expect(data.changes, const [TextChange(0, '', 0, 'xy')]);
      expect(data.beforeEol, EndOfLineSequence.lf);
      expect(data.afterEol, EndOfLineSequence.crlf);
      expect((data.beforeVersionId, data.afterVersionId), (1, 3));
      expect(data.afterCursorState, isNull);
      data.append(
        const [],
        afterEol: .lf,
        afterVersionId: 9,
        afterCursorState: const [],
      );
      expect(data.changes, const [TextChange(0, '', 0, 'xy')]);
      expect(data.afterEol, EndOfLineSequence.lf);
      expect(data.afterVersionId, 9);
    });
  });

  group('SingleModelEditStackElement', () {
    const cursors = [Selection(1, 1, 1, 1)];

    SingleModelEditStackElement element(_Model model) =>
        SingleModelEditStackElement('Label', 'code', model, cursors)..append(
          model,
          const [TextChange(0, '', 0, 'x')],
          afterEol: .crlf,
          afterVersionId: 5,
          afterCursorState: null,
        );

    test('knows its model', () {
      final model = _Model('a', 'a');
      final other = _Model('b', 'b');
      final edits = element(model);
      expect((edits.label, edits.code), ('Label', 'code'));
      expect(edits.confirmBeforeUndo, isFalse);
      expect(edits.resource, model.uri);
      expect(edits.model, same(model));
      expect(edits.matchesResource(ResourceUri.parse('test:a')), isTrue);
      expect(edits.matchesResource(other.uri), isFalse);
      expect(edits.canAppend(model), isTrue);
      expect(edits.canAppend(_Model('a', 'a')), isFalse);

      edits.releaseModel(model.uri);
      expect(edits.model, isNull);
      expect(edits.resource, model.uri);
      expect(edits.canAppend(model), isFalse);
      expect(edits.undo, throwsStateError);
      expect(edits.redo, throwsStateError);

      edits.setModel(other);
      expect(edits.model, same(other));
      expect(edits.resource, other.uri);
      edits.undo();
      expect(other.log, hasLength(1));
      edits.releaseModel(model.uri);
      expect(edits.resource, model.uri);
    });

    test('takes more changes only while it is open', () {
      final model = _Model('a', 'a');
      final edits = element(model);
      void append() => edits.append(
        model,
        const [TextChange(1, '', 1, 'y')],
        afterEol: .lf,
        afterVersionId: 6,
        afterCursorState: null,
      );

      edits
        ..close()
        ..close();
      expect(edits.canAppend(model), isFalse);
      append();
      expect('$edits', '(insert@0 "x")');

      edits
        ..open()
        ..open();
      expect(edits.canAppend(model), isTrue);
      append();
      expect('$edits', '(insert@0 "xy")');

      for (final close in [
        edits.undo,
        edits.redo,
        () => edits.heapSize(model.uri),
      ]) {
        edits.open();
        close();
        expect(edits.canAppend(model), isFalse);
      }
    });

    test('gives the model what it needs', () {
      final model = _Model('a', 'a');
      element(model)
        ..undo()
        ..redo();
      expect(model.log, [
        'undo [(insert@0 "x")] EndOfLineSequence.lf 1 $cursors',
        'redo [(insert@0 "x")] EndOfLineSequence.crlf 5 []',
      ]);
    });

    test('knows its size', () {
      final model = _Model('a', 'a');
      // 10 for the versions and line endings, 20 and 4 for the selections, 4
      // for the number of changes, 18 for the change, and 168
      expect(element(model).heapSize(model.uri), 224);
    });
  });

  group('MultiModelEditStackElement', () {
    late _Model a;
    late _Model b;
    late List<SingleModelEditStackElement> singles;
    late MultiModelEditStackElement edits;

    setUp(() {
      a = _Model('dir/a.txt', 'a');
      b = _Model('dir/b.txt', 'b');
      singles = [
        for (final model in [a, b])
          SingleModelEditStackElement('', '', model, null),
      ];
      edits = MultiModelEditStackElement('Label', 'code', singles);
    });

    test('knows its models', () {
      expect((edits.label, edits.code), ('Label', 'code'));
      expect(edits.confirmBeforeUndo, isFalse);
      expect(edits.resources, [a.uri, b.uri]);
      expect(edits.split(), singles);
      expect(edits.matchesResource(b.uri), isTrue);
      expect(edits.matchesResource(ResourceUri.parse('test:c')), isFalse);
      expect(edits.missingModels, isEmpty);

      edits.releaseModel(b.uri);
      expect(edits.missingModels, [b.uri]);
      expect(singles.first.model, same(a));
      final newB = _Model('dir/b.txt', 'b');
      edits
        ..setModel(newB)
        ..setModel(_Model('c', 'c'))
        ..releaseModel(ResourceUri.parse('test:c'));
      expect(edits.missingModels, isEmpty);
      expect(singles.last.model, same(newB));

      expect(edits.heapSize(a.uri), singles.first.heapSize(a.uri));
      expect(edits.heapSize(ResourceUri.parse('test:c')), 0);
    });

    test('takes changes until it is closed or undone', () {
      expect(edits.canAppend(b), isTrue);
      expect(edits.canAppend(_Model('c', 'c')), isFalse);
      edits.append(
        b,
        const [TextChange(0, '', 0, 'x')],
        afterEol: .lf,
        afterVersionId: 5,
        afterCursorState: null,
      );
      expect('$edits', '{a.txt: , b.txt: (insert@0 "x")}');

      edits
        ..close()
        ..open();
      expect(edits.canAppend(b), isFalse);

      edits = MultiModelEditStackElement('', '', singles);
      expect(edits.canAppend(b), isTrue);
      edits.undo();
      singles.last.open();
      expect(edits.canAppend(b), isFalse);
    });

    test('undoes and redoes all models', () {
      edits
        ..undo()
        ..redo();
      for (final model in [a, b]) {
        expect(model.log, [startsWith('undo []'), startsWith('redo []')]);
      }
    });

    test('lets its delegate prepare the models', () {
      expect(edits.prepareUndoRedo(), isNull);
      final delegate = _Delegate();
      edits.delegate = delegate;
      expect(edits.prepareUndoRedo(), Disposable.none);
      expect(delegate.element, same(edits));
    });
  });

  group('EditStack with a model', () {
    late _Model model;
    late UndoRedoService service;
    late EditStack stack;

    setUp(() {
      model = _Model('a', 'one two');
      service = UndoRedoService(_Unused(), _Unused());
      stack = EditStack(model, service);
    });

    List<UndoRedoElement> elements() => service.getElements(model.uri).past;

    void type(int column, String text) => stack.pushEditOperation(null, [
      SingleEditOperation(range: Range(1, column, 1, column), text: text),
    ], null);

    test('puts edits into one element until it is closed', () {
      type(1, 'a');
      type(2, 'b');
      expect(elements(), hasLength(1));
      expect('${elements().single}', '(insert@0 "ab")');
      expect(elements().single.label, 'Typing');
      expect(elements().single.code, 'undoredo.textBufferEdit');

      stack.pushStackElement();
      type(3, 'c');
      expect(elements(), hasLength(2));

      stack
        ..pushStackElement()
        ..popStackElement();
      type(4, 'd');
      expect(elements(), hasLength(2));

      stack.clear();
      expect(elements(), isEmpty);
      stack
        ..pushStackElement()
        ..popStackElement();
    });

    test('begins a new element behind one of others', () {
      type(1, 'a');
      service.pushElement(_OtherElement(model.uri));
      stack
        ..pushStackElement()
        ..popStackElement();
      type(2, 'b');
      expect(elements(), hasLength(3));
    });

    test('keeps the group and the reason', () {
      final group = UndoRedoGroup();
      void push(TextModelEditSource? reason) => stack.pushEditOperation(
        null,
        const [SingleEditOperation(range: Range(1, 1, 1, 1), text: 'a')],
        null,
        group: group,
        reason: reason,
      );
      push(null);
      expect(model.reason?.type, 'pushEditOperation');
      push(.setValue);
      expect(model.reason, same(TextModelEditSource.setValue));
      expect(group.nextOrder(), 2);
    });

    test('keeps the versions and the cursors', () {
      const before = [Selection(1, 1, 1, 1)];
      const after = [Selection(1, 2, 1, 2)];
      List<ValidEditOperation>? inverse;
      expect(
        stack.pushEditOperation(
          before,
          const [SingleEditOperation(range: Range(1, 1, 1, 1), text: 'a')],
          (edits) {
            inverse = edits;
            return after;
          },
        ),
        after,
      );
      expect(inverse?.single.range, const Range(1, 1, 1, 2));
      stack.pushEol(.crlf);
      service
        ..undo(model.uri)
        ..redo(model.uri);
      expect(model.log, [
        'undo [(insert@0 "a")] EndOfLineSequence.lf 1 $before',
        'redo [(insert@0 "a")] EndOfLineSequence.crlf 3 []',
      ]);
    });

    test('sorts the changes, and keeps the order at one place', () {
      // `List.sort` keeps the order of a few changes too, but not of so many.
      stack.pushEditOperation(null, [
        const SingleEditOperation(range: Range(1, 5, 1, 8), text: 'x'),
        const SingleEditOperation(range: Range(1, 1, 1, 4), text: 'y'),
        for (var i = 0; i < 60; i++)
          SingleEditOperation(range: const Range(1, 4, 1, 4), text: '$i'),
      ], null);
      expect(
        '${elements().single}',
        [
          '(replace@0 "one" with "y")',
          for (var i = 0; i < 60; i++) '(insert@3 "$i")',
          '(replace@4 "two" with "x")',
        ].join(', '),
      );
    });

    test('goes on when the state of the cursors cannot be computed', () {
      final errors = <Object>[];
      final handler = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = handler);
      expect(
        stack.pushEditOperation(const [], const [
          SingleEditOperation(range: Range(1, 1, 1, 1), text: 'a'),
        ], (_) => throw StateError('no')),
        isNull,
      );
      expect(errors.single, isStateError);
      expect(elements(), hasLength(1));
    });
  });
}

/// A model that writes down what is undone and redone.
class _Model(String path, super.text) extends BufferTextModel {
  final List<String> log = [];
  TextModelEditSource? reason;

  @override
  final ResourceUri uri = ResourceUri.parse('test:$path');

  @override
  int alternativeVersionId = 1;

  @override
  EndOfLineSequence get endOfLineSequence => eol == '\n' ? .lf : .crlf;

  @override
  void setEol(EndOfLineSequence eol) {
    super.setEol(eol);
    alternativeVersionId++;
  }

  @override
  List<ValidEditOperation>? applyEdits(
    List<SingleEditOperation> operations, {
    // Nullable because of the noSuchMethod of the class above
    bool? computeUndoEdits,
    TextModelEditSource? reason,
  }) {
    this.reason = reason;
    alternativeVersionId++;
    return buffer
        .applyEdits(
          [
            for (final SingleEditOperation(:range, :text) in operations)
              ValidAnnotatedEditOperation(
                identifier: null,
                range: range,
                text: text,
                forceMoveMarkers: false,
                isAutoWhitespaceEdit: false,
                isTracked: false,
              ),
          ],
          recordTrimAutoWhitespace: false,
          computeUndoEdits: computeUndoEdits ?? false,
        )
        .reverseEdits;
  }

  @override
  void applyUndo(
    List<TextChange> changes,
    EndOfLineSequence eol,
    int resultingAlternativeVersionId,
    List<Selection>? resultingSelection,
  ) => log.add(
    'undo $changes $eol $resultingAlternativeVersionId $resultingSelection',
  );

  @override
  void applyRedo(
    List<TextChange> changes,
    EndOfLineSequence eol,
    int resultingAlternativeVersionId,
    List<Selection>? resultingSelection,
  ) => log.add(
    'redo $changes $eol $resultingAlternativeVersionId $resultingSelection',
  );
}

/// A service that the undo service only asks for elements of several models.
class _Unused implements IDialogService, INotificationService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Delegate implements IUndoRedoDelegate {
  MultiModelEditStackElement? element;

  @override
  IDisposable prepareUndoRedo(MultiModelEditStackElement element) {
    this.element = element;
    return Disposable.none;
  }
}

class _OtherElement(@override final ResourceUri resource)
    implements IResourceUndoRedoElement {
  @override
  String get label => 'Other';

  @override
  String get code => 'other';

  @override
  bool get confirmBeforeUndo => false;

  @override
  void undo() {}

  @override
  void redo() {}
}
