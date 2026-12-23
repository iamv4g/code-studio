import { posix, win32 } from '../../upstream/src/vs/base/common/path.js';

export function path(paths: string[]): unknown {
	return [posix, win32].flatMap(style => [
		style.join(...paths),
		...paths.flatMap(path => [
			style.normalize(path),
			style.basename(path),
			...paths.flatMap(other => [other, path.substring(path.length >> 1)].map(suffix => style.basename(path, suffix))),
		]),
	]);
}
