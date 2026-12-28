import { Color, RGBA } from '../../upstream/src/vs/base/common/color.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { EDITOR_FONT_DEFAULTS } from '../../upstream/src/vs/editor/common/config/fontInfo.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { EncodedTokenizationResult, ILanguageIdCodec, ITokenizationSupport, TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { NullState, nullTokenizeEncoded } from '../../upstream/src/vs/editor/common/languages/nullTokenize.js';
import { _tokenizeToString, tokenizeLineToHTML } from '../../upstream/src/vs/editor/common/languages/textToHtmlTokenizer.js';
import { LineTokens } from '../../upstream/src/vs/editor/common/tokens/lineTokens.js';
import { createConfigurations, createModel, createViewModel } from './cursorSetup.js';

interface Input {
	text: string;
	language: string;
	hasTokens: boolean;
	metadata: number[];
	colors: [number, number, number, number][];
	font: { family: string; weight: string; size: number; lineHeight: number };
	tabSize: number;
	ranges: [number, number][];
	emptySelectionClipboard: boolean;
	useNbsp: boolean;
	offsets: [number, number];
}

const codec = { encodeLanguageId: () => 1, decodeLanguageId: () => 'a' } as unknown as ILanguageIdCodec;

/**
 * Without two faults: a color that the theme does not have is written as `undefined`, and a zero width space without its
 * end takes the digits behind it, see port/notes/languages.md.
 */
const correct = (html: string) => html.replace(/(background-)?color: undefined;/g, '').replace(/&#8203(?!;)/g, '&#8203;');

/** The name of the default font depends on the system. */
const defaultFamily = EDITOR_FONT_DEFAULTS.fontFamily;

const createSupport = (metadata: number[]): ITokenizationSupport => ({
	getInitialState: () => NullState,
	tokenize: undefined!,
	tokenizeEncoded: (line, _, state) => {
		const tokens: number[] = [];
		for (let i = 0; i < line.length; i++) {
			if (i === 0 || line.charCodeAt(i) % 3 !== line.charCodeAt(i - 1) % 3) {
				tokens.push(i, metadata[tokens.length / 2 % metadata.length]);
			}
		}
		return new EncodedTokenizationResult(new Uint32Array(tokens), [], state);
	},
});

export function textToHtml(input: Input): unknown {
	const { text, tabSize, font } = input;
	const support = createSupport(input.metadata);
	const registration = input.hasTokens ? TokenizationRegistry.register('a', support) : undefined;
	const colors = input.colors.map(([r, g, b, a]) => new Color(new RGBA(r, g, b, a)));
	// Not with setColorMap, and only after the first view model is there: the colors of the minimap fail without those of the
	// text and its background.
	// eslint-disable-next-line @typescript-eslint/no-explicit-any
	const registry = TokenizationRegistry as any;
	const before = registry._colorMap;
	const model = createModel(text, createConfigurations({}), { tabSize, languages: [input.language] });
	const { viewModel } = createViewModel(model, {}, createConfigurations({}));
	// eslint-disable-next-line @typescript-eslint/no-explicit-any
	const configuration = (viewModel as any)._configuration as { options: { get(id: EditorOption): unknown } };
	const { options } = configuration;
	const fontInfo = { fontFamily: font.family.replaceAll('D', defaultFamily), fontWeight: font.weight, fontSize: font.size, lineHeight: font.lineHeight };
	configuration.options = { get: id => id === EditorOption.fontInfo ? fontInfo : options.get(id) };
	registry._colorMap = colors;
	try {
		model.tokenization.forceTokenization(model.getLineCount());
		const copied = viewModel.getRichTextToCopy(
			input.ranges.map(([a, b]) => Range.fromPositions(model.getPositionAt(Math.min(a, b)), model.getPositionAt(Math.max(a, b)))),
			input.emptySelectionClipboard,
		);
		const line = text.replaceAll('\n', '');
		const { tokens } = support.tokenizeEncoded(line, true, NullState);
		LineTokens.convertToEndOffset(tokens, line.length);
		return [
			copied?.mode ?? null,
			copied ? correct(copied.html).replaceAll(defaultFamily, 'D') : null,
			correct(tokenizeLineToHTML(line, new LineTokens(tokens, line, codec), colors.map(color => Color.Format.CSS.formatHex(color)), ...input.offsets, tabSize, input.useNbsp)),
			_tokenizeToString(text, codec, input.hasTokens ? support : { getInitialState: () => NullState, tokenizeEncoded: (_line, _hasEOL, state) => nullTokenizeEncoded(0, state) }),
		];
	} finally {
		viewModel.dispose();
		model.dispose();
		registration?.dispose();
		registry._colorMap = before;
	}
}
