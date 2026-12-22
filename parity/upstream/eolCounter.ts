import { StringEOL, countEOL } from '../../upstream/src/vs/editor/common/core/misc/eolCounter.js';

export function eolCounter(text: string): unknown {
	return [
		countEOL(text),
		[StringEOL.Unknown, StringEOL.Invalid, StringEOL.LF, StringEOL.CRLF],
	];
}
