import { HierarchicalKind } from '../../upstream/src/vs/base/common/hierarchicalKind.js';

export function hierarchicalKind({ a, b, part }: { a: string; b: string; part: string }): unknown {
	const kind = new HierarchicalKind(a);
	const other = new HierarchicalKind(b);
	return [
		kind.equals(other),
		kind.contains(other),
		kind.intersects(other),
		kind.append(part).value,
		HierarchicalKind.None.intersects(kind),
		kind.contains(HierarchicalKind.Empty),
	];
}
