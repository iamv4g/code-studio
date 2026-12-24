import 'package:collection/collection.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';

import '../../../../test/browser/test_code_editor.dart';

/// Takes the signs `|` out of [marked], and tells where they were.
(String, List<Position>) deserializePipePositions(String marked) {
  final positions = <Position>[];
  final lines = <String>[];
  for (final (i, line) in marked.split('\n').indexed) {
    final parts = line.split('|');
    var column = 1;
    for (final part in parts.take(parts.length - 1)) {
      column += part.length;
      positions.add(Position(i + 1, column));
    }
    lines.add(parts.join());
  }
  return (lines.join('\n'), positions);
}

/// Puts a sign `|` at each of [positions], which have to be in [text].
String serializePipePositions(String text, List<Position> positions) {
  final left = positions.sorted((a, b) => a.compareTo(b));
  final result = StringBuffer();
  var lineNumber = 1;
  var column = 1;
  void mark() {
    if (left.firstOrNull == Position(lineNumber, column)) {
      result.write('|');
      left.removeAt(0);
    }
  }

  for (var i = 0; i < text.length; i++) {
    mark();
    result.write(text[i]);
    if (text[i] == '\n') {
      lineNumber++;
      column = 1;
    } else {
      column++;
    }
  }
  mark();
  if (left.isNotEmpty) {
    throw StateError('Unexpected left over positions!!!');
  }
  return result.toString();
}

/// Runs [action] until [isDone], and collects what [record] says after each.
List<Position> testRepeatedActionAndExtractPositions(
  String text,
  Position initialPosition,
  void Function(TestCodeEditor editor) action,
  Position Function(TestCodeEditor editor) record,
  bool Function(TestCodeEditor editor) isDone, {
  EditorOptions? options,
}) {
  final stops = <Position>[];
  withTestCodeEditor(text, options: options, (editor) {
    editor.position = initialPosition;
    do {
      if (stops.length > 1000) {
        throw StateError(
          'Endless loop detected involving position ${editor.position}!',
        );
      }
      action(editor);
      stops.add(record(editor));
    } while (!isDone(editor));
  });
  return stops;
}
