// Upstream: src/vs/editor/test/common/model/annotations.test.ts
import 'package:donaco/src/editor/common/core/edits/string_edit.dart';
import 'package:donaco/src/editor/common/core/ranges/offset_range.dart';
import 'package:donaco/src/editor/common/model/tokens/annotations.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

// ============================================================================
// Visual Annotation Test Infrastructure
// ============================================================================
// This infrastructure allows representing annotations visually using brackets:
// - '[id:text]' marks an annotation with the given id covering 'text'
// - Plain text represents unannotated content
//
// Example: "Lorem [1:ipsum] dolor [2:sit] amet" represents:
//   - annotation "1" at offset 6-11 (content "ipsum")
//   - annotation "2" at offset 18-21 (content "sit")
//
// For updates:
// - '[id:text]' sets an annotation
// - '<id:text>' deletes an annotation in that range
// ============================================================================

final _visualAnnotation = RegExp(r'\[([^:]*):([^\]]*)\]|<([^:]*):([^>]*)>|[^]');

/// Parses a visual string, where:
/// - '[id:text]' represents an annotation to set
/// - '<id:text>' represents an annotation to delete (range is tracked but
///   annotation is null)
({List<Annotation<String?>> updates, String baseString}) parseVisualUpdate(
  String visual,
) {
  final updates = <Annotation<String?>>[];
  var baseString = '';
  for (final match in _visualAnnotation.allMatches(visual)) {
    final text = match[2] ?? match[4];
    if (text == null) {
      baseString += match[0]!;
      continue;
    }
    updates.add(
      Annotation(
        OffsetRange.ofStartAndLength(baseString.length, text.length),
        match[1],
      ),
    );
    baseString += text;
  }
  return (updates: updates, baseString: baseString);
}

/// Parses a visual string representation into annotations.
/// The visual string uses '[id:text]' to mark annotation boundaries.
/// The id becomes the annotation value, and text is the annotated content.
({List<Annotation<String>> annotations, String baseString})
parseVisualAnnotations(String visual) {
  final (:updates, :baseString) = parseVisualUpdate(visual);
  return (
    annotations: [
      for (final Annotation(:range, :annotation) in updates)
        Annotation(range, annotation!),
    ],
    baseString: baseString,
  );
}

/// Represents an AnnotatedString with its base string for visual testing.
class VisualAnnotatedString(
  final IAnnotatedString<String> annotatedString,
  var String baseString,
) {
  /// Creates a VisualAnnotatedString from a visual representation.
  factory fromVisual(String visual) {
    final (:annotations, :baseString) = parseVisualAnnotations(visual);
    return VisualAnnotatedString(AnnotatedString(annotations), baseString);
  }

  void setAnnotations(AnnotationsUpdate<String> update) =>
      annotatedString.setAnnotations(update);

  void applyEdit(StringEdit edit) {
    annotatedString.applyEdit(edit);
    baseString = edit.apply(baseString);
  }

  List<Annotation<String>> getAnnotationsIntersecting(OffsetRange range) =>
      annotatedString.getAnnotationsIntersecting(range);

  List<Annotation<String>> getAllAnnotations() =>
      annotatedString.getAllAnnotations();

  VisualAnnotatedString clone() =>
      VisualAnnotatedString(annotatedString.clone(), baseString);

  /// Converts it to a visual string representation.
  /// Uses '[id:text]' to mark annotation boundaries.
  String toVisual() {
    final result = StringBuffer();
    var pos = 0;
    for (final Annotation(:range, :annotation) in getAllAnnotations()) {
      result
        ..write(baseString.substring(pos, range.start))
        ..write('[$annotation:${range.substring(baseString)}]');
      pos = range.endExclusive;
    }
    result.write(baseString.substring(pos));
    return result.toString();
  }
}

/// Creates an AnnotationsUpdate from visual representations.
AnnotationsUpdate<String> updateFromVisual(List<String> visuals) =>
    AnnotationsUpdate([
      for (final visual in visuals) ...parseVisualUpdate(visual).updates,
    ]);

StringEdit editDelete(int start, int end) =>
    StringEdit.replace(OffsetRange(start, end), '');

StringEdit editInsert(int pos, String text) => StringEdit.insert(pos, text);

StringEdit editReplace(int start, int end, String text) =>
    StringEdit.replace(OffsetRange(start, end), text);

/// Asserts that a VisualAnnotatedString matches the expected visual
/// representation.
/// Only compares annotations, not the base string (since setAnnotations doesn't
/// change the base string).
void assertVisual(VisualAnnotatedString vas, String expectedVisual) => expect(
  vas.getAllAnnotations(),
  parseVisualAnnotations(expectedVisual).annotations,
  reason: 'Expected: $expectedVisual, actual: ${vas.toVisual()}',
);

