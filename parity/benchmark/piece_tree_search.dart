import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:donaco/src/editor/common/model/text_model_search.dart';

import 'measure.dart';

/// The same work as in `piece_tree_search.ts`, on texts in one piece and in
/// many.
void main() {
  for (final lines in [100, 10000, 100000]) {
    _measureText(lines, 'one piece', edits: 0);
    _measureText(lines, 'many pieces', edits: 1000);
  }
}

void _measureText(int lines, String pieces, {required int edits}) {
  final text = [
    for (var i = 0; i < lines; i++)
      '${' ' * (i % 5 * 2)}const value$i = compute(${i * 7919 % 10007}, "text");',
  ].join('\n');
  final buffer = (PieceTreeTextBufferBuilder()..acceptChunk(text))
      .finish()
      .create(.lf);
  // ignore: invalid_use_of_visible_for_testing_member
  final tree = buffer.pieceTree;
  var random = 1;
  int below(int max) => (random = random * 48271 % 2147483647) % max;
  for (var i = 0; i < edits; i++) {
    tree.insert(tree.getOffsetAt(1 + below(lines), 3), 'abcde');
  }

  const count = 100;
  final end = tree.getPositionAt(tree.length);
  final ranges = [
    for (var i = 0; i < count; i++)
      Range.fromPositions(Position(1 + below(lines), 2), end),
  ];
  final all = Range.fromPositions(const Position(1, 1), end);
  var sum = 0;

  void find(Range range, SearchData searchData, int limit) {
    for (final match in tree.findMatchesLineByLine(
      range,
      searchData,
      captureMatches: false,
      limitResultCount: limit,
    )) {
      sum =
          (sum + match.range.startLineNumber + match.range.endColumn) % 1000003;
    }
  }

  SearchData dataFor(
    String search, {
    bool isRegex = false,
    bool matchCase = true,
    bool wholeWord = false,
  }) => SearchParams(
    search,
    isRegex: isRegex,
    matchCase: matchCase,
    wordSeparators: wholeWord ? kUsualWordSeparators : null,
  ).parseSearchRequest()!;

  for (final (name, searchData) in [
    ('a text', dataFor('compute(')),
    ('a text without its case', dataFor('COMPUTE(', matchCase: false)),
    ('a whole word', dataFor('compute', wholeWord: true)),
    ('an expression', dataFor(r'compute\(\d', isRegex: true)),
  ]) {
    measure('$lines lines, $pieces: next match of $name', count, (_) {
      for (final range in ranges) {
        find(range, searchData, 1);
      }
    });
  }
  final fromLine2 = Range.fromPositions(const Position(2, 1), end);
  for (final (name, search, range) in [
    ('a text', 'compute(', all),
    ('a rare text', 'value77 ', all),
    ('a text that is not there', 'nowhere', all),
    ('a text from line 2', 'compute(', fromLine2),
    ('a text that is not there from line 2', 'nowhere', fromLine2),
  ]) {
    final searchData = dataFor(search);
    measure(
      '$lines lines, $pieces: all matches of $name, for each line',
      lines,
      (_) {
        find(range, searchData, 1 << 30);
      },
    );
  }

  sum = 0;
  for (final range in ranges) {
    find(range, dataFor('compute', wholeWord: true), 3);
  }
  find(all, dataFor('COMPUTE(', matchCase: false), 1 << 30);
  check('$lines lines, $pieces', '$sum ${tree.length}');
}
