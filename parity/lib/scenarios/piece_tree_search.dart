import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_base.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:donaco/src/editor/common/model/text_model_search.dart';

import '../scenario.dart';

/// Covers `findMatchesLineByLine` of `pieceTreeBase.ts` in texts with many
/// lines, which the port searches in parts.
class PieceTreeSearchScenario extends Scenario {
  const PieceTreeSearchScenario();

  static const _words = [
    ...['foo', 'Foo', 'food', 'afoo', 'a.b', 'a b', 'ſ', 'S', 's', 'x', 'fo'],
    ...['o', ' ', '.', '😀', '\ud83d', '\ude00', 'é', 'É', '-foo', 'foofoo'],
  ];

  static const _texts = [
    ...[
      'foo',
      'foo',
      'foo',
      'FOO',
      'o',
      'a.b',
      'a b',
      's',
      'é',
      '😀',
      'foofoo',
    ],
    ...['\ud83d', '\ude00', 'o\r', '\rf', '.', r'\', 'not there'],
  ];

  static const _expressions = [
    ...['fo+', r'foo$', '^foo', r'\bfoo', '(?<=a)foo', 'foo(?=d)', '[^f]o'],
    ...['(f)(o)', 'foo|x', 'o*', '.', r'\.'],
  ];

  @override
  String get name => 'pieceTreeSearch';

  @override
  Object? generate(Rng rng) {
    // How many lines there are for one with words
    final distance = const [1, 8, 60][rng.below(3)];
    final ending = const ['\n', '\n', '\r\n', '\r'][rng.below(4)];
    String line() => rng.below(distance) == 0
        ? [
            for (var i = 1 + rng.below(4); i > 0; i--)
              _words[rng.below(_words.length)],
          ].join()
        : const ['', 'y', 'yy yy'][rng.below(3)];
    final isRegex = rng.below(5) == 0;
    final source = isRegex ? _expressions : _texts;
    return {
      'chunks': [
        for (var i = 1 + rng.below(3); i > 0; i--)
          [
            for (var i = rng.below(120); i > 0; i--) line() + ending,
            _words[rng.below(_words.length)],
          ].join(),
      ],
      'normalize': rng.below(4) != 0,
      // Where to insert the text, or where to delete if it is empty
      'edits': [
        for (var i = rng.below(8); i > 0; i--)
          [
            rng.below(1000000),
            rng.below(3) == 0
                ? ''
                : [
                    for (var i = rng.below(4); i >= 0; i--)
                      rng.below(2) == 0 ? ending : line(),
                    _words[rng.below(_words.length)],
                  ].join(),
          ],
      ],
      'search': source[rng.below(source.length)],
      'isRegex': isRegex,
      'matchCase': rng.below(2) == 0,
      'wholeWord': rng.below(3) == 0,
      'capture': rng.below(2) == 0,
      // From where to where, and how many matches at most
      'searches': [
        for (var i = 0; i < 4; i++)
          [
            i == 0 ? 0 : rng.below(1000000),
            i == 0 ? -1 : rng.below(1000000),
            rng.below(2) == 0 ? 1 + rng.below(3) : 1000,
          ],
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    bool flag(String key) => input[key]! as bool;

    final tree = treeOf(input);
    final searchData = SearchParams(
      input['search']! as String,
      isRegex: flag('isRegex'),
      matchCase: flag('matchCase'),
      wordSeparators: flag('wholeWord') ? kUsualWordSeparators : null,
    ).parseSearchRequest()!;
    return [
      tree.length,
      for (final search in input['searches']! as List<Object?>)
        _find(tree, search! as List, searchData, flag('capture')),
    ];
  }

  /// The text of [input] after its edits.
  static PieceTreeBase treeOf(Map<String, Object?> input) {
    final builder = PieceTreeTextBufferBuilder();
    for (final chunk in input['chunks']! as List<Object?>) {
      builder.acceptChunk(chunk! as String);
    }
    final buffer = builder
        .finish(normalizeEol: input['normalize']! as bool)
        .create(.lf);
    // ignore: invalid_use_of_visible_for_testing_member
    final tree = buffer.pieceTree;
    for (final edit in input['edits']! as List<Object?>) {
      final [place as int, text as String] = edit! as List;
      final offset = place % (tree.length + 1);
      if (text.isEmpty) {
        tree.delete(offset, (tree.length - offset).clamp(0, 5));
      } else {
        tree.insert(offset, text);
      }
    }
    return tree;
  }

  static Range rangeOf(PieceTreeBase tree, List<Object?> search) {
    final [first as int, second as int, _] = search;
    Position at(int place) => tree.getPositionAt(
      place == -1 ? tree.length : place % (tree.length + 1),
    );
    return Range.fromPositions(at(first), at(second));
  }

  /// Both sides may throw when a `\r\n` was taken apart, see
  /// `port/notes/model.md`.
  static Object _find(
    PieceTreeBase tree,
    List<Object?> search,
    SearchData searchData,
    bool captureMatches,
  ) {
    try {
      return [
        for (final match in tree.findMatchesLineByLine(
          rangeOf(tree, search),
          searchData,
          captureMatches: captureMatches,
          limitResultCount: search[2]! as int,
        ))
          ['${match.range}', match.matches],
      ];
    } on Object {
      return 'throws';
    }
  }
}
