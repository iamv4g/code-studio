import { Color } from '../../upstream/src/vs/base/common/color.js';
import { themeColorFromId } from '../../upstream/src/vs/base/common/themables.js';
import '../../upstream/src/vs/editor/common/core/editorColorRegistry.js';
import '../../upstream/src/vs/editor/contrib/find/browser/findWidget.js';
import { MinimapPosition, OverviewRulerLane } from '../../upstream/src/vs/editor/common/model.js';
import { ModelDecorationMinimapOptions, ModelDecorationOverviewRulerOptions } from '../../upstream/src/vs/editor/common/model/textModel.js';
import * as platform from '../../upstream/src/vs/platform/registry/common/platform.js';
import { ColorIdentifier, ColorTransform, ColorValue, darken, getColorRegistry, ifDefinedThenElse, lessProminent, lighten, oneOf, opaque, resolveColorValue, transparent, withOpacity } from '../../upstream/src/vs/platform/theme/common/colorRegistry.js';
import { ColorScheme } from '../../upstream/src/vs/platform/theme/common/theme.js';
import { Extensions, IColorTheme, IThemingRegistry } from '../../upstream/src/vs/platform/theme/common/themeService.js';

const kinds = [ColorScheme.DARK, ColorScheme.LIGHT, ColorScheme.HIGH_CONTRAST_DARK, ColorScheme.HIGH_CONTRAST_LIGHT];

interface Theme {
	kind: number;
	colors: Record<string, string>;
}

function createTheme({ kind, colors }: Theme): IColorTheme {
	const theme = {
		type: kinds[kind],
		getColor: (id: ColorIdentifier): Color | undefined =>
			Object.hasOwn(colors, id) ? Color.fromHex(colors[id]) : getColorRegistry().resolveDefaultColor(id, theme),
		defines: (id: ColorIdentifier) => Object.hasOwn(colors, id),
	} as unknown as IColorTheme;
	return theme;
}

function describe(color: Color | undefined): unknown {
	return color ? [
		[color.rgba.r, color.rgba.g, color.rgba.b, color.rgba.a],
		[color.hsla.h, color.hsla.s, color.hsla.l, color.hsla.a],
		color.toString(),
	] : null;
}

function rulesFor(theme: IColorTheme): string[] {
	const rules: string[] = [];
	for (const participant of platform.Registry.as<IThemingRegistry>(Extensions.ThemingContribution).getThemingParticipants()) {
		participant(theme, { addRule: rule => rules.push(rule) }, undefined!);
	}
	return rules;
}

export function themeColors({ theme: input, ids }: { theme: Theme; ids: string[] }): unknown {
	const theme = createTheme(input);
	const known = new Set(getColorRegistry().getColors().map(color => color.id));
	return [
		ids.map(id => [known.has(id), describe(theme.getColor(id))]),
		rulesFor(theme).filter(rule => rule.includes('.ime-input')),
	];
}

type DecorationColor = ['fixed' | 'theme', string] | null;

export function modelColors({ theme: input, color, darkColor }: { theme: Theme; color: DecorationColor; darkColor: DecorationColor }): unknown {
	const theme = createTheme(input);
	const styles = rulesFor(theme).map(rule => /^\.monaco-editor \.(bracket-highlighting-\d+|unexpected-closing-bracket|findMatchInline|currentFindMatchInline) \{ color: (.*); \}$/.exec(rule));
	const toCss = (color: DecorationColor) => !color ? undefined : color[0] === 'theme' ? themeColorFromId(color[1]) : String(Color.fromHex(color[1]));
	const toHex = (color: DecorationColor) => !color ? undefined : color[0] === 'theme' ? themeColorFromId(color[1]) : color[1];
	const overviewRuler = new ModelDecorationOverviewRulerOptions({ color: toCss(color), darkColor: toCss(darkColor), position: OverviewRulerLane.Center });
	const minimap = new ModelDecorationMinimapOptions({ color: toHex(color), darkColor: toHex(darkColor), position: MinimapPosition.Inline });
	// Without a color for this theme there is none in the port. Upstream takes red in the minimap, by reading the empty
	// text as a color; no decoration of the editor that the minimap colors is without one.
	const isWithout = !color && !(darkColor && (input.kind === 0 || input.kind === 2));
	return [
		// A browser ignores a rule with a color that is none.
		styles.filter(match => match && match[2] !== 'undefined').map(match => [match![1], match![2]]),
		overviewRuler.getColor(theme) || null,
		isWithout ? null : minimap.getColor(theme)?.toString() ?? null,
	];
}

type Value =
	| ['hex', string]
	| ['reference', string]
	| ['darken' | 'lighten' | 'transparent' | 'withOpacity', Value, number]
	| ['opaque', Value, Value]
	| ['oneOf', ...Value[]]
	| ['ifDefinedThenElse', string, Value, Value]
	| ['lessProminent', Value, Value, number, number];

const transforms: Record<string, (value: ColorValue, factor: number) => ColorTransform> = { darken, lighten, transparent, withOpacity };

function create(value: Value): ColorValue {
	switch (value[0]) {
		case 'hex': case 'reference': return value[1];
		case 'opaque': return opaque(create(value[1]), create(value[2]));
		case 'oneOf': return oneOf(...(value.slice(1) as Value[]).map(create));
		case 'ifDefinedThenElse': return ifDefinedThenElse(value[1], create(value[2]), create(value[3]));
		case 'lessProminent': return lessProminent(create(value[1]), create(value[2]), value[3], value[4]);
		default: return transforms[value[0]](create(value[1]), value[2]);
	}
}

export function colorValues({ theme, value }: { theme: Theme; value: Value }): unknown {
	return describe(resolveColorValue(create(value), createTheme(theme)));
}
