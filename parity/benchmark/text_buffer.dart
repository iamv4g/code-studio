import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';

import 'measure.dart';

/// The same work as in `text_buffer.ts`, on a small file and on one of 5 MB.
void main() {
  _measureFile(100);
  _measureFile(100000);
}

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

  void edit(PieceTreeTextBuffer buffer, Range range, String text) {
    final result = buffer.applyEdits(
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
    );
    add(result.changes.first.rangeOffset);
  }

  PieceTreeTextBuffer scattered() {
    final buffer = factory.create(.lf);
    var random = 1;
    for (var i = 0; i < count; i++) {
      random = random * 48271 % 2147483647;
      final line = 1 + random % lines;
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
      final content = buffer.getLineContent(line);
      var hash = 0;
      for (var i = 0; i < content.length; i++) {
        hash = (hash + content.codeUnitAt(i)) & 0xffff;
      }
      add(hash);
    }
  });
  measure('$lines lines: read scattered lines', count, (_) {
    var random = 1;
    for (var i = 0; i < count; i++) {
      random = random * 48271 % 2147483647;
      add(buffer.getLineContent(1 + random % lines).length);
    }
  });
  measure('$lines lines: offset to position and back', count, (_) {
    var random = 1;
    for (var i = 0; i < count; i++) {
      random = random * 48271 % 2147483647;
      final position = buffer.getPositionAt(random % buffer.length);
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
