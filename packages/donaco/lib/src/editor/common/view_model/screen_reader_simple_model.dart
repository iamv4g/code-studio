import '../core/position.dart';
import '../core/range.dart';
import '../model.dart';

/// What a screen reader needs of the lines in the view.
abstract interface class ISimpleModel {
  int get lineCount;
  String getLineContent(int lineNumber);
  int getLineMaxColumn(int lineNumber);
  String getValueInRange(Range range, EndOfLinePreference eol);
  int getValueLengthInRange(Range range, EndOfLinePreference eol);
  Position modifyPosition(Position position, int offset);
}
