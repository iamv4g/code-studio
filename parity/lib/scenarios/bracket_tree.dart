import 'package:donaco/src/editor/common/core/misc/text_model_defaults.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/supports/language_brackets_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/before_edit_position_mapper.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/combine_text_edit_infos.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/concat23_trees.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/node_reader.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart';
import 'package:donaco/src/editor/common/model/mirror_text_model.dart';

import '../scenario.dart';

/// Lengths as `[lines, columns]`.
List<int> _length(Rng rng, {int lines = 3, int columns = 6}) => [
  rng.below(2) == 0 ? 0 : rng.below(lines),
  rng.below(columns),
];

Length _toLength(Object? value) => switch (value) {
  [final int lineCount, final int columnCount] => Length(
    lineCount,
    columnCount,
  ),
  _ => throw ArgumentError.value(value),
};

List<int> _show(Length length) => [length.lineCount, length.columnCount];

/// Covers `length.ts` and `smallImmutableSet.ts`.
class BracketLengthScenario extends Scenario {
  const BracketLengthScenario();

  @override
  String get name => 'bracketLength';

  @override
  Object? generate(Rng rng) {
    List<int> length() => rng.below(4) == 0
        ? [rng.below(1 << 25), rng.below(1 << 25)]
        : _length(rng);
    List<int> keys() => [
      for (var i = rng.below(6); i > 0; i--)
        rng.below(3) == 0 ? rng.below(130) : rng.below(34),
    ];
    return {
      'lengths': [length(), length(), length()],
      'text': [
        for (var i = rng.below(8); i > 0; i--)
          const ['a', 'bc', '\n', '\r', '\r\n', '{'][rng.below(6)],
      ].join(),
      'sets': [keys(), keys(), keys()],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final lengths = [
      for (final length in input['lengths']! as List<Object?>)
        _toLength(length),
    ];
    final [a, b, _] = lengths;
    final keys = [
      for (final keys in input['sets']! as List<Object?>)
        (keys as List<Object?>).cast<int>(),
    ];
    final sets = [
      for (final keys in keys)
        keys.fold(SmallImmutableSet.empty, (set, key) => set.add(key)),
    ];
    final provider = DenseKeyProvider<int>();
    List<bool> members(SmallImmutableSet set) => [
      for (var i = 0; i < 130; i += i > 66 ? 9 : 1) set.has(i),
    ];

    return [
      for (final length in lengths) ...[
        _show(length),
        length.isZero,
        '${length.toTextLength()}',
        '${length.toPosition()}',
        _show(Length.fromPosition(length.toPosition())),
      ],
      _show(a.add(b)),
      _show(a.lengthDiffNonNegative(b)),
      [
        a.isLessThan(b),
        a.isLessThanOrEqualTo(b),
        a.isGreaterThanOrEqualTo(b),
        a.compareTo(b).sign,
      ],
      _show(Length.max(a, b)),
      '${a.toRange(b)}',
      _show(Length.sum(lengths, (length) => length)),
      _show(
        Length.between(
          startLineCount: a.lineCount,
          startColumnCount: a.columnCount,
          endLineCount: a.add(b).lineCount,
          endColumnCount: a.add(b).columnCount,
        ),
      ),
      _show(Length.ofString(input['text']! as String)),
      sets.map(members).toList(),
      members(sets[0].merge(sets[1])),
      [
        sets[0].intersects(sets[1]),
        sets[0] == sets[1],
        sets[0].merge(sets[1]) == sets[1].merge(sets[0]),
        sets[0].merge(sets[1]) == sets[0],
        sets[0].merge(sets[1]).intersects(sets[2]),
      ],
      [for (final key in keys.expand((keys) => keys)) provider.getKey(key)],
      provider.values.toList(),
      provider.reverseLookupSet(sets[2]),
      [for (var i = 0; i < 4; i++) provider.reverseLookup(i)],
    ];
  }
}

/// Covers `beforeEditPositionMapper.ts` and `combineTextEditInfos.ts`.
class BracketEditsScenario extends Scenario {
  const BracketEditsScenario();

  @override
  String get name => 'bracketEdits';

  /// Edits as distances: from the end of the last edit, to its own end, and the
  /// new text.
  static List<Object?> _edits(Rng rng) => [
    for (var i = rng.below(5); i > 0; i--)
      [_length(rng), _length(rng), _length(rng)],
  ];

