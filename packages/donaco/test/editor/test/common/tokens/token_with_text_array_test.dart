import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/tokens/token_with_text_array.dart';
import 'package:test/test.dart';

import '../core/test_language_id_codec.dart';

void main() {
  List<(int, int, String, int)> render(TokenWithTextArray tokens) => tokens.map(
    (range, info) =>
        (range.start, range.endExclusive, info.text, info.metadata),
  );

  TokenWithTextArray create() =>
      (TokenWithTextArrayBuilder()
            ..add('ab', const TokenMetadata(1))
            ..add('cde', const TokenMetadata(2))
            ..add('f', const TokenMetadata(3)))
          .build();

  test('from and to the tokens of a line', () {
    expect(render(create()), [
      (0, 2, 'ab', 1),
      (2, 5, 'cde', 2),
      (5, 6, 'f', 3),
    ]);

    final line = create().toLineTokens(TestLanguageIdCodec());
    expect(line.lineContent, 'abcdef');
    expect(
      [for (var i = 0; i < line.count; i++) line.getEndOffset(i)],
      [2, 5, 6],
    );
    expect(render(TokenWithTextArray.fromLineTokens(line)), render(create()));
  });

  test('slice', () {
    TokenWithTextArray slice(int start, int end) =>
        create().slice(OffsetRange(start, end));
    expect(render(slice(0, 6)), render(create()));
    expect(render(slice(1, 4)), [(0, 1, 'b', 1), (1, 3, 'cd', 2)]);
    expect(render(slice(3, 4)), [(0, 1, 'd', 2)]);
    expect(render(slice(2, 5)), [(0, 3, 'cde', 2)]);
    expect(render(slice(5, 9)), [(0, 1, 'f', 3)]);
    expect(render(slice(2, 2)), isEmpty);
  });

  test('append', () {
    expect(render(create().slice(OffsetRange(4, 6)).append(create())), [
      (0, 1, 'e', 2),
      (1, 2, 'f', 3),
      (2, 4, 'ab', 1),
      (4, 7, 'cde', 2),
      (7, 8, 'f', 3),
    ]);
  });
}
