import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_base.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';

import '../scenario.dart';

/// Covers `pieceTreeBase.ts`, `rbTreeBase.ts`, `pieceTreeTextBufferBuilder.ts`
/// and `Searcher` of `textModelSearch.ts`.
class PieceTreeScenario extends Scenario {
  const PieceTreeScenario();

  static const _parts = [
    ...['a', 'b', 'ab', 'A', ' ', '_', 'a.b', '\r', '\n', '\r\n', '\r', '\n'],
    ...['\r\n', '😀', '\ud83d', '\ude00', '\u05d0', '\u2028', '\t', 'ſ'],
  ];

  /// With the text for a simple search and their flags.
  static const _patterns = [
    ('a', '', ''),
    ('ab', 'ab', 'u'),
    ('b', '', 'imu'),
    (r'\ba', '', 'iu'),
    (r'^a|b$', '', 'mu'),
    ('^a', '', ''),
    ('(?<=a)b', '', 'u'),
    ('(?<!a)b', '', ''),
    ('', '', 'u'),
    ('', '', ''),
    ('a*', '', 'u'),
    ('(a)|(b)', '', 'u'),
    ('[^a]', '', 'u'),
    (r'\W', '', ''),
    (r'\n', '', 'u'),
    ('.', '', 'iu'),
    ('(?<=a.b)a', '', 'su'),
    (r'(?<=(b|\n)a)[^]', '', ''),
    (r'(a|b)\1', '', 'iu'),
    ('b.+a', '', 's'),
  ];

  @override
  String get name => 'pieceTree';

  static String _text(Rng rng, int max) => [
    for (var i = rng.below(max + 1); i > 0; i--)
      _parts[rng.below(_parts.length)],
  ].join();

  @override
  Object? generate(Rng rng) {
    // Longer than a buffer, so that insertions and a new line ending split it
    final isLong = rng.below(1500) == 0;
    // The change buffer takes up to 65535 characters at once.
    final fillsBuffer = !isLong && rng.below(200) == 0;
    int repeat() => isLong ? 1 + rng.below(40000) : 1;
    return {
      'chunks': [
        for (var i = rng.below(5); i > 0; i--) [_text(rng, 6), repeat()],
      ],
      // In a chunk of its own, or before the first text
      'bom': rng.below(8) == 0 ? 1 + rng.below(2) : 0,
      'normalize': rng.below(2) == 0,
      'crlf': rng.below(2) == 0,
      'operations': [
        for (var i = rng.below(isLong ? 6 : 24); i > 0; i--)
          [
            rng.below(isLong ? 6 : 24),
            rng.below(1000000),
            1 + rng.below(rng.below(4) == 0 ? 20 : 3),
            _text(rng, 4),
            repeat(),
            fillsBuffer && rng.below(3) == 0 ? 65529 + rng.below(8) : 0,
          ],
      ],
      'pattern': rng.below(_patterns.length),
      'wholeWord': rng.below(3) == 0,
      'capture': rng.below(2) == 0,
      'limit': rng.below(3) == 0 ? rng.below(5) : 1000,
      'range': [rng.below(1000000), rng.below(1000000)],
    };
  }

  static String _repeated(Object? raw, Object? count) =>
      (raw! as String) * (count! as int);

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    int number(String key) => input[key]! as int;
    bool flag(String key) => input[key]! as bool;

    final builder = PieceTreeTextBufferBuilder();
    if (number('bom') == 1) {
      builder.acceptChunk('\ufeff');
    }
    for (final (i, chunk) in (input['chunks']! as List<Object?>).indexed) {
      final [text, count] = chunk! as List;
      builder.acceptChunk(
        '${number('bom') == 2 && i == 0 ? '\ufeff' : ''}'
        '${_repeated(text, count)}',
      );
    }
    final factory = builder.finish(normalizeEol: flag('normalize'));
    final buffer = factory.create(flag('crlf') ? .crlf : .lf);
    // ignore: invalid_use_of_visible_for_testing_member
    final tree = buffer.pieceTree;
    final results = <Object?>[
      buffer.bom,
      buffer.mightContainRtl,
      buffer.mightContainUnusualLineTerminators,
      !buffer.mightContainNonBasicAscii,
      factory.getFirstLineText(5),
      _describe(tree),
    ];

    ITextSnapshot? snapshot;
    for (final operation in input['operations']! as List<Object?>) {
      final [
        kind as int,
        place as int,
        length as int,
        text,
        count,
        pad as int,
      ] = operation! as List;
      final offset = place % (tree.length + 1);
      final value = 'x' * pad + _repeated(text, count);
      switch (kind) {
        case 0:
          tree.setEol(length.isEven ? '\n' : '\r\n');
          // Upstream reads the old pieces of the new buffers then.
          snapshot = null;
        case 1:
          snapshot = tree.createSnapshot('');
        case < 12:
          tree.insert(
            offset,
            value,
            eolNormalized:
                value.replaceAll(RegExp(r'\r\n|\r|\n'), tree.eol) == value,
          );
        default:
          tree.delete(offset, math.min(length, tree.length - offset));
      }
      // Fills the caches between the changes.
      results.add([
        tree.length,
        tree.lineCount,
        _short(tree.getLineContent(1 + place % tree.lineCount)),
        _nearestChunk(tree, place % (tree.length + 1)).length,
      ]);
    }

