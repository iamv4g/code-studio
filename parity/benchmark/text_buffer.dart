import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';

import 'measure.dart';

/// The same work as in `text_buffer.ts`, on a small file and on one of 5 MB.
void main() {
  _measureTyping(100000);
  _measureFile(100);
  _measureFile(100000);
}

/// Types lines of 50 characters into an empty file and reads each of them after
/// each character, as the editor does. This shows whether a character costs
/// more the more was typed.
void _measureTyping(int characters) {
  var sum = 0;
  measure('type $characters characters and read', characters, (_) {
    final buffer = (PieceTreeTextBufferBuilder()..acceptChunk(''))
        .finish()
        .create(.lf);
    var line = 1;
    var column = 1;
    for (var i = 1; i <= characters; i++) {
      final isLineEnd = i % 50 == 0;
      _edit(buffer, Range(line, column, line, column), isLineEnd ? '\n' : 'x');
      if (isLineEnd) {
        line++;
        column = 1;
      } else {
        column++;
      }
      sum = (sum + buffer.getLineContent(line).length) % 1000003;
    }
  });
  keep(sum);
}

/// Returns the offset of the edit.
int _edit(PieceTreeTextBuffer buffer, Range range, String text) => buffer
    .applyEdits(
      [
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
      computeUndoEdits: true,
    )
    .changes
    .first
    .rangeOffset;

void _measureFile(int lines) {
  const count = 1000;
  final text = [
    for (var i = 0; i < lines; i++)
      '${' ' * (i % 5 * 2)}const value$i = compute(${i * 7919 % 10007}, "text");',
  ].join('\n');
  const size = 65536;
  final chunks = [
    for (var i = 0; i < text.length; i += size)
      text.substring(i, math.min(i + size, text.length)),
  ];
  PieceTreeTextBufferFactory read() {
    final builder = PieceTreeTextBufferBuilder();
    chunks.forEach(builder.acceptChunk);
    return builder.finish();
  }

  final factory = read();
  var sum = 0;
  void add(int value) => sum = (sum + value) % 1000003;

  // Made before the clock runs: `%` takes long for such numbers on the web.
  var random = 1;
  final randoms = [
    for (var i = 0; i < 2 * count; i++) random = random * 48271 % 2147483647,
  ];
  final editedLines = [
    for (final random in randoms.take(count)) 1 + random % lines,
  ];
  final randomLines = [
    for (final random in randoms.skip(count)) 1 + random % lines,
  ];
  final randomOffsets = [
    for (final random in randoms.skip(count)) random % text.length,
  ];

  /// Reads all characters, since a substring of V8 copies none of them.
  void addCharacters(String text) {
    var hash = 0;
    for (var i = 0; i < text.length; i++) {
      hash = (hash + text.codeUnitAt(i)) & 0xffff;
    }
    add(hash);
  }

  void edit(PieceTreeTextBuffer buffer, Range range, String text) =>
      add(_edit(buffer, range, text));

  PieceTreeTextBuffer scattered() {
    final buffer = factory.create(.lf);
    for (final (i, line) in editedLines.indexed) {
      edit(
        buffer,
        Range(line, 3, line, i.isEven ? 3 : 8),
        i.isEven ? 'abcde' : '',
      );
    }
    return buffer;
  }

  final middle = lines ~/ 2;
  measure('$lines lines: open, for each line', lines, (_) {
    add(read().create(.lf).lineCount);
  });
  measure('$lines lines: type in one place', count, (_) {
    final buffer = factory.create(.lf);
    for (var i = 1; i <= count; i++) {
      edit(buffer, Range(middle, i, middle, i), 'x');
    }
  });
  measure('$lines lines: type and read the line', 100, (_) {
    final buffer = factory.create(.lf);
    for (var i = 1; i <= 100; i++) {
      edit(buffer, Range(middle, i, middle, i), 'x');
      add(buffer.getLineContent(middle).codeUnitAt(i));
    }
  });
  measure('$lines lines: edit in scattered places', count, (_) => scattered());
  final buffer = scattered();
  measure('$lines lines: read all lines', lines, (_) {
    for (var line = 1; line <= lines; line++) {
      add(buffer.getLineContent(line).length);
    }
  });
  measure('$lines lines: read all characters', lines, (_) {
    for (var line = 1; line <= lines; line++) {
      addCharacters(buffer.getLineContent(line));
    }
  });
  measure('$lines lines: read scattered lines', count, (_) {
    for (final line in randomLines) {
      add(buffer.getLineContent(line).length);
    }
  });
  measure('$lines lines: read the edited lines', count, (_) {
    for (final line in editedLines) {
      add(buffer.getLineContent(line).length);
    }
  });
  measure('$lines lines: read scattered characters', count, (_) {
    for (final line in randomLines) {
      addCharacters(buffer.getLineContent(line));
    }
  });
  measure('$lines lines: offset to position and back', count, (_) {
    for (final offset in randomOffsets) {
      final position = buffer.getPositionAt(offset);
      add(buffer.getOffsetAt(position.lineNumber, position.column));
    }
  });

  sum = 0;
  final last = scattered();
  for (var line = 1; line <= lines; line++) {
    add(last.getLineContent(line).length * line);
  }
  check('$lines lines', '$sum ${last.length}');
}
