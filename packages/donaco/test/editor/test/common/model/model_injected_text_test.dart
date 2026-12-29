// Upstream: src/vs/editor/test/common/model/modelInjectedText.test.ts
import 'package:donaco/src/editor/common/core/edit_operation.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_text_model.dart';

void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  test('Basic', () {
    final model = createTextModel('First Line\nSecond Line');
    addTearDown(model.dispose);
    final log = <String>[];
    void expectChanges(List<String> expected) {
      expect(log, expected);
      log.clear();
    }

    final viewModel = _SpyViewModel(log);
    model.registerViewModel(viewModel);
    ModelDeltaDecoration inject(String text, String description, Range range) =>
        ModelDeltaDecoration(
          range: range,
          options: ModelDecorationOptions(
            description: description,
            after: InjectedTextOptions(content: text),
            showIfCollapsed: true,
          ),
        );

    // Initial decoration
    final decorations = model.deltaDecorations([], [
      inject('injected1', 'test1', const Range(1, 1, 1, 1)),
    ]);
    expectChanges(['changed 1 1']);

    // Decoration change
    model.deltaDecorations(decorations, [
      inject('injected1', 'test1', const Range(2, 1, 2, 1)),
      inject('injected2', 'test2', const Range(2, 2, 2, 2)),
    ]);
    expectChanges(['changed 1 1', 'changed 2 2']);

    // Simple Insert
    model.applyEdits([
      const SingleEditOperation.replace(Range(2, 2, 2, 2), 'Hello'),
    ]);
    expectChanges(['changed 2 2']);

    // Multi-Line Insert
    model.pushEditOperations(null, [
      const SingleEditOperation.replace(Range(2, 2, 2, 2), '\n\n\n'),
    ], null);
    expect(
      [
        for (final ModelDecoration(:range, :options)
            in model.getAllDecorations())
          (options.description, range),
      ],
      const [('test1', Range(2, 1, 2, 1)), ('test2', Range(2, 2, 5, 6))],
    );
    expectChanges(['changed 2 2', 'inserted 3 3']);

    // Multi-Line Replace
    model.pushEditOperations(null, [
      SingleEditOperation.replace(const Range(3, 1, 5, 1), '\n' * 13),
    ], null);
    expectChanges([
      'changed 5 5',
      'changed 4 4',
      'changed 3 3',
      'inserted 6 11',
    ]);

    // Multi-Line Replace undo
    expect(model.undo(), isNull);
    expectChanges(['changed 2 2', 'deleted']);

    model.unregisterViewModel(viewModel);
  });
}

class _SpyViewModel(final List<String> _log) implements IViewModel {
  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {
    final changes = switch (event) {
      InternalModelContentChangeEvent(:final rawContentChangedEvent) =>
        rawContentChangedEvent.changes,
      ModelInjectedTextChangedEvent(:final changes) => changes,
      ModelSelectionsRestoredEvent() => const <ModelRawChange>[],
    };
    for (final change in changes) {
      _log.add(switch (change) {
        ModelRawLineChanged(:final lineNumber, :final lineNumberPostEdit) =>
          'changed $lineNumber $lineNumberPostEdit',
        ModelRawLinesInserted(:final fromLineNumber, :final count) =>
          'inserted $fromLineNumber $count',
        ModelRawLinesDeleted() => 'deleted',
        ModelRawEolChanged() => 'eol',
        ModelRawFlush() => 'flush',
      });
    }
  }

  @override
  void emitFollowedChanges() {}

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) {}
}
