import { IntervalNode, IntervalTree } from '../../upstream/src/vs/editor/common/model/intervalTree.js';
import { ModelDecorationOptions } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { check, keep, measure } from './measure.js';

function measureDecorations(count: number): void {
	const options = ModelDecorationOptions.register({ description: 'test' });
	const nodes = Array.from({ length: count }, (_, i) => {
		const node = new IntervalNode(`${i}`, 20 * i, 20 * i + 5);
		node.setOptions(options);
		return node;
	});
	const scattered = nodes.map((_, i) => nodes[i * 7919 % count]);
	const fill = () => {
		const tree = new IntervalTree();
		for (const node of scattered) {
			node.reset(1, node.start, node.end, null!);
			tree.insert(node);
		}
		return tree;
	};
	const clear = (tree: IntervalTree) => {
		for (const node of scattered) {
			tree.resolveNode(node, 1);
			const start = node.cachedAbsoluteStart;
			const end = node.cachedAbsoluteEnd;
			tree.delete(node);
			node.start = start;
			node.end = end;
		}
	};

	let sum = 0;
	measure(`${count} decorations: insert, resolve and delete`, count, () => clear(fill()));
	const tree = fill();
	const middle = 10 * count + 2;
	let version = 1;
	measure(`${count} decorations: type and delete a character`, 200, () => {
		for (let i = 0; i < 100; i++) {
			tree.acceptReplace(middle, 0, 1, false);
			tree.acceptReplace(middle, 1, 0, false);
		}
	});
	const search = (start: number, isFiltered = false) => tree.intervalSearch(start, start + 1000, 0, isFiltered, isFiltered, version, false);
	measure(`${count} decorations: search 1000 characters`, 100, () => {
		version++;
		for (let i = 0; i < 100; i++) {
			sum += search(i * 7919 % count * 20).length;
		}
	});
	measure(`${count} decorations: search with filters`, 100, () => {
		version++;
		for (let i = 0; i < 100; i++) {
			sum += search(i * 7919 % count * 20, true).length;
		}
	});
	measure(`${count} decorations: get all`, count, () => {
		sum += tree.getAllInOrder().length;
	});
	keep(sum);
	const found = search(middle);
	check(`${count} decorations`, `${found.length} ${found[0].cachedAbsoluteStart} ${found[found.length - 1].cachedAbsoluteEnd}`);
}

measureDecorations(100);
measureDecorations(30000);
