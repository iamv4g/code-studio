import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/editor/common/core/edits/array_edit.dart';
import 'package:donaco/src/editor/common/core/edits/edit.dart';
import 'package:donaco/src/editor/common/core/edits/length_edit.dart';
import 'package:donaco/src/editor/common/core/edits/string_edit.dart';
import 'package:donaco/src/editor/common/core/ranges/offset_range.dart';
import 'package:meta/meta.dart';
import 'package:test/test.dart';

void main() {
  group('Edits, not in upstream:', () {
    test('LengthEdit fills new items', () {
      final edit = LengthEdit([
        LengthReplacement.create(1, 3, 1),
        LengthReplacement.create(4, 4, 2),
      ]);
      expect(edit.applyArray([1, 2, 3, 4, 5], 0), [1, 0, 4, 0, 0, 5]);
      expect(edit.inverse().applyArray([1, 0, 4, 0, 0, 5], 9), [1, 9, 9, 4, 5]);
      expect('$edit', '[[1, +2) -> +1}, [4, +0) -> +2}]');
    });

    test('LengthEdit takes any edit', () {
      final range = OffsetRange(1, 2);
      final expected = LengthEdit.replace(range, 3);
      expect(LengthEdit.fromEdit(StringEdit.replace(range, 'abc')), expected);
      expect(
        LengthEdit.fromEdit(ArrayEdit.replace(range, [1, 2, 3])),
        expected,
      );
      expect(LengthEdit.fromEdit(expected), expected);
    });

    test('replacements with different annotations are not joined', () {
      Edit<AnnotationReplacement<String>> edit(String first, String second) =>
          Edit([
            AnnotationReplacement(OffsetRange(0, 1), 2, first),
            AnnotationReplacement(OffsetRange(1, 2), 3, second),
          ]);
      expect(edit('a', 'b').normalize(), edit('a', 'b'));
      expect(
        edit('a', 'a').normalize(),
        Edit.single(AnnotationReplacement(OffsetRange(0, 2), 5, 'a')),
      );
    });

    test('equal annotations are joined, also when they are not identical', () {
      final edit = Edit([
        for (var i = 0; i < 2; i++)
          AnnotationReplacement(OffsetRange(i, i + 1), 1, _Data([7].first)),
      ]);
      expect(
        edit.normalize(),
        Edit.single(
          AnnotationReplacement(OffsetRange(0, 2), 2, const _Data(7)),
        ),
      );
    });

    test('equal edits have the same hash code', () {
      final range = OffsetRange(1, 2);
      void check(Object a, Object b, Object other) {
        expect(a, b);
        expect(a.hashCode, b.hashCode);
        expect(a, isNot(other));
        expect(a.hashCode, isNot(other.hashCode));
      }

      check(
        StringEdit.replace(range, 'a'),
        StringEdit.replace(range, 'a'),
        StringEdit.replace(range, 'b'),
      );
      check(
        ArrayEdit.replace(range, ['a']),
        ArrayEdit.replace(range, ['a']),
        ArrayEdit.replace(range, ['b']),
      );
      check(
        LengthEdit.replace(range, 1),
        LengthEdit.replace(range, 1),
        LengthEdit.replace(range, 2),
      );
      check(
        AnnotationReplacement(range, 1, 'a'),
        AnnotationReplacement(range, 1, 'a'),
        AnnotationReplacement(range, 1, 'b'),
      );
      check(
        AnnotatedStringReplacement(range, 'a', const _Data(1)),
        AnnotatedStringReplacement(range, 'a', const _Data(1)),
        AnnotatedStringReplacement(range, 'a', const _Data(2)),
      );
    });

    test('an edit starts at -1 at the earliest', () {
      expect(StringEdit.insert(-1, 'a').replacements, hasLength(1));
      expect(
        () => StringEdit.insert(-2, 'a'),
        throwsA(isA<BugIndicatingError>()),
      );
    });

    test('empty edits', () {
      expect(Edit<LengthReplacement>.empty().isEmpty, true);
      expect(ArrayEdit<int>.empty().apply([1]), [1]);
      expect(AnnotatedStringEdit<VoidEditData>.empty().apply('a'), 'a');
      expect(StringEdit.empty.joinedReplaceRange, isNull);
    });
  });
}

@immutable
class const _Data(final int value) implements IEditData<_Data> {
  @override
  _Data? join(_Data other) => null;

  @override
  bool operator ==(Object other) => other is _Data && value == other.value;

  @override
  int get hashCode => value.hashCode;
}
