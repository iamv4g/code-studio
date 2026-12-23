import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { LanguageBracketsConfiguration } from '../../upstream/src/vs/editor/common/languages/supports/languageBracketsConfiguration.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { AstNode, AstNodeKind, BracketAstNode, InvalidBracketAstNode, ListAstNode, PairAstNode, TextAstNode } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/ast.js';
import { BeforeEditPositionMapper, TextEditInfo } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/beforeEditPositionMapper.js';
import { combineTextEditInfos } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/combineTextEditInfos.js';
import { concat23Trees, concat23TreesOfSameHeight } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/concat23Trees.js';
import { Length, lengthAdd, lengthCompare, lengthDiff, lengthDiffNonNegative, lengthGetLineCount, lengthGreaterThanEqual, lengthIsZero, lengthLessThan, lengthLessThanEqual, lengthMax, lengthOfString, lengthsToRange, lengthToObj, lengthToPosition, lengthZero, positionToLength, sumLengths, toLength } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/length.js';
import { NodeReader } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/nodeReader.js';
import { DenseKeyProvider, identityKeyProvider, SmallImmutableSet } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/smallImmutableSet.js';

type Pair = [number, number];

const show = (length: Length): Pair => [lengthGetLineCount(length), lengthToObj(length).columnCount];

const toSet = (keys: number[]) => keys.reduce((set, key) => set.add(key, identityKeyProvider), SmallImmutableSet.getEmpty<number>());

export function bracketLength(input: { lengths: Pair[]; text: string; sets: number[][] }): unknown {
	const lengths = input.lengths.map(length => toLength(...length));
	const [a, b] = lengths;
	const sets = input.sets.map(toSet);
	const provider = new DenseKeyProvider<number>();
	const members = (set: SmallImmutableSet<number>) => {
		const result: boolean[] = [];
		for (let i = 0; i < 130; i += i > 66 ? 9 : 1) {
			result.push(set.has(i, identityKeyProvider));
		}
		return result;
	};
	const start = lengthToObj(a);
	const end = lengthToObj(lengthAdd(a, b));

	return [
		...lengths.flatMap(length => [
			show(length),
			lengthIsZero(length),
			lengthToObj(length).toString(),
			lengthToPosition(length).toString(),
			show(positionToLength(lengthToPosition(length))),
		]),
		show(lengthAdd(a, b)),
		show(lengthDiffNonNegative(a, b)),
		[lengthLessThan(a, b), lengthLessThanEqual(a, b), lengthGreaterThanEqual(a, b), Math.sign(lengthCompare(a, b))],
		show(lengthMax(a, b)),
		lengthsToRange(a, b).toString(),
		show(sumLengths(lengths, length => length)),
		show(lengthDiff(start.lineCount, start.columnCount, end.lineCount, end.columnCount)),
		show(lengthOfString(input.text)),
		sets.map(members),
		members(sets[0].merge(sets[1])),
		[
			sets[0].intersects(sets[1]),
			sets[0].equals(sets[1]),
			sets[0].merge(sets[1]).equals(sets[1].merge(sets[0])),
			sets[0].merge(sets[1]).equals(sets[0]),
			sets[0].merge(sets[1]).intersects(sets[2]),
		],
		input.sets.flat().map(key => provider.getKey(key)),
		[...provider.keys()],
		// The provider asks the set for its own keys.
		provider.reverseLookupSet(sets[2]),
		[0, 1, 2, 3].map(key => provider.reverseLookup(key) ?? null),
	];
}

function toEdits(edits: [Pair, Pair, Pair][]): TextEditInfo[] {
	let offset = lengthZero;
	return edits.map(([distance, length, newLength]) => {
		const start = lengthAdd(offset, toLength(...distance));
		offset = lengthAdd(start, toLength(...length));
		return new TextEditInfo(start, offset, toLength(...newLength));
	});
}

/** `combineTextEditInfos` also returns plain objects. */
const showEdit = ({ startOffset, endOffset, newLength }: TextEditInfo) => new TextEditInfo(startOffset, endOffset, newLength).toString();

export function bracketEdits(input: { first: [Pair, Pair, Pair][]; second: [Pair, Pair, Pair][]; steps: Pair[]; text: string }): unknown {
	const first = toEdits(input.first);
	const second = toEdits(input.second);
	const mapper = new BeforeEditPositionMapper(first);
	let offset = lengthZero;
	return [
		...input.steps.map(step => {
			offset = lengthAdd(offset, toLength(...step));
			const distance = mapper.getDistanceToNextChange(offset);
			return [show(mapper.getOffsetBeforeChange(offset)), distance === null ? null : show(distance)];
		}),
		...combineTextEditInfos(first, second).map(showEdit),
		...TextEditInfo.fromModelContentChanges([...second].reverse().map(edit => ({
			range: lengthsToRange(edit.startOffset, edit.endOffset) as Range,
			rangeOffset: 0,
			rangeLength: 0,
			text: input.text,
		}))).map(showEdit),
	];
}

