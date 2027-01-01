import 'dart:math';

import 'package:donaco/src/editor/common/core/edit_operation.dart';
import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:test/test.dart';

import '../../test_text_model.dart';

/// Many cursors in one line cut it into many pieces, and each place in it is asked for.
void main() {
  for (final eol in ['\n', '\r\n']) {
    for (final after in ['', '${eol}last']) {
      test('each place of a line that ends with ${[eol, after]}', () {
        final random = Random(1);
        final text = createTextModel('first$eol$after');
        addTearDown(text.dispose);
        // Each letter goes before the last one, so that no two pieces are joined.
        var line = '';
        for (var i = 0; i < 300; i++) {
          final part = const ['a', 'bc', '😀', '\t', 'é'][random.nextInt(5)];
          final boundaries = [
            for (var at = 0; at <= line.length; at++)
              if (at == 0 || line.codeUnitAt(at - 1) & 0xfc00 != 0xd800) at,
          ];
          final at = boundaries[random.nextInt(boundaries.length)];
          line = line.replaceRange(at, at, part);
          text.applyEdits([
            SingleEditOperation.insert(Position(2, at + 1), part),
          ]);
        }

        expect(text.getLineContent(2), line);
        for (var column = 1; column <= line.length + 5; column++) {
          final isInPair =
              column > 1 &&
              column <= line.length + 1 &&
              line.codeUnitAt(column - 2) & 0xfc00 == 0xd800;
          final expected = isInPair ? column - 1 : min(column, line.length + 1);
          expect(
            text.validatePosition(Position(2, column)),
            Position(2, expected),
            reason: 'column $column',
          );
          if (isInPair) continue;
          final end = min(expected + 7, line.length + 1);
          final range = text.validateRange(Range(2, expected, 2, end));
          expect(
            text.getValueInRange(range),
            line.substring(range.startColumn - 1, range.endColumn - 1),
          );
          expect(
            text.getValueInRange(Range(1, 1, 2, expected)),
            'first$eol${line.substring(0, expected - 1)}',
          );
          if (after.isNotEmpty) {
            expect(
              text.getValueInRange(Range(2, expected, 3, 2)),
              '${line.substring(expected - 1)}${eol}l',
            );
          }
        }
      });
    }
  }

  test('a column behind the end, in a line of few pieces and of many', () {
    for (final count in [3, 100]) {
      for (final after in ['', '\nlast']) {
        final tree =
            (PieceTreeTextBufferBuilder()..acceptChunk('first\nz$after'))
                .finish()
                .create(.lf)
                .pieceTree;
        for (var i = 0; i < count; i++) {
          // Before the last one, so that no two pieces are joined.
          tree.insert(6, 'a', eolNormalized: true);
        }
        String behind() => tree.getValueInRange(const Range(2, 2, 2, 999));
        if (after.isEmpty) {
          expect(behind, throwsA(anything));
        } else {
          expect(behind(), '${'a' * (count - 1)}z\n');
        }
      }
    }
  });
}
