import * as charCodeModule from '../../upstream/src/vs/base/common/charCode.js';

// Upstream declares a `const enum`; esbuild keeps it as an object.
const constants = Object.entries((charCodeModule as any).CharCode as Record<string, string | number>)
	.filter(([, value]) => typeof value === 'number');

export function charCode(index: number): unknown {
	const [name, value] = constants[index];
	return [constants.length, name, value];
}