  static List<TextEditInfo> _toEdits(Object? edits) {
    var offset = Length.zero;
    return [
      for (final edit in edits! as List<Object?>)
        if (edit case [final distance, final length, final newLength])
          () {
            final start = offset.add(_toLength(distance));
            offset = start.add(_toLength(length));
            return TextEditInfo(start, offset, _toLength(newLength));
          }(),
    ];
  }

  @override
  Object? generate(Rng rng) => {
    'first': _edits(rng),
    'second': _edits(rng),
    'steps': [for (var i = rng.below(12); i > 0; i--) _length(rng, lines: 2)],
    'text': rng.below(2) == 0 ? 'a\nbc' : 'x',
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final first = _toEdits(input['first']);
    final second = _toEdits(input['second']);

    final mapper = BeforeEditPositionMapper(first);
    var offset = Length.zero;
    return [
      for (final step in input['steps']! as List<Object?>)
        () {
          offset = offset.add(_toLength(step));
          final distance = mapper.getDistanceToNextChange(offset);
          return [
            _show(mapper.getOffsetBeforeChange(offset)),
            distance == null ? null : _show(distance),
          ];
        }(),
      for (final edit in combineTextEditInfos(first, second)) '$edit',
      for (final edit in TextEditInfo.fromModelContentChanges([
        for (final edit in second.reversed)
          ModelContentChange(
            range: edit.startOffset.toRange(edit.endOffset),
            rangeOffset: 0,
            rangeLength: 0,
            text: input['text']! as String,
          ),
      ]))
        '$edit',
    ];
  }
}

/// Covers `ast.ts`, `concat23Trees.ts` and `nodeReader.ts`.
class BracketTreeScenario extends Scenario {
  const BracketTreeScenario();

  static const _lineCount = 40;

  @override
  String get name => 'bracketTree';

  /// `['text', length]`, `['invalid', id, length]`,
  /// `['pair', id, child, closed]`, `['list', kind, children]`.
  static Object _node(Rng rng, int depth, {bool lists = true}) {
    final kind = rng.below(depth == 0 ? 3 : (lists ? 8 : 5));
    return switch (kind) {
      0 || 1 => ['text', _length(rng, lines: 2)],
      2 => ['invalid', rng.below(40), _length(rng, lines: 2)],
      3 || 4 => [
        'pair',
        rng.below(40),
        rng.below(5) == 0 ? null : _node(rng, depth - 1),
        rng.below(5) != 0,
      ],
      _ => _list(rng, depth),
    };
  }

  /// Kinds 0 and 1 are one list, immutable or not, and 2 and 3 a (2,3) tree,
  /// immutable or not. Their children need one height. The others are
  /// concatenated, which gives them one.
  static Object _list(Rng rng, int depth) {
    final kind = rng.below(6);
    return [
      'list',
      kind,
      [
        for (var i = 1 + rng.below(9); i > 0; i--)
          _node(rng, depth - 1, lists: kind >= 4),
      ],
    ];
  }

  @override
  Object? generate(Rng rng) => {
    'trees': [for (var i = rng.below(6); i > 0; i--) _list(rng, 2)],
    'changes': [for (var i = rng.below(6); i > 0; i--) rng.below(5)],
    'offsets': [for (var i = rng.below(10); i > 0; i--) _length(rng, lines: 2)],
    'open': [for (var i = rng.below(4); i > 0; i--) rng.below(40)],
    'lines': [
      for (var i = 0; i < _lineCount; i++)
        const ['', '  ', '\tx', '    y', ' z', '      a'][rng.below(6)],
    ],
  };

  static final _brackets = LanguageBracketsConfiguration(
    'l0',
    const LanguageConfiguration(brackets: [(open: '{', close: '}')]),
  );

  static AstNode _build(Object? node) => switch (node) {
    ['text', final length] => TextAstNode(_toLength(length)),
    ['invalid', final int id, final length] => InvalidBracketAstNode(
      .empty.add(id),
      _toLength(length),
    ),
    ['pair', final int id, final child, final bool closed] => PairAstNode(
      BracketAstNode(
        const Length(0, 1),
        _brackets.getOpeningBracketInfo('{')!,
        .empty.add(id),
      ),
      child == null ? null : _build(child),
      closed
          ? BracketAstNode(
              const Length(0, 1),
              _brackets.getClosingBracketInfo('}')!,
              .empty.add(id),
            )
          : null,
    ),
    ['list', final int kind, final List<Object?> children] => () {
      final nodes = children.map(_build).toList();
      return switch (kind) {
        0 || 1 => ListAstNode(nodes, immutable: kind == 0),
        2 ||
        3 => concat23TreesOfSameHeight(nodes, createImmutableLists: kind == 2)!,
        _ => concat23Trees(nodes)!,
      };
    }(),
    _ => throw ArgumentError.value(node),
  };

