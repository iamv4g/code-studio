import 'package:donaco/src/editor/common/core/edit_operation.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/model/text_model_string_edit.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_text_model.dart';

// Our own test: upstream has none for `textModelStringEdit.ts`.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  test('the changes of an event are an edit of the text before them', () {
    const text = 'one\ntwo\nthree\nfour';
    final model = createTextModel(text);
    addTearDown(model.dispose);
    final edited = <String>[];
    final subscription = model.onDidChangeContent.listen(
      (event) => edited.add(event.changes.toStringEdit().apply(text)),
    );
    addTearDown(subscription.dispose);
    model.applyEdits([
      const SingleEditOperation.replace(Range(1, 2, 2, 1), 'x\ny\n'),
      const SingleEditOperation.replace(Range(3, 1, 3, 1), 'z'),
      const SingleEditOperation.delete(Range(4, 2, 4, 4)),
    ]);
    expect(model.getValue(), 'ox\ny\ntwo\nzthree\nfr');
    expect(edited, [model.getValue()]);
  });
}
