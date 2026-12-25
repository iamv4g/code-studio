import 'package:donaco/src/editor/common/view_layout/line_part.dart';
import 'package:test/test.dart';

void main() {
  test('a part tells what its flags say', () {
    LinePart part(LinePartMetadata metadata) =>
        LinePart(3, 'a', metadata, containsRtl: false);

    expect(part(.none).isWhitespace, isFalse);
    expect(part(.none).isPseudoAfter, isFalse);
    expect(part(.whitespace).isWhitespace, isTrue);
    expect(part(.whitespace).isPseudoAfter, isFalse);
    expect(part(.pseudoAfter).isPseudoAfter, isTrue);
    expect(part(.pseudoBefore).isPseudoAfter, isFalse);
    final both = part(LinePartMetadata.whitespace | .pseudoAfter);
    expect((both.isWhitespace, both.isPseudoAfter), (true, true));
  });

  test('the flags have the numbers of upstream', () {
    const List<LinePartMetadata> flags = [
      .none, .whitespace, .pseudoBefore, .pseudoAfter, //
    ];
    expect([for (final flag in flags) flag.value], [0, 1, 2, 4]);
  });
}
