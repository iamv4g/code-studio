// Upstream: src/vs/editor/test/common/model/textChange.test.ts

import 'dart:typed_data';

import 'package:donaco/src/editor/common/core/text_change.dart';
import 'package:test/test.dart';

typedef _GeneratedEdit = ({int offset, int length, String text});

void main() {
  group('TextChangeCompressor', () {
    String getResultingContent(
      String initialContent,
      List<_GeneratedEdit> edits,
    ) {
      var content = initialContent;
      for (final (:offset, :length, :text) in edits.reversed) {
        content = content.replaceRange(offset, offset + length, text);
      }
      return content;
    }

    List<TextChange> getTextChanges(
      String initialContent,
      List<_GeneratedEdit> edits,
    ) {
      var content = initialContent;
      final changes = <TextChange>[];
      var deltaOffset = 0;

      for (final (:offset, :length, :text) in edits) {
        final position = offset + deltaOffset;
        final oldText = content.substring(position, position + length);

        content = content.replaceRange(position, position + length, text);

        changes.add(TextChange(offset, oldText, position, text));

        deltaOffset += text.length - length;
      }

      return changes;
    }

    void assertCompression(
      String initialText,
      List<_GeneratedEdit> edit1,
      List<_GeneratedEdit> edit2,
    ) {
      final tmpText = getResultingContent(initialText, edit1);
      final chg1 = getTextChanges(initialText, edit1);

      final finalText = getResultingContent(tmpText, edit2);
      final chg2 = getTextChanges(tmpText, edit2);

      final compressedTextChanges = compressConsecutiveTextChanges(chg1, chg2);

      // Check that the compression was correct
      final actualDoResult = getResultingContent(initialText, [
        for (final change in compressedTextChanges)
          (
            offset: change.oldPosition,
            length: change.oldLength,
            text: change.newText,
          ),
      ]);
      expect(actualDoResult, finalText);

      final actualUndoResult = getResultingContent(finalText, [
        for (final change in compressedTextChanges)
          (
            offset: change.newPosition,
            length: change.newLength,
            text: change.oldText,
          ),
      ]);
      expect(actualUndoResult, initialText);
    }

    test('simple 1', () {
      assertCompression(
        '',
        [(offset: 0, length: 0, text: 'h')],
        [(offset: 1, length: 0, text: 'e')],
      );
    });

    test('simple 2', () {
      assertCompression(
        '|',
        [(offset: 0, length: 0, text: 'h')],
        [(offset: 2, length: 0, text: 'e')],
      );
    });

    test('complex1', () {
      assertCompression(
        'abcdefghij',
        [
          (offset: 0, length: 3, text: 'qh'),
          (offset: 5, length: 0, text: '1'),
          (offset: 8, length: 2, text: 'X'),
        ],
        [(offset: 1, length: 0, text: 'Z'), (offset: 3, length: 3, text: 'Y')],
      );
    });

    test('gen1', () {
      assertCompression(
        'kxm',
        [(offset: 0, length: 1, text: 'tod_neu')],
        [(offset: 1, length: 2, text: 'sag_e')],
      );
    });

    test('gen2', () {
      assertCompression(
        'kpb_r_v',
        [(offset: 5, length: 2, text: 'a_jvf_l')],
        [(offset: 10, length: 2, text: 'w')],
      );
    });

    test('gen3', () {
      assertCompression(
        'slu_w',
        [(offset: 4, length: 1, text: '_wfw')],
        [(offset: 3, length: 5, text: '')],
      );
    });

    test('gen4', () {
      assertCompression(
        '_e',
        [(offset: 2, length: 0, text: 'zo_b')],
        [(offset: 1, length: 3, text: 'tra')],
      );
    });

    test('gen5', () {
      assertCompression(
        'ssn_',
        [(offset: 0, length: 2, text: 'tat_nwe')],
        [(offset: 2, length: 6, text: 'jm')],
      );
    });

    test('gen6', () {
      assertCompression(
        'kl_nru',
        [(offset: 4, length: 1, text: '')],
        [(offset: 1, length: 4, text: '__ut')],
      );
    });
  });

  group('TextChange', () {
    test('issue #118041: unicode character undo bug', () {
      const textChange = TextChange(428, '\ufeff', 428, '');
      final buff = Uint8List(textChange.writeSize);
      textChange.write(buff, 0);
      expect(TextChange.read(buff, 0).change, textChange);
    });
  });

  group('compressConsecutiveTextChanges, not in upstream:', () {
    test('joins many changes that touch', () {
      expect(
        compressConsecutiveTextChanges(
          const [
            TextChange(0, 'a', 0, 'A'),
            TextChange(1, 'b', 1, 'B'),
            TextChange(2, 'c', 2, 'C'),
            TextChange(3, 'd', 3, 'D'),
          ],
          const [TextChange(10, 'x', 10, 'y')],
        ),
        const [TextChange(0, 'abcd', 0, 'ABCD'), TextChange(10, 'x', 10, 'y')],
      );
    });

    test('a change after one with another length keeps its place', () {
      expect(
        compressConsecutiveTextChanges(
          const [TextChange(0, 'ab', 0, 'ABC')],
          const [TextChange(5, 'x', 5, 'yz')],
        ),
        const [TextChange(0, 'ab', 0, 'ABC'), TextChange(4, 'x', 5, 'yz')],
      );
    });

    test('a change within a new text keeps the text around it', () {
      expect(
        compressConsecutiveTextChanges(
          const [TextChange(0, '', 0, 'abcd')],
          const [TextChange(1, 'bc', 1, 'X'), TextChange(6, 'q', 5, 'r')],
        ),
        const [TextChange(0, '', 0, 'aXd'), TextChange(2, 'q', 5, 'r')],
      );
    });
  });

  group('TextChange, not in upstream:', () {
    test('several changes are written one after the other', () {
      const changes = [
        TextChange(1, 'a\nb', 2, '😀'),
        TextChange(0xfffffffe, '', 7, 'x'),
      ];
      // A part of a buffer that does not start at an even byte
      final buff = Uint8List.sublistView(Uint8List(100), 3);
      var offset = 1;
      for (final change in changes) {
        final start = offset;
        offset = change.write(buff, offset);
        expect(offset - start, change.writeSize);
      }
      final first = TextChange.read(buff, 1);
      final second = TextChange.read(buff, first.end);
      expect([first.change, second.change], changes);
      expect(second.end, offset);
    });

    test('is a value', () {
      const change = TextChange(1, 'a', 2, 'b');
      expect(change.hashCode, TextChange(1, 'ab'[0], 2, 'b').hashCode);
      expect(change, TextChange(1, 'ab'[0], 2, 'b'));
      for (final other in const [
        TextChange(0, 'a', 2, 'b'),
        TextChange(1, 'c', 2, 'b'),
        TextChange(1, 'a', 0, 'b'),
        TextChange(1, 'a', 2, 'c'),
      ]) {
        expect(change, isNot(other));
        expect(change.hashCode, isNot(other.hashCode));
      }
    });

    test('without earlier changes the new ones are returned', () {
      const changes = [TextChange(1, '', 1, 'b')];
      expect(compressConsecutiveTextChanges(null, changes), same(changes));
      expect(compressConsecutiveTextChanges([], changes), same(changes));
    });
  });
}
