import { Color, HSLA, HSVA, RGBA } from '../../upstream/src/vs/base/common/color.js';

type ColorInput = [number, [number, number, number], [number, number, number, number]];

export function color({ colors, factor, css }: { colors: ColorInput[]; factor: number | null; css: string }): unknown {
	// JSON has no NaN.
	factor ??= NaN;
	const [a, b, c] = colors.map(create);
	let parsed: unknown;
	try {
		parsed = describe(Color.Format.CSS.parse(css));
	} catch {
		parsed = 'invalid';
	}
	return [
		...[
			a,
			a.lighten(factor),
			a.darken(factor),
			a.transparent(factor),
			a.opposite(),
			a.blend(b),
			a.mix(b, factor),
			a.mix(b),
			a.makeOpaque(b),
			a.flatten(b, c),
			Color.getLighterColor(a, b),
			Color.getDarkerColor(a, b),
			Color.getLighterColor(a, b, factor),
			Color.getDarkerColor(a, b, factor),
			Color.fromHex(css),
		].flatMap(color => [describe(color), format(color)]),
		parsed,
		a.equals(b),
		a.equals(new Color(a.rgba)),
		a.getRelativeLuminance(),
		a.isLighter(),
		a.isLighterThan(b),
		a.isDarkerThan(b),
		a.isTransparent(),
		a.isOpaque(),
	];
}

function create([kind, [r, g, b], [s, l, v, a]]: ColorInput): Color {
	switch (kind) {
		case 0: case 1: return new Color(new RGBA(r, g, b, a));
		case 2: return new Color(new HSLA(r + g, s, l, a));
		default: return new Color(new HSVA(r + g, s, v, a));
	}
}

function format(color: Color): unknown {
	return [
		color.toNumber32Bit(),
		color.toString(),
		Color.Format.CSS.formatRGB(color),
		Color.Format.CSS.formatRGBA(color),
		Color.Format.CSS.formatHSL(color),
		Color.Format.CSS.formatHSLA(color),
		Color.Format.CSS.formatHex(color),
		Color.Format.CSS.formatHexA(color),
		Color.Format.CSS.formatHexA(color, true),
	];
}

function describe(color: Color | null): unknown {
	return color && [
		[color.rgba.r, color.rgba.g, color.rgba.b, color.rgba.a],
		[color.hsla.h, color.hsla.s, color.hsla.l, color.hsla.a],
		[color.hsva.h, color.hsva.s, color.hsva.v, color.hsva.a],
	];
}
