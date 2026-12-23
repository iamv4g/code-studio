import { errorHandler, setUnexpectedErrorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { OffsetRange } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { TokenMetadata } from '../../upstream/src/vs/editor/common/encodedTokenAttributes.js';
import { ILanguageIdCodec } from '../../upstream/src/vs/editor/common/languages.js';
import { getStandardTokenTypeAtPosition, IViewLineTokens, LineTokens, TokenArray } from '../../upstream/src/vs/editor/common/tokens/lineTokens.js';
import { TokenWithTextArray } from '../../upstream/src/vs/editor/common/tokens/tokenWithTextArray.js';

const codec: ILanguageIdCodec = {
	encodeLanguageId: languageId => Number(languageId.substring(1)),
	decodeLanguageId: languageId => `l${languageId}`,
};

const colorMap = Array.from({ length: 512 }, (_, i) => `#${i}`);

function describe(tokens: IViewLineTokens): unknown[] {
	const result: unknown[] = [tokens.getCount(), tokens.getLineContent()];
	tokens.forEach(i => {
		const presentation = tokens.getPresentation(i);
		result.push([
			tokens.getEndOffset(i),
			tokens.getTokenText(i),
			tokens.getMetadata(i),
			tokens.getLanguageId(i),
			tokens.getStandardTokenType(i),
			tokens.getForeground(i),
			tokens.getClassName(i),
			tokens.getInlineStyle(i, colorMap),
			presentation.foreground,
			presentation.italic,
			presentation.bold,
			presentation.underline,
			presentation.strikethrough,
		]);
	});
	return result;
}

export function lineTokens(input: { text: string; tokens: number[]; other: number[]; inserted: [number, string, number][]; slice: [number, number, number]; otherSlice: [number, number, number]; startOffsets: number[] }): unknown {
	let errors = 0;
	const previous = errorHandler.getUnexpectedErrorHandler();
	setUnexpectedErrorHandler(() => errors++);
	try {
		const { text, inserted } = input;
		const line = new LineTokens(new Uint32Array(input.tokens), text, codec);
		const other = new LineTokens(new Uint32Array(input.other), text, codec);
		const [start, end, delta] = input.slice;
		const slice = line.sliceAndInflate(start, end, delta);
		const otherSlice = other.sliceAndInflate(...input.otherSlice);
		const range = new OffsetRange(start, end);
		const array = TokenArray.fromLineTokens(line);
		const withText = TokenWithTextArray.fromLineTokens(line);
		const model = {
			tokenization: {
				isCheapToTokenize: (lineNumber: number) => lineNumber === 1,
				forceTokenization: () => { },
				getLineTokens: () => line,
			}
			// eslint-disable-next-line @typescript-eslint/no-explicit-any
		} as any;
		const converted = new Uint32Array(input.startOffsets);
		LineTokens.convertToEndOffset(converted, text.length);
		const first = line.getMetadata(0);
		return [
			describe(line),
			line.toString(),
			line.getTextLength(),
			describe(line.inflate()),
			describe(slice),
			describe(line.sliceZeroCopy(range)),
			describe(LineTokens.createEmpty(text, codec)),
			describe(line.withInserted(inserted.map(([offset, text, tokenMetadata]) => ({ offset, text, tokenMetadata })))),
			Array.from({ length: text.length + 3 }, (_, i) => [
				line.findTokenIndexAtOffset(i),
				slice.findTokenIndexAtOffset(i),
				getStandardTokenTypeAtPosition(model, new Position(1, i + 1)),
			]),
			getStandardTokenTypeAtPosition(model, new Position(2, 1)) ?? null,
			[line.equals(other), line.equals(slice), slice.equals(line), slice.equals(otherSlice), slice.equals(line.sliceAndInflate(...input.otherSlice)), slice.equals(other.sliceAndInflate(start, end, delta))],
			describe(line.getTokensInRange(range).toLineTokens(text, codec)),
			describe(array.slice(range).append(array).toLineTokens(text + text, codec)),
			array.map((range, info) => [range.start, range.endExclusive, info.length, info.metadata]),
			describe(withText.slice(range).append(withText).toLineTokens(codec)),
			withText.map((range, info) => [range.start, range.endExclusive, info.text, info.metadata]),
			[...converted],
			[TokenMetadata.getLanguageId(first), TokenMetadata.containsBalancedBrackets(first), TokenMetadata.getBackground(first), TokenMetadata.getFontStyle(first)],
			errors,
		];
	} finally {
		setUnexpectedErrorHandler(previous);
	}
}