type NodeInput = ['text', Pair] | ['invalid', number, Pair] | ['pair', number, NodeInput | null, boolean] | ['list', number, NodeInput[]];

const brackets = new LanguageBracketsConfiguration('l0', { brackets: [['{', '}']] });

function build(node: NodeInput): AstNode {
	switch (node[0]) {
		case 'text': return new TextAstNode(toLength(...node[1]));
		case 'invalid': return new InvalidBracketAstNode(toSet([node[1]]), toLength(...node[2]));
		case 'pair': return PairAstNode.create(
			BracketAstNode.create(toLength(0, 1), brackets.getOpeningBracketInfo('{')!, toSet([node[1]])),
			node[2] && build(node[2]),
			node[3] ? BracketAstNode.create(toLength(0, 1), brackets.getClosingBracketInfo('}')!, toSet([node[1]])) : null,
		);
		case 'list': {
			const nodes = node[2].map(build);
			return node[1] < 2
				? ListAstNode.create(nodes, node[1] === 0)
				: node[1] < 4 ? concat23TreesOfSameHeight(nodes, node[1] === 2)! : concat23Trees(nodes)!;
		}
	}
}

const ids = [0, 1, 2, 3, 5, 8, 13, 21, 31, 32, 33, 39];

function describe(node: AstNode | null | undefined): unknown {
	return node ? [
		node.kind === AstNodeKind.Bracket ? node.text : node.kind,
		node.listHeight,
		node.childrenLength,
		show(node.length),
		ids.filter(id => node.missingOpeningBracketIds.has(id, identityKeyProvider)),
		node.children.map(describe),
	] : null;
}

export function bracketTree(input: { trees: NodeInput[]; changes: number[]; offsets: Pair[]; open: number[]; lines: string[] }): unknown {
	const open = toSet(input.open);
	const getLineContent = (lineNumber: number) => input.lines[(lineNumber - 1) % input.lines.length];
	const model = {
		getLineContent,
		getLineFirstNonWhitespaceColumn: (lineNumber: number) => getLineContent(lineNumber).search(/\S/) + 1,
		getOptions: () => ({ tabSize: 4 }),
	} as unknown as ITextModel;

	const concat = () => concat23Trees(input.trees.map(build));
	const tree = concat();
	if (!tree) {
		return null;
	}
	const described = describe(tree);

	const reader = new NodeReader(tree);
	let offset = lengthZero;
	const read = input.offsets.map((step, i) => {
		offset = lengthAdd(offset, toLength(...step));
		return describe(reader.readLongestNodeAt(offset, node => i % 2 === 0 || node.childrenLength < 3));
	});

	const list = tree.deepClone();
	let changed: unknown[] | null = null;
	if (list.kind === AstNodeKind.List) {
		changed = [];
		for (const change of input.changes) {
			const full = list.childrenLength === 3;
			if (change === 0 && !full) {
				list.appendChildOfSameHeight(new TextAstNode(toLength(1, 2)));
			} else if (change === 1 && !full) {
				list.prependChildOfSameHeight(new TextAstNode(toLength(0, 2)));
			} else if (change === 2 && full) {
				changed.push(describe(list.unappendChild()));
			} else if (change === 3 && full) {
				changed.push(describe(list.unprependChild()));
			} else if (change === 4) {
				changed.push(describe(list.makeFirstElementMutable()), describe(list.makeLastElementMutable()));
			}
			changed.push(describe(list));
		}
	}

	// Lists that keep their indentation from another place
	const nodes = input.trees.map(build);
	const before = nodes.map(node => node.computeMinIndentation(toLength(1, 1), model));
	const moved = [before, concat23Trees(nodes)!.computeMinIndentation(lengthZero, model)];

	return [
		described,
		describe(tree.flattenLists()),
		tree.canBeReused(open),
		tree.children.map(child => child.canBeReused(open)),
		tree.computeMinIndentation(lengthZero, model),
		concat()!.computeMinIndentation(toLength(1, 1), model),
		moved,
		read,
		changed,
		JSON.stringify(describe(tree)) === JSON.stringify(described),
		describe(concat23TreesOfSameHeight(input.trees.map((_, i) => new TextAstNode(toLength(0, i))), true)),
	];
}
