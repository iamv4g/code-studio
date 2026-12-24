import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { USUAL_WORD_SEPARATORS } from '../../upstream/src/vs/editor/common/core/wordHelper.js';
import { DefaultEndOfLine } from '../../upstream/src/vs/editor/common/model.js';
import { PieceTreeTextBuffer } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.js';
import { PieceTreeTextBufferBuilder } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.js';
import { SearchParams } from '../../upstream/src/vs/editor/common/model/textModelSearch.js';

interface Input {
	chunks: string[];
	normalize: boolean;
	edits: [number, string][];
	search: string;
	isRegex: boolean;
	matchCase: boolean;
	wholeWord: boolean;
	capture: boolean;
	searches: [number, number, number][];
}

export function pieceTreeSearch(input: Input): unknown {
	const builder = new PieceTreeTextBufferBuilder();
	input.chunks.forEach(chunk => builder.acceptChunk(chunk));
	const tree = (builder.finish(input.normalize).create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer).getPieceTree();
	for (const [place, text] of input.edits) {
		const offset = place % (tree.getLength() + 1);
		if (text === '') {
			tree.delete(offset, Math.min(5, tree.getLength() - offset));
		} else {
			tree.insert(offset, text);
		}
	}

	const searchData = new SearchParams(input.search, input.isRegex, input.matchCase, input.wholeWord ? USUAL_WORD_SEPARATORS : null).parseSearchRequest()!;
	const length = tree.getLength();
	const at = (place: number) => tree.getPositionAt(place === -1 ? length : place % (length + 1));
	return [
		length,
		...input.searches.map(([first, second, limit]) => {
			try {
				return tree.findMatchesLineByLine(Range.fromPositions(at(first), at(second)), searchData, input.capture, limit)
					.map(match => [`${match.range}`, match.matches && match.matches.map(text => text ?? null)]);
			} catch {
				return 'throws';
			}
		}),
	];
}
