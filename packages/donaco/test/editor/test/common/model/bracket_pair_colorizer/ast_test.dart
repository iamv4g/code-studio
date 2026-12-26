import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/js_number.dart';
import 'package:donaco/src/editor/common/core/misc/text_model_defaults.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/supports/language_brackets_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart';
import 'package:test/test.dart';

void main() {
  final config = LanguageBracketsConfiguration(
    'test',
    const LanguageConfiguration(brackets: [(open: '{', close: '}')]),
  );
  final id0 = SmallImmutableSet.empty.add(0);
  final id1 = SmallImmutableSet.empty.add(1);

  BracketAstNode open() => BracketAstNode(
    const Length(0, 1),
    config.getOpeningBracketInfo('{')!,
    id0,
  );
  BracketAstNode close() => BracketAstNode(
    const Length(0, 1),
    config.getClosingBracketInfo('}')!,
    id0,
  );
  TextAstNode text([Length length = const Length(0, 2)]) => TextAstNode(length);
  InvalidBracketAstNode invalid([SmallImmutableSet? ids]) =>
      InvalidBracketAstNode(ids ?? id1, const Length(0, 1));

  group('PairAstNode', () {
    test('has the length and the missing brackets of its children', () {
      final child = invalid();
      final pair = PairAstNode(open(), child, close());
      expect(pair.length, const Length(0, 3));
      expect(pair.missingOpeningBracketIds, id1);
      expect(pair.listHeight, 0);
      expect(pair.childrenLength, 3);
      expect(pair.children, [pair.openingBracket, child, pair.closingBracket]);
      expect([for (var i = 0; i < 3; i++) pair.getChild(i)], pair.children);
      expect(() => pair.getChild(3), throwsRangeError);
      expect(() => pair.getChild(-1), throwsRangeError);
    });

    test('without a child and unclosed', () {
      final pair = PairAstNode(open(), null, null);
      expect(pair.length, const Length(0, 1));
      expect(pair.missingOpeningBracketIds, SmallImmutableSet.empty);
      expect(pair.childrenLength, 3);
      expect(pair.children, [pair.openingBracket]);
      expect([pair.getChild(1), pair.getChild(2)], [null, null]);
    });

    test('canBeReused', () {
      expect(PairAstNode(open(), null, null).canBeReused(.empty), isFalse);
      expect(PairAstNode(open(), null, close()).canBeReused(id0), isTrue);
      final pair = PairAstNode(open(), invalid(), close());
      expect(pair.canBeReused(id0), isTrue);
      expect(pair.canBeReused(id1), isFalse);
    });
  });

  group('leaves', () {
    test('have no children', () {
      for (final node in [text(), open(), invalid()]) {
        expect(node.listHeight, 0);
        expect(node.childrenLength, 0);
        expect(node.getChild(0), isNull);
        expect(node.children, isEmpty);
        expect(node.deepClone(), same(node));
        expect(node.flattenLists(), same(node));
      }
    });

    test('canBeReused and the missing brackets', () {
      expect(text().canBeReused(id0), isTrue);
      expect(open().canBeReused(.empty), isFalse);
      expect(invalid().canBeReused(id0), isTrue);
      expect(invalid().canBeReused(id1), isFalse);
      expect(text().missingOpeningBracketIds, SmallImmutableSet.empty);
      expect(open().missingOpeningBracketIds, SmallImmutableSet.empty);
      expect(invalid().missingOpeningBracketIds, id1);
    });

    test('a bracket knows its text and language', () {
      expect(close().text, '}');
      expect(close().languageId, 'test');
      expect(close().bracketIds, id0);
    });
  });

  group('ListAstNode', () {
    ListAstNode list23(int count, {bool immutable = false}) =>
        ListAstNode.create23(
          text(),
          invalid(),
          count == 3 ? text(const Length(1, 1)) : null,
          immutable: immutable,
        );
    ListAstNode list(int count, {bool immutable = false}) => ListAstNode([
      text(),
      invalid(),
      if (count == 3) text(const Length(1, 1)),
    ], immutable: immutable);

    for (final (name, create) in [('create23', list23), ('create', list)]) {
      test('$name sums up the children', () {
        final node = create(3);
        expect(node.length, const Length(1, 1));
        expect(node.missingOpeningBracketIds, id1);
        expect(node.listHeight, 1);
        expect(node.childrenLength, 3);
        expect([for (var i = 0; i < 3; i++) node.getChild(i)], node.children);
        expect(() => node.getChild(3), throwsRangeError);
        expect(create(2).childrenLength, 2);
        expect(create(2).children, hasLength(2));
        expect(create(2).length, const Length(0, 3));
      });

      test('$name: children at both ends', () {
        final node = create(2);
        final [first, second] = node.children.toList();
        final added = invalid(id0);

        node.appendChildOfSameHeight(added);
        expect(node.children, [first, second, added]);
        expect(node.length, const Length(0, 4));
        expect(node.missingOpeningBracketIds, id1.add(0));
        expect(node.unappendChild(), same(added));
        expect(node.children, [first, second]);
        expect(node.length, const Length(0, 3));
        expect(node.missingOpeningBracketIds, id1);

        node.prependChildOfSameHeight(added);
        expect(node.children, [added, first, second]);
        expect(node.length, const Length(0, 4));
        expect(node.missingOpeningBracketIds, id1.add(0));
        expect(node.unprependChild(), same(added));
        expect(node.children, [first, second]);
        expect(node.length, const Length(0, 3));
      });

      test('$name: an immutable list does not change', () {
        for (final count in [2, 3]) {
          final node = create(count, immutable: true);
          final children = node.children.toList();
          for (final change in [
            if (count == 2) ...[
              () => node.appendChildOfSameHeight(text()),
              () => node.prependChildOfSameHeight(text()),
            ] else ...[
              node.unappendChild,
              node.unprependChild,
            ],
            node.makeFirstElementMutable,
            node.makeLastElementMutable,
            node.handleChildrenChanged,
          ]) {
            expect(change, throwsUnsupportedError);
          }
          expect(node.children, children);
        }

        final node = create(2, immutable: true);
        final mutable = node.toMutable();
        expect(mutable, isNot(same(node)));
        expect(mutable.toMutable(), same(mutable));
        expect(mutable.children, node.children);
        expect(mutable.length, node.length);
        expect(mutable.listHeight, node.listHeight);
        expect(mutable.missingOpeningBracketIds, id1);
        mutable.appendChildOfSameHeight(text());
        expect(node.children, hasLength(2));
      });

      test('$name: deepClone gives a mutable list', () {
        for (final count in [2, 3]) {
          final node = create(count, immutable: true);
          final clone = node.deepClone() as ListAstNode;
          expect(clone.toMutable(), same(clone));
          expect(clone.children, node.children);
          expect(clone.length, node.length);
          expect(clone.listHeight, 1);
          expect(clone.missingOpeningBracketIds, id1);
        }
      });

      test('$name: makes the first or the last element mutable', () {
        ListAstNode node() {
          final (first, second) = (
            create(2, immutable: true),
            create(3, immutable: true),
          );
          return name == 'create23'
              ? ListAstNode.create23(first, second, null)
              : ListAstNode([first, second]);
        }

        final first = node();
        final [a, b] = first.children.toList();
        final mutable = first.makeFirstElementMutable()! as ListAstNode;
        expect(mutable, isNot(same(a)));
        expect(mutable.children, a.children);
        expect(first.children, [same(mutable), same(b)]);
        expect(first.makeFirstElementMutable(), same(mutable));

        final last = node();
        final [c, d] = last.children.toList();
        final mutableLast = last.makeLastElementMutable()! as ListAstNode;
        expect(mutableLast, isNot(same(d)));
        expect(mutableLast.children, d.children);
        expect(last.children, [same(c), same(mutableLast)]);

        // The third place
        last.appendChildOfSameHeight(create(3, immutable: true));
        final third = last.makeLastElementMutable();
        expect(last.children, [same(c), same(mutableLast), same(third)]);

        // A leaf stays as it is.
        final leaves = create(2);
        expect(leaves.makeLastElementMutable(), same(leaves.children.last));
      });
    }

    test('a (2,3) node is full or not', () {
      expect(() => list23(3).appendChildOfSameHeight(text()), throwsStateError);
      expect(
        () => list23(3).prependChildOfSameHeight(text()),
        throwsStateError,
      );
      expect(() => list23(2).unappendChild(), throwsStateError);
      expect(() => list23(2).unprependChild(), throwsStateError);
    });

    test('create23 needs children of one height', () {
      expect(
        () => ListAstNode.create23(text(), list23(2), null),
        throwsArgumentError,
      );
      expect(
        () => ListAstNode.create23(text(), text(), list23(2)),
        throwsArgumentError,
      );
      expect(ListAstNode.create23(list(2), list23(2), null).listHeight, 2);
      expect(ListAstNode([list(2), list23(2)]).listHeight, 2);
    });

    test('knows its height and whether it is immutable, however high', () {
      for (final immutable in [true, false]) {
        AstNode node = text(.zero);
        for (var height = 1; height <= 70; height++) {
          final list = height.isEven
              ? ListAstNode.create23(node, node, null, immutable: immutable)
              : ListAstNode([node], immutable: immutable);
          expect(list.listHeight, height);
          expect(list.toMutable(), immutable ? isNot(same(list)) : same(list));
          expect(list.toMutable().listHeight, height);
          node = list;
        }
      }
    });

    test('empty', () {
      for (final node in [ListAstNode([]), ListAstNode.empty()]) {
        expect(node.length, Length.zero);
        expect(node.listHeight, 0);
        expect(node.childrenLength, 0);
        expect(node.missingOpeningBracketIds, SmallImmutableSet.empty);
        expect(node.canBeReused(.empty), isFalse);
        expect(node.makeFirstElementMutable, throwsUnsupportedError);

        final mutable = node.toMutable();
        expect(mutable.makeFirstElementMutable(), isNull);
        expect(mutable.makeLastElementMutable(), isNull);
        mutable.appendChildOfSameHeight(text());
        expect(mutable.length, const Length(0, 2));
      }
    });

    test('canBeReused asks the last node that is no list', () {
      final unclosed = PairAstNode(open(), null, null);
      final closed = PairAstNode(open(), null, close());
      ListAstNode nested(AstNode first, AstNode last) => ListAstNode([
        ListAstNode([first, text()]),
        ListAstNode([text(), last]),
      ]);
      expect(nested(unclosed, closed).canBeReused(.empty), isTrue);
      expect(nested(closed, unclosed).canBeReused(.empty), isFalse);
      expect(nested(invalid(), closed).canBeReused(id0), isTrue);
      expect(nested(invalid(), closed).canBeReused(id1), isFalse);
      expect(
        () => ListAstNode([ListAstNode.empty()]).canBeReused(.empty),
        throwsA(isA<BugIndicatingError>()),
      );
    });

    test('flattenLists', () {
      final nodes = [text(), invalid(), text(), text(), invalid()];
      final list = ListAstNode([
        ListAstNode([nodes[0], nodes[1]]),
        ListAstNode([
          PairAstNode(
            open(),
            ListAstNode([
              ListAstNode([nodes[2], nodes[3]]),
            ]),
            close(),
          ),
          nodes[4],
        ]),
      ]);
      final flat = list.flattenLists();
      expect(flat.length, list.length);
      expect(flat.childrenLength, 4);
      expect(flat.getChild(1), same(nodes[1]));
      expect((flat.getChild(2)! as PairAstNode).child!.children, [
        nodes[2],
        nodes[3],
      ]);
      expect(flat.getChild(3), same(nodes[4]));
    });

    test('deepClone copies the lists in a pair', () {
      final pair = PairAstNode(open(), list23(2), close());
      final clone = pair.deepClone();
      expect(clone.child, isNot(same(pair.child)));
      expect(clone.child!.children, pair.child!.children);
      expect(clone.length, pair.length);
      expect(clone.missingOpeningBracketIds, id1);
      expect(
        PairAstNode(open(), null, null).deepClone().children,
        hasLength(1),
      );
    });
  });

  group('computeMinIndentation', () {
    final model = _TextModel([
      '  {', //
      '      a',
      '',
      '\t\tb }',
      ' c',
    ]);

    test('of a text', () {
      int compute(Length offset, Length length) =>
          text(length).computeMinIndentation(offset, model);
      // The first line does not count when the text starts in it.
      expect(compute(.zero, const Length(0, 2)), 2);
      expect(compute(const Length(0, 3), const Length(1, 7)), 6);
      expect(compute(const Length(0, 3), const Length(3, 3)), 6);
      expect(compute(const Length(3, 0), const Length(0, 2)), 8);
      expect(compute(const Length(0, 3), const Length(4, 0)), 1);
      expect(compute(const Length(1, 1), const Length(1, 0)), kMaxSafeInteger);
      expect(compute(const Length(1, 1), const Length(0, 2)), kMaxSafeInteger);
    });

    test('of brackets, pairs and lists', () {
      expect(open().computeMinIndentation(.zero, model), kMaxSafeInteger);
      expect(invalid().computeMinIndentation(.zero, model), kMaxSafeInteger);
      expect(
        PairAstNode(open(), null, null).computeMinIndentation(.zero, model),
        kMaxSafeInteger,
      );

      // The pair starts in column 2, so that its text does in column 3.
      final pair = PairAstNode(open(), text(const Length(3, 4)), close());
      expect(pair.computeMinIndentation(const Length(0, 2), model), 6);

      final list = ListAstNode([
        text(const Length(0, 2)),
        pair,
        text(const Length(1, 0)),
      ]);
      expect(list.computeMinIndentation(.zero, model), 1);
    });

    test('a list keeps the result until its children change', () {
      for (final list in [
        ListAstNode([text(const Length(0, 2)), text(const Length(0, 1))]),
        ListAstNode.create23(
          text(const Length(0, 2)),
          text(const Length(0, 1)),
          null,
        ),
      ]) {
        final queries = model.queries;
        expect(list.computeMinIndentation(.zero, model), 2);
        expect(model.queries, queries + 1);
        expect(list.computeMinIndentation(.zero, model), 2);
        expect(model.queries, queries + 1);
        list.appendChildOfSameHeight(text(const Length(4, 0)));
        expect(list.computeMinIndentation(.zero, model), 1);
      }
    });
  });
}

class _TextModel(final List<String> _lines) implements ITextModel {
  int queries = 0;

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
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    queries++;
    return getLineContent(lineNumber).indexOf(RegExp(r'\S')) + 1;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
