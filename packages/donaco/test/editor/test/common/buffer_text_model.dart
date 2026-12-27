import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';

/// The text of an [ITextModel] without the rest of it, for code that only reads
/// lines and offsets.
class BufferTextModel(String text) implements ITextModel {
  final ITextBuffer buffer = createTextBufferFactory(text).create(.lf);

  @override
  bool get isDisposed => false;
  @override
  bool get isDisposing => false;

  @override
  int get lineCount => buffer.lineCount;

  @override
  String get eol => buffer.eol;

  @override
  void setEol(EndOfLineSequence eol) =>
      buffer.setEol(eol == .lf ? '\n' : '\r\n');

  @override
  Range get fullModelRange =>
      Range(1, 1, lineCount, buffer.getLineLength(lineCount) + 1);

  @override
  String getLineContent(int lineNumber) => buffer.getLineContent(lineNumber);

  @override
  String getValueInRange(
    Range range, [
    EndOfLinePreference eol = .textDefined,
  ]) => buffer.getValueInRange(range, eol);

  @override
  int getOffsetAt(Position position) =>
      buffer.getOffsetAt(position.lineNumber, position.column);

  @override
  Position getPositionAt(int offset) => buffer.getPositionAt(offset);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
