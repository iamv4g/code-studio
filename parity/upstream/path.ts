import { posix, win32 } from '../../upstream/src/vs/base/common/path.js';

export function path(paths: string[]): unknown {
	return [posix, win32].flatMap(style => [
		style.join(...paths),
		...paths.map(path => style.normalize(path)),
	]);
}
