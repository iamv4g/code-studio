import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/ranges/offset_range.dart';
import 'package:donaco/src/editor/common/core/text/get_position_offset_transformer_from_text_model.dart';
import 'package:donaco/src/editor/common/core/text/text_length.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model/text_model_text.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_text_model.dart';

// Our own tests: upstream has none for `textModelText.ts` and
// `getPositionOffsetTransformerFromTextModel.ts`.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  late TextModel model;
  setUp(() => model = createTextModel('one\ntwo\nthree'));
  tearDown(() => model.dispose());

  test('a text model can be read as a text, which follows its changes', () {
    final text = TextModelText(model);
    expect(text.length, const TextLength(2, 5));
    expect(text.value, 'one\ntwo\nthree');
    expect(text.getLineLength(3), 5);
    expect(text.getValueOfRange(const Range(1, 3, 2, 2)), 'e\nt');
    model.setValue('ab');
    expect(text.length, const TextLength(0, 2));
    expect(text.value, 'ab');
  });

  test('a text model turns positions into offsets and back', () {
    final transformer = model.positionOffsetTransformer;
    expect(transformer.getOffset(const Position(2, 2)), 5);
    expect(transformer.getPosition(8), const Position(3, 1));
    expect(
      transformer.getRange(OffsetRange(2, 5)),
      const Range(1, 3, 2, 2),
    );
    model.setValue('\n\n\n');
    expect(transformer.getPosition(3), const Position(4, 1));
  });
}
