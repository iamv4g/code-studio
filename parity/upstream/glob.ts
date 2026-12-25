import { isEqualOrParent } from '../../upstream/src/vs/base/common/extpath.js';
import { match, splitGlobAware } from '../../upstream/src/vs/base/common/glob.js';

export function glob(input: { pattern: string; base: string | null; paths: string[] }): unknown {
	const { base } = input;
	const pattern = base === null ? input.pattern : { pattern: input.pattern, base };
	return {
		paths: input.paths.map(path => [
			...[false, true].flatMap(ignoreCase => [
				match(pattern, path, { ignoreCase }),
				...(base === null ? [] : [isEqualOrParent(path, base, ignoreCase)]),
			]),
			...(base === null ? [match(pattern, path)] : []),
		]),
		split: [splitGlobAware(input.pattern, '/'), splitGlobAware(input.pattern, ',')],
	};
}
