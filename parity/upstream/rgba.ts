import { RGBA8 } from '../../upstream/src/vs/editor/common/core/misc/rgba.js';

export function rgba([r, g, b, a, changed]: number[]): unknown {
	const fields = (color: RGBA8) => [color.r, color.g, color.b, color.a];
	const create = (c: number[]) => new RGBA8(c[0], c[1], c[2], c[3]);
	const components = [r, g, b, a];
	const first = create(components);
	const second = create(components.map((c, i) => c + (i === changed ? 1 : 0)));
	return [
		fields(first),
		fields(second),
		first.equals(second),
		fields(RGBA8.Empty),
		RGBA8._clamp(r),
	];
}
