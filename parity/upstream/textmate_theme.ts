import { EncodedTokenAttributes, OptionalStandardTokenType } from '../../upstream_packages/vscode-textmate/src/encodedTokenAttributes.js';
import { ScopeStack, Theme, type StyleAttributes } from '../../upstream_packages/vscode-textmate/src/theme.js';

interface Input {
	theme: any;
	colorMap: string[] | null;
	paths: string[][];
	attributes: [number, number | null, boolean | null, number, number, number][];
}

/** Here a font that is not set is an empty text or 0. */
function describe(style: StyleAttributes | null): unknown {
	return style && [style.fontStyle, style.foregroundId, style.backgroundId, style.fontFamily || null, style.fontSize || null, style.lineHeight || null];
}

export function textmateTheme({ theme: raw, colorMap, paths, attributes }: Input): unknown {
	let value = 0;
	const numbers = attributes.map(([languageId, tokenType, brackets, fontStyle, foreground, background]) => {
		value = EncodedTokenAttributes.set(value, languageId, tokenType ?? OptionalStandardTokenType.NotSet, brackets, fontStyle, foreground, background);
		return [
			value,
			EncodedTokenAttributes.getLanguageId(value),
			EncodedTokenAttributes.getTokenType(value),
			EncodedTokenAttributes.containsBalancedBrackets(value),
			EncodedTokenAttributes.getFontStyle(value),
			EncodedTokenAttributes.getForeground(value),
			EncodedTokenAttributes.getBackground(value),
		];
	});
	let theme: Theme;
	try {
		theme = Theme.createFromRawTheme(raw, colorMap ?? undefined);
	} catch {
		return ['missing color', numbers];
	}
	return [
		Array.from(theme.getColorMap(), color => color ?? null),
		describe(theme.getDefaults()),
		paths.map(path => describe(theme.match(ScopeStack.from(...path)))),
		numbers,
	];
}
