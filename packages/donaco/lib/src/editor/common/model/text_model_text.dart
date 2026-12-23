import '../core/range.dart';
import '../core/text/abstract_text.dart';
import '../core/text/text_length.dart';
import '../model.dart';

/// The text that a model has when it is read.
class TextModelText(final ITextModel _textModel) extends AbstractText {
  @override
  String getValueOfRange(Range range) => _textModel.getValueInRange(range);

  @override
  int getLineLength(int lineNumber) => _textModel.getLineLength(lineNumber);

  @override
  TextLength get length {
    final lastLineNumber = _textModel.lineCount;
    return TextLength(
      lastLineNumber - 1,
      _textModel.getLineLength(lastLineNumber),
    );
  }
}