/// Helper to visualize the effect of an edit on annotations.
/// Returns both before and after states as visual strings.
({String before, String after}) visualizeEdit(
  String beforeAnnotations,
  StringEdit edit,
) {
  final vas = VisualAnnotatedString.fromVisual(beforeAnnotations);
  final before = vas.toVisual();

  vas.applyEdit(edit);

  return (before: before, after: vas.toVisual());
}

void main() {
  test('an annotation equals one of the same content with another type', () {
    final range = OffsetRange(0, 1);
    final annotation = Annotation<int>(range, 1);
    final nullable = Annotation<int?>(range, 1);
    expect(annotation == nullable, isTrue);
    expect(nullable == annotation, isTrue);
    expect(annotation.hashCode, nullable.hashCode);
    expect(annotation == Annotation<int?>(range, null), isFalse);
  });

  group('Annotations Suite', () {
    ensureNoDisposablesAreLeakedInTestSuite();
    test('setAnnotations 1', () {
      final vas = VisualAnnotatedString.fromVisual(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet]',
      );
      vas.setAnnotations(updateFromVisual(['[4:Lorem i]']));
      assertVisual(vas, '[4:Lorem i]psum [2:dolor] sit [3:amet]');
      vas.setAnnotations(updateFromVisual(['Lorem ip[5:s]']));
      assertVisual(vas, '[4:Lorem i]p[5:s]um [2:dolor] sit [3:amet]');
    });

    test('setAnnotations 2', () {
      final vas = VisualAnnotatedString.fromVisual(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet]',
      );
      vas.setAnnotations(updateFromVisual(['L<_:orem ipsum d>', '[4:Lorem ]']));
      assertVisual(vas, '[4:Lorem ]ipsum dolor sit [3:amet]');
      vas.setAnnotations(
        updateFromVisual(['Lorem <_:ipsum dolor sit amet>', '[5:Lor]']),
      );
      assertVisual(vas, '[5:Lor]em ipsum dolor sit amet');
      vas.setAnnotations(updateFromVisual(['L[6:or]']));
      assertVisual(vas, 'L[6:or]em ipsum dolor sit amet');
    });

    test('setAnnotations 3', () {
      final vas = VisualAnnotatedString.fromVisual(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet]',
      );
      vas.setAnnotations(updateFromVisual(['Lore[4:m ipsum dolor ]']));
      assertVisual(vas, 'Lore[4:m ipsum dolor ]sit [3:amet]');
      vas.setAnnotations(updateFromVisual(['Lorem ipsum dolor sit [5:a]']));
      assertVisual(vas, 'Lore[4:m ipsum dolor ]sit [5:a]met');
    });

    test('setAnnotations 4', () {
      // 54 chars before 'i': "Lorem ipsum dolor sit amet, consectetur adipiscing el"
      final vas = VisualAnnotatedString.fromVisual(
        'Lorem ipsum dolor sit amet, consectetur adipiscing el[:it]',
      );
      vas.setAnnotations(
        updateFromVisual([
          'Lorem ipsum dolor sit amet, consectetur adipiscing el<_:i>t',
        ]),
      );
      assertVisual(
        vas,
        'Lorem ipsum dolor sit amet, consectetur adipiscing elit',
      );
    });

    test('getAnnotationsIntersecting 1', () {
      final vas = VisualAnnotatedString.fromVisual(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet]',
      );
      final result1 = vas.getAnnotationsIntersecting(OffsetRange(0, 13));
      expect(result1, hasLength(2));
      expect(result1.map((a) => a.annotation), ['1', '2']);
      final result2 = vas.getAnnotationsIntersecting(OffsetRange(0, 22));
      expect(result2, hasLength(3));
      expect(result2.map((a) => a.annotation), ['1', '2', '3']);
    });

    test('getAnnotationsIntersecting 2', () {
      final vas = VisualAnnotatedString.fromVisual('[1:Lorem] [2:i]p[3:s]');

      final result1 = vas.getAnnotationsIntersecting(OffsetRange(5, 7));
      expect(result1, hasLength(1));
      expect(result1.map((a) => a.annotation), ['2']);
      final result2 = vas.getAnnotationsIntersecting(OffsetRange(5, 9));
      expect(result2, hasLength(2));
      expect(result2.map((a) => a.annotation), ['2', '3']);
    });

    test('getAnnotationsIntersecting 3', () {
      final vas = VisualAnnotatedString.fromVisual('[1:Lorem] ipsum [2:dolor]');
      final result1 = vas.getAnnotationsIntersecting(OffsetRange(4, 13));
      expect(result1, hasLength(2));
      expect(result1.map((a) => a.annotation), ['1', '2']);
      vas.setAnnotations(updateFromVisual(['[3:Lore]m[4: ipsu]']));
      assertVisual(vas, '[3:Lore]m[4: ipsu]m [2:dolor]');
      final result2 = vas.getAnnotationsIntersecting(OffsetRange(7, 13));
      expect(result2, hasLength(2));
      expect(result2.map((a) => a.annotation), ['4', '2']);
    });

    test('getAnnotationsIntersecting 4', () {
      final vas = VisualAnnotatedString.fromVisual('[1:Lorem ipsum] sit');
      vas.setAnnotations(updateFromVisual(['Lorem ipsum [2:sit]']));
      final result = vas.getAnnotationsIntersecting(OffsetRange(2, 8));
      expect(result, hasLength(1));
      expect(result.map((a) => a.annotation), ['1']);
    });

    test('getAnnotationsIntersecting 5', () {
      final vas = VisualAnnotatedString.fromVisual(
        '[1:Lorem ipsum] [2:dol] [3:or]',
      );
      final result = vas.getAnnotationsIntersecting(OffsetRange(1, 16));
      expect(result, hasLength(3));
      expect(result.map((a) => a.annotation), ['1', '2', '3']);
    });

    test('getAnnotationsIntersecting 6', () {
      final vas = VisualAnnotatedString.fromVisual('[1:Lorem ][2:ip][3:sum]');
      final result = vas.getAnnotationsIntersecting(OffsetRange(6, 6));
      expect(result, hasLength(1));
      expect(result.map((a) => a.annotation), ['2']);
    });

    test('applyEdit 1 - deletion within annotation', () {
      final result = visualizeEdit(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet]',
        editDelete(0, 3),
      );
      expect(result.after, '[1:em] ipsum [2:dolor] sit [3:amet]');
    });

    test('applyEdit 2 - deletion and insertion within annotation', () {
      final result = visualizeEdit(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet]',
        editReplace(1, 3, 'XXXXX'),
      );
      expect(result.after, '[1:LXXXXXem] ipsum [2:dolor] sit [3:amet]');
    });

    test('applyEdit 3 - deletion across several annotations', () {
      final result = visualizeEdit(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet]',
        editReplace(4, 22, 'XXXXX'),
      );
      expect(result.after, '[1:LoreXXXXX][3:amet]');
    });

    test('applyEdit 4 - deletion between annotations', () {
      final result = visualizeEdit(
        '[1:Lorem ip]sum and [2:dolor] sit [3:amet]',
        editDelete(10, 12),
      );
      expect(result.after, '[1:Lorem ip]suand [2:dolor] sit [3:amet]');
    });

    test('applyEdit 5 - deletion that covers annotation', () {
      final result = visualizeEdit(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet]',
        editDelete(0, 5),
      );
      expect(result.after, ' ipsum [2:dolor] sit [3:amet]');
    });

    test('applyEdit 6 - several edits', () {
      final vas = VisualAnnotatedString.fromVisual(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet]',
      );
      final edit = StringEdit.composeAll([
        StringEdit.replace(OffsetRange(0, 6), ''),
        StringEdit.replace(OffsetRange(6, 12), ''),
        StringEdit.replace(OffsetRange(12, 17), ''),
      ]);
      vas.applyEdit(edit);
      assertVisual(vas, 'ipsum sit [3:am]');
    });

    test('applyEdit 7 - several edits', () {
      final vas = VisualAnnotatedString.fromVisual(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet]',
      );
      final edit1 = StringEdit.replace(OffsetRange(0, 3), 'XXXX');
      final edit2 = StringEdit.replace(OffsetRange(0, 2), '');
      vas.applyEdit(edit1.compose(edit2));
      assertVisual(vas, '[1:XXem] ipsum [2:dolor] sit [3:amet]');
    });

    test('applyEdit 9 - insertion at end of annotation', () {
      final result = visualizeEdit(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet]',
        editInsert(17, 'XXX'),
      );
      expect(result.after, '[1:Lorem] ipsum [2:dolor]XXX sit [3:amet]');
    });

    test('applyEdit 10 - insertion in middle of annotation', () {
      final result = visualizeEdit(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet]',
        editInsert(14, 'XXX'),
      );
      expect(result.after, '[1:Lorem] ipsum [2:doXXXlor] sit [3:amet]');
    });

    test('applyEdit 11 - replacement consuming annotation', () {
      final result = visualizeEdit(
        '[1:L]o[2:rem] [3:i]',
        editReplace(1, 6, 'X'),
      );
      expect(result.after, '[1:L]X[3:i]');
    });

    test('applyEdit 12 - multiple disjoint edits', () {
      final vas = VisualAnnotatedString.fromVisual(
        '[1:Lorem] ipsum [2:dolor] sit [3:amet!] [4:done]',
      );

      final edit = StringEdit.composeAll([
        StringEdit.insert(0, 'X'),
        StringEdit.delete(OffsetRange(12, 13)),
        StringEdit.replace(OffsetRange(21, 22), 'YY'),
        StringEdit.replace(OffsetRange(28, 32), 'Z'),
      ]);
      vas.applyEdit(edit);
      assertVisual(vas, 'X[1:Lorem] ipsum[2:dolor] sitYY[3:amet!]Z[4:e]');
    });

    test('applyEdit 13 - edit on the left border', () {
      final result = visualizeEdit(
        'lorem ipsum dolor[1: ]',
        editInsert(17, 'X'),
      );
      expect(result.after, 'lorem ipsum dolorX[1: ]');
    });

    test('rebase', () {
      final a = VisualAnnotatedString(
        AnnotatedString([Annotation(OffsetRange(2, 5), '1')]),
        'sitamet',
      );
      final b = a.clone();
      final update = AnnotationsUpdate([Annotation(OffsetRange(4, 5), '2')]);

      b.setAnnotations(update);
      final edit = StringEdit.replace(OffsetRange(1, 6), 'XXX');

      a.applyEdit(edit);
      b.applyEdit(edit);

      update.rebase(edit);

      a.setAnnotations(update);
      expect(a.getAllAnnotations(), b.getAllAnnotations());
    });

    group('Dart only', () {
      test('applyEdit returns the annotations that became empty', () {
        final string = AnnotatedString([
          Annotation(OffsetRange(1, 3), 'a'),
          Annotation(OffsetRange(4, 6), 'b'),
          Annotation(OffsetRange(8, 9), 'c'),
        ]);
        final deleted = string.applyEdit(
          StringEdit([
            StringReplacement.insert(0, 'xy'),
            StringReplacement.delete(OffsetRange(4, 7)),
          ]),
        );
        expect(deleted, [Annotation(OffsetRange(6, 6), 'b')]);
        expect(string.getAllAnnotations(), [
          Annotation(OffsetRange(3, 5), 'a'),
          Annotation(OffsetRange(7, 8), 'c'),
        ]);
      });

      test('keeps its own list', () {
        final annotations = [Annotation(OffsetRange(1, 3), 'a')];
        final string = AnnotatedString(annotations);
        final copy = string.clone();
        string.setAnnotations(
          AnnotationsUpdate([Annotation(OffsetRange(0, 9), null)]),
        );
        string.getAllAnnotations().clear();
        copy.getAllAnnotations().clear();
        expect(string.getAllAnnotations(), isEmpty);
        expect(copy.getAllAnnotations(), annotations);
        expect(annotations, hasLength(1));
      });

      test('an empty annotation takes the one before it along', () {
        // As upstream, which counts from the end of the list when there is
        // none before it.
        final string = AnnotatedString([
          Annotation(OffsetRange(0, 1), 'a'),
          Annotation(OffsetRange(3, 3), 'b'),
          Annotation(OffsetRange(5, 6), 'c'),
        ]);
        expect(
          string
              .getAnnotationsIntersecting(OffsetRange(3, 4))
              .map((a) => a.annotation),
          ['a', 'b'],
        );
        string.setAnnotations(
          AnnotationsUpdate([Annotation(OffsetRange(0, 1), null)]),
        );
        expect(
          string
              .getAnnotationsIntersecting(OffsetRange(3, 4))
              .map((a) => a.annotation),
          ['b'],
        );
      });

      test('Annotation is a value', () {
        final annotation = Annotation(OffsetRange(1, 3), 'a');
        expect(annotation, Annotation(OffsetRange(1, 3), 'a'));
        expect(
          annotation.hashCode,
          Annotation(OffsetRange(1, 3), 'a').hashCode,
        );
        expect(annotation, isNot(Annotation(OffsetRange(1, 4), 'a')));
        expect(annotation, isNot(Annotation(OffsetRange(1, 3), 'b')));
        expect('$annotation', '[1, 3): a');
      });
    });
  });
}