    results
      ..add(_describe(tree))
      ..add(snapshot == null ? null : _read(snapshot))
      ..add(_read(tree.createSnapshot('bom')))
      ..add([
        // Both sides throw for an empty piece and a tree without pieces.
        for (final suffix in [if (tree.length > 0) '', 'a'])
          tree.hasSameTextAs(_treeOf(tree.getLinesRawContent() + suffix)),
        if (tree.length > 0)
          tree.hasSameTextAs(
            _treeOf('b${tree.getLinesRawContent().substring(1)}'),
          ),
      ]);
    if (tree.length > 200) {
      return results;
    }

    final (pattern, simple, flags) = _patterns[number('pattern')];
    final searchData = SearchData(
      RegExp(
        pattern,
        caseSensitive: !flags.contains('i'),
        multiLine: flags.contains('m'),
        unicode: flags.contains('u'),
        dotAll: flags.contains('s'),
      ),
      flag('wholeWord')
          ? WordCharacterClassifier(kUsualWordSeparators, const [])
          : null,
      simple.isEmpty ? null : simple,
    );
    final [first, second] = [
      for (final place in input['range']! as List<Object?>)
        (place! as int) % (tree.length + 1),
    ]..sort();
    final range = Range.fromPositions(
      _validPositionAt(tree, first),
      _validPositionAt(tree, second),
    );
    return results..addAll([
      _findMatches(
        tree,
        range,
        searchData,
        captureMatches: flag('capture'),
        limitResultCount: number('limit'),
      ),
      '$range',
      tree.getValueInRange(range),
      tree.getValueInRange(range, '\n'),
      tree.getValueInRange(range, '\r\n'),
      [for (var i = 0; i <= tree.length + 2; i++) tree.getPositionAt(i)].join(),
      [for (var i = 0; i < tree.length; i++) tree.getCharCode(i)].join(' '),
      [for (var i = 0; i <= tree.length; i++) _nearestChunk(tree, i).length]
          .join(' '),
      tree.getLinesContent(),
      [
        for (var line = 1; line <= tree.lineCount; line++)
          [
            tree.getLineContent(line),
            tree.getLineRawContent(line),
            tree.getLineLength(line),
            tree.getOffsetAt(line, 1),
            tree.getOffsetAt(line, 3),
            if (tree.getLineLength(line) > 0) tree.getLineCharCode(line, 0),
          ],
      ],
    ]);
  }

  /// Not between `\r` and `\n`, which the text model does not allow. A search up
  /// to there may throw on both sides.
  static Position _validPositionAt(PieceTreeBase tree, int offset) {
    final Position(:lineNumber, :column) = tree.getPositionAt(offset);
    final maxColumn = tree.getLineContent(lineNumber).length + 1;
    return Position(lineNumber, math.min(column, maxColumn));
  }

  /// Both sides throw for an empty tree.
  static String _nearestChunk(PieceTreeBase tree, int offset) =>
      tree.length == 0 ? '' : tree.getNearestChunk(offset);

  /// Both sides may throw when a `\r\n` was taken apart and the search starts in
  /// the line after it, see `port/notes/model.md`.
  static Object _findMatches(
    PieceTreeBase tree,
    Range range,
    SearchData searchData, {
    required bool captureMatches,
    required int limitResultCount,
  }) {
    try {
      return [
        for (final match in tree.findMatchesLineByLine(
          range,
          searchData,
          captureMatches: captureMatches,
          limitResultCount: limitResultCount,
        ))
          ['${match.range}', match.matches],
      ];
    } on Object {
      return 'throws';
    }
  }

  static PieceTreeBase _treeOf(String text) {
    final builder = PieceTreeTextBufferBuilder()..acceptChunk(text);
    final buffer = builder.finish(normalizeEol: false).create(.lf);
    // ignore: invalid_use_of_visible_for_testing_member
    return buffer.pieceTree;
  }

  /// A long text as its length and a hash, so that the results stay small.
  static String _short(String text) {
    if (text.length <= 200) {
      return text;
    }
    var hash = 0;
    for (final unit in text.codeUnits) {
      hash = (hash * 31 + unit) & 0xffffff;
    }
    return '${text.length} $hash';
  }

  static String _read(ITextSnapshot snapshot) {
    final parts = <String>[];
    for (var part = snapshot.read(); part != null; part = snapshot.read()) {
      parts.add(part);
    }
    return parts.map(_short).join('|');
  }

  /// The tree with its shape.
  static List<Object?> _describe(PieceTreeBase tree) => [
    tree.eol,
    tree.length,
    tree.lineCount,
    [
      for (final node in tree.tree.nodes)
        [
          node.color.index,
          node.sizeLeft,
          node.lineFeedsLeft,
          node.piece.bufferIndex,
          node.piece.start.line,
          node.piece.start.column,
          node.piece.end.line,
          node.piece.end.column,
          node.piece.lineFeedCount,
          node.piece.length,
        ].join(' '),
    ],
    _short(tree.getLinesRawContent()),
  ];
}
