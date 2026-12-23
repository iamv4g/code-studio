import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { getNodeColor, IntervalNode, IntervalTree, recomputeMaxEnd } from '../../upstream/src/vs/editor/common/model/intervalTree.js';

const classNames = [null, 'squiggly-error', 'squiggly-warning', 'squiggly-info', 'squiggly-hint'];

export function intervalTree(input: number[][]): unknown {
	const trees = [new IntervalTree(), new IntervalTree()];
	const allNodes: IntervalNode[][] = [[], []];
	return input.map(([kind, place, offset, length, textLength, small, className, flags], index) => {
		const flag = (bit: number) => (flags & (1 << bit)) !== 0;
		const which = flags >> 3 === 0 ? 1 : 0;
		const tree = trees[which];
		const nodes = allNodes[which];
		const options = {
			stickiness: place % 4,
			className: classNames[className],
			glyphMarginClassName: flag(0) ? 'x' : null,
			collapseOnReplaceEdit: flag(1),
			affectsFont: flag(2),
			// eslint-disable-next-line @typescript-eslint/no-explicit-any
		} as any;
		const node = nodes.length === 0 ? null : nodes[place % nodes.length];
		let found: IntervalNode[] | null = null;
		if (kind < 7) {
			const node = new IntervalNode(`${index}`, offset, offset + length);
			node.ownerId = small;
			node.setOptions(options);
			nodes.push(node);
			tree.insert(node);
		} else if (kind < 11) {
			tree.acceptReplace(offset, length, textLength, flag(0));
		} else if (kind === 11 && node) {
			nodes.splice(nodes.indexOf(node), 1);
			tree.delete(node);
		} else if (kind === 12 && node) {
			tree.delete(node);
			node.reset(small, offset, offset + length, new Range(1, 1, 1, 1));
			tree.insert(node);
		} else if (kind === 13) {
			found = tree.intervalSearch(offset, offset + length, small, flag(0), flag(1), textLength % 3, flag(2));
		} else if (kind === 14) {
			found = tree.search(small, flag(0), flag(1), textLength % 3, flag(2));
		} else if (kind === 15 && node) {
			tree.resolveNode(node, small);
		} else if (kind === 16 && node) {
			node.setOptions(options);
		} else if (kind === 17) {
			tree.getAllInOrder();
			for (const node of tree.collectNodesPostOrder()) {
				const delta = node.cachedAbsoluteStart - node.start;
				const moved = (offset: number) => offset + Math.floor(offset * small / 4);
				node.cachedAbsoluteStart = moved(node.cachedAbsoluteStart);
				node.cachedAbsoluteEnd = moved(node.cachedAbsoluteEnd);
				node.start = node.cachedAbsoluteStart - delta;
				node.end = node.cachedAbsoluteEnd - delta;
				recomputeMaxEnd(node);
			}
		} else if (kind === 18 && node) {
			nodes.splice(nodes.indexOf(node), 1);
			tree.delete(node);
			node.reset(small, offset, offset + length, null!);
			allNodes[1 - which].push(node);
			trees[1 - which].insert(node);
		}
		return [
			found && found.map(node => node.id).join(' '),
			tree.collectNodesFromOwner(small).map(node => node.id).join(' '),
			tree.collectNodesPostOrder().map(node => [
				node.id,
				getNodeColor(node),
				node.start,
				node.end,
				node.delta,
				node.maxEnd,
				node.cachedVersionId,
				node.cachedAbsoluteStart,
				node.cachedAbsoluteEnd,
				node.range === null,
			].join(' ')),
		];
	});
}
