import '../../model.dart';
import '../position.dart';
import 'position_to_offset.dart';

extension TextModelPositionOffsetTransformer on ITextModel {
  /// Goes by the text that the model has when it is asked.
  PositionOffsetTransformerBase get positionOffsetTransformer =>
      _PositionOffsetTransformer(this);
}

class _PositionOffsetTransformer(final ITextModel _textModel)
    extends PositionOffsetTransformerBase {
  @override
  int getOffset(Position position) => _textModel.getOffsetAt(position);

  @override
  Position getPosition(int offset) => _textModel.getPositionAt(offset);
}
