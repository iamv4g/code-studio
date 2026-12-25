import * as strings from '../../upstream/src/vs/base/common/strings.js';
import { OffsetRange } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { MetadataConsts } from '../../upstream/src/vs/editor/common/encodedTokenAttributes.js';
import { LanguageIdCodec } from '../../upstream/src/vs/editor/common/services/languagesRegistry.js';
import { LineTokens } from '../../upstream/src/vs/editor/common/tokens/lineTokens.js';
import { LineDecoration } from '../../upstream/src/vs/editor/common/viewLayout/lineDecorations.js';
import { DomPosition, RenderLineInput, renderViewLine2 } from '../../upstream/src/vs/editor/common/viewLayout/viewLineRenderer.js';

interface Input {
	text: string;
	monospace: boolean;
	arrow: boolean;
	continues: boolean;
	indent: number;
	tokens: [number, number][];
	decorations: [number, number, string, number][];
	tabSize: number;
	startColumn: number;
	space: number;
	middot: number;
	wsmiddot: number;
	stopAfter: number;
	whitespace: number;
	controls: boolean;
	ligatures: boolean;
	selections: [number, number][] | null;
	newLine: boolean;
	twoCells: boolean;
	partLength: number;
}

const whitespace = ['none', 'boundary', 'selection', 'trailing', 'all'] as const;

export function viewLineRenderer(input: Input): unknown {
	const { text } = input;
	const line = new RenderLineInput(
		input.monospace,
		input.arrow,
		text,
		input.continues,
		strings.isBasicASCII(text),
		strings.containsRTL(text),
		// Upstream draws all of the indentation, also behind the last character.
		input.stopAfter === -1 ? input.indent : Math.min(input.indent, input.stopAfter),
		new LineTokens(new Uint32Array(input.tokens.flatMap(([end, color]) => [end, color << MetadataConsts.FOREGROUND_OFFSET])), text, new LanguageIdCodec()),
		input.decorations.map(([start, length, className, type]) => new LineDecoration(start, start + length, className, type)),
		input.tabSize,
		input.startColumn,
		input.space,
		input.middot,
		input.wsmiddot,
		input.stopAfter,
		whitespace[input.whitespace],
		input.controls,
		input.ligatures,
		input.selections && input.selections.map(([start, end]) => new OffsetRange(start, end)),
		null,
		14,
		input.newLine,
		input.twoCells,
	);
	const { html, characterMapping: mapping, containsForeignElements } = renderViewLine2(line);
	return [
		// Upstream gives an empty part two cells when a full-width character is behind it.
		html.replace(/<span style="width:[\d.]+px" class="([^"]*) mtkfullwidth"><\/span>/g, '<span class="$1"></span>'),
		mapping.inflate(),
		containsForeignElements,
		line.isLTR,
		...Array.from({ length: mapping.length + 2 }, (_, column) => {
			const { partIndex, charIndex } = mapping.getDomPosition(column);
			return `${partIndex}:${charIndex}`;
		}),
		...[0, 1, 2, 3].map(part => Array.from({ length: 10 }, (_, char) => mapping.getColumn(new DomPosition(part, char), input.partLength))),
	];
}