  static const _ids = [0, 1, 2, 3, 5, 8, 13, 21, 31, 32, 33, 39];

  static Object? _describe(AstNode? node) => node == null
      ? null
      : [
          switch (node) {
            TextAstNode() => 0,
            BracketAstNode(:final text) => text,
            PairAstNode() => 2,
            InvalidBracketAstNode() => 3,
            ListAstNode() => 4,
          },
          node.listHeight,
          node.childrenLength,
          _show(node.length),
          [
            for (final id in _ids)
              if (node.missingOpeningBracketIds.has(id)) id,
          ],
          node.children.map(_describe).toList(),
        ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final trees = input['trees']! as List<Object?>;
    final open = (input['open']! as List<Object?>).cast<int>().fold(
      SmallImmutableSet.empty,
      (set, key) => set.add(key),
    );
    final model = _TextModel((input['lines']! as List<Object?>).cast());

    AstNode? concat() => concat23Trees(trees.map(_build).toList());
    final tree = concat();
    if (tree == null) {
      return null;
    }
    final described = _describe(tree);

    final reader = NodeReader(tree);
    var offset = Length.zero;
    final read = [
      for (final (i, step) in (input['offsets']! as List<Object?>).indexed)
        () {
          offset = offset.add(_toLength(step));
          return _describe(
            reader.readLongestNodeAt(
              offset,
              (node) => i.isEven || node.childrenLength < 3,
            ),
          );
        }(),
    ];

    final changed = switch (tree.deepClone()) {
      final ListAstNode list => () {
        final result = <Object?>[];
        for (final change in input['changes']! as List<Object?>) {
          final full = list.childrenLength == 3;
          switch (change) {
            case 0 when !full:
              list.appendChildOfSameHeight(TextAstNode(const Length(1, 2)));
            case 1 when !full:
              list.prependChildOfSameHeight(TextAstNode(const Length(0, 2)));
            case 2 when full:
              result.add(_describe(list.unappendChild()));
            case 3 when full:
              result.add(_describe(list.unprependChild()));
            case 4:
              result
                ..add(_describe(list.makeFirstElementMutable()))
                ..add(_describe(list.makeLastElementMutable()));
          }
          result.add(_describe(list));
        }
        return result;
      }(),
      _ => null,
    };

    return [
      described,
      _describe(tree.flattenLists()),
      tree.canBeReused(open),
      [for (final child in tree.children) child.canBeReused(open)],
      tree.computeMinIndentation(.zero, model),
      concat()!.computeMinIndentation(const Length(1, 1), model),
      // Lists that keep their indentation from another place
      () {
        final nodes = trees.map(_build).toList();
        final before = [
          for (final node in nodes)
            node.computeMinIndentation(const Length(1, 1), model),
        ];
        final tree = concat23Trees(nodes)!;
        return [before, tree.computeMinIndentation(.zero, model)];
      }(),
      read,
      changed,
      // The clone does not change the tree.
      _describe(tree)?.toString() == described?.toString(),
      _describe(
        concat23TreesOfSameHeight([
          for (var i = 0; i < trees.length; i++) TextAstNode(Length(0, i)),
        ], createImmutableLists: true),
      ),
    ];
  }
}

/// A text that repeats some lines without an end.
class _TextModel(final List<String> _lines) implements ITextModel {
  @override
  TextModelResolvedOptions get options => TextModelResolvedOptions(
    tabSize: 4,
    indentSize: .tabSize,
    insertSpaces: true,
    defaultEol: .lf,
    trimAutoWhitespace: true,
    bracketPairColorizationOptions:
        kEditorModelDefaults.bracketPairColorizationOptions,
  );

  @override
  String getLineContent(int lineNumber) =>
      _lines[(lineNumber - 1) % _lines.length];

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      getLineContent(lineNumber).indexOf(RegExp(r'\S')) + 1;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
