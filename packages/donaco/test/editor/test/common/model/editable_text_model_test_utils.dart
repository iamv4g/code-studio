import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:test/test.dart';

import '../test_text_model.dart';

void testApplyEditsWithSyncedModels(
  List<String> original,
  List<SingleEditOperation> edits,
  List<String> expected, {
  bool inputEditsAreInvalid = false,
}) {
  final originalStr = original.join('\n');
  final expectedStr = expected.join('\n');

  assertSyncedModels(originalStr, (model, assertMirrorModels) {
    // Apply edits & collect inverse edits
    final inverseEdits = model.applyEdits(edits, computeUndoEdits: true)!;

    // Assert edits produced expected result
    expect(model.getValue(eol: .lf), expectedStr);

    assertMirrorModels();

    // Apply the inverse edits
    final inverseInverseEdits = model.applyEdits([
      for (final edit in inverseEdits)
        SingleEditOperation(
          range: edit.range,
          text: edit.text,
          identifier: edit.identifier,
        ),
    ], computeUndoEdits: true)!;

    // Assert the inverse edits brought back model to original state
    expect(model.getValue(eol: .lf), originalStr);

    if (!inputEditsAreInvalid) {
      // Assert the inverse of the inverse edits are the original edits
      expect(
        [for (final edit in inverseInverseEdits) (edit.range, edit.text)],
        [for (final edit in edits) (edit.range, edit.text)],
      );
    }

    assertMirrorModels();
  });
}

void _assertLineMapping(TextModel model) {
  final allText = model.getValue();

  var line = 1;
  var column = 1;
  var previousIsCarriageReturn = false;
  for (var offset = 0; offset <= allText.length; offset++) {
    // The position coordinate system cannot express the position between \r and
    // \n
    final correction = previousIsCarriageReturn ? -1 : 0;
    final position = Position(line, column + correction);
    expect(
      model.getOffsetAt(position),
      offset + correction,
      reason: 'getOffsetAt mismatch for position $position',
    );
    expect(
      model.getPositionAt(offset),
      position,
      reason: 'getPositionAt mismatch for offset $offset',
    );

    if (allText.startsWith('\n', offset)) {
      line++;
      column = 1;
    } else {
      column++;
    }
    previousIsCarriageReturn = allText.startsWith('\r', offset);
  }
}

void assertSyncedModels(
  String text,
  void Function(TextModel model, void Function() assertMirrorModels) callback, [
  void Function(TextModel model)? setup,
]) {
  final model = createTextModel(text)..setEol(.lf);
  _assertLineMapping(model);

  if (setup != null) {
    setup(model);
    _assertLineMapping(model);
  }

  final mirror = MirrorText(model);
  final disposable = model.onDidChangeContent.listen(mirror.accept);

  callback(model, () {
    _assertLineMapping(model);
    mirror.expectSameAs(model);
  });

  disposable.dispose();
  model.dispose();
}

/// Follows the text of a model by its events, in the place of upstream's
/// `MirrorTextModel`.
class MirrorText(TextModel model) {
  String _text = model.getValue();
  int _versionId = model.versionId;

  void accept(ModelContentChangedEvent event) {
    expect(event.versionId, greaterThan(_versionId));
    _versionId = event.versionId;
    for (final change in event.changes) {
      final start = _offsetOf(change.range.startPosition);
      final end = _offsetOf(change.range.endPosition);
      expect((change.rangeOffset, change.rangeLength), (start, end - start));
      _text = _text.replaceRange(start, end, change.text);
    }
  }

  int _offsetOf(Position position) {
    var offset = 0;
    for (var line = 1; line < position.lineNumber; line++) {
      offset = _text.indexOf('\n', offset) + 1;
    }
    return offset + position.column - 1;
  }

  void expectSameAs(TextModel model) {
    expect(_text, model.getValue());
    expect(_versionId, model.versionId);
  }
}
