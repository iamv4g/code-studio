// The editor of VS Code in a page, which answers the inputs of the comparison
// of the view.
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { ViewLine } from '../../upstream/src/vs/editor/browser/viewParts/viewLines/viewLine.js';
import { ViewLines } from '../../upstream/src/vs/editor/browser/viewParts/viewLines/viewLines.js';
import { create } from '../../upstream/src/vs/editor/standalone/browser/standaloneEditor.js';

interface Step {
	scrollTop?: number;
	scrollLeft?: number;
	reveal?: [line: number, column: number];
	insert?: { at: [line: number, column: number]; text: string };
	remove?: [startLine: number, startColumn: number, endLine: number, endColumn: number];
	options?: object;
}

interface Input {
	text: string;
	width: number;
	height: number;
	options: object;
	steps: Step[];
	/** For each step the places whose distance from the left is asked. */
	places: [line: number, column: number][];
}

// The button behind a line that is too long is part of its width. VS Code leaves
// it out if the line is plain ASCII with less than 300 characters, and then does
// not scroll to it. The port always counts it, see port/notes/view.md.
const getWidth = ViewLine.prototype.getWidth;
ViewLine.prototype.getWidth = function (context) {
	// First, as a line remembers that it has been measured.
	const width = getWidth.call(this, context);
	const text = this.getDomNode()?.firstElementChild as HTMLElement | null | undefined;
	return text?.querySelector('.mtkoverflow') ? text.offsetWidth : width;
};

// VS Code takes -1 for "do not scroll", so that it does not reveal a line whose
// surrounding begins exactly there. The port reveals it, see port/notes/view.md.
// For one range nothing else gives -1.
interface Reveals { _computeScrollTopToRevealRange(viewport: unknown, source: unknown, minimalReveal: unknown, range: unknown, ...rest: unknown[]): number }
const reveals = ViewLines.prototype as unknown as Reveals;
const computeScrollTop = reveals._computeScrollTopToRevealRange;
reveals._computeScrollTopToRevealRange = function (viewport, source, minimalReveal, range, ...rest) {
	const top = computeScrollTop.call(this, viewport, source, minimalReveal, range, ...rest);
	return top === -1 && range ? 0 : top;
};

// VS Code measures some lines only 200 ms after it has drawn them, on Linux all of
// them. Until then it scrolls by the width that the text had before. Here it
// measures at once, so that the answer does not depend on the time.
interface Widths { updateLineWidths(): void; _updateLineWidthsFast(): boolean }
(ViewLines.prototype as unknown as Widths)._updateLineWidthsFast = function () {
	this.updateLineWidths();
	return true;
};

const nextFrame = () => new Promise(resolve => requestAnimationFrame(resolve));

/** What a line shows, without the button behind a line that is too long. */
function textOf(line: HTMLElement): string {
	const copy = line.cloneNode(true) as HTMLElement;
	copy.querySelector('.mtkoverflow')?.remove();
	return copy.textContent!.replace(/[\s·→‌]+/g, ' ');
}

async function answer(input: Input): Promise<unknown> {
	const element = document.createElement('div');
	element.style.width = `${input.width}px`;
	element.style.height = `${input.height}px`;
	document.body.appendChild(element);
	const editor = create(element, { value: input.text, language: 'plaintext', detectIndentation: false, ...input.options });
	const model = editor.getModel()!;
	const results: unknown[] = [];
	const read = async () => {
		await nextFrame();
		// Everything again: a change of the scroll position while VS Code renders is
		// forgotten when it has rendered, and a line that came into view is missing
		// until the next scroll.
		editor.render(true);
		const layout = editor.getLayoutInfo();
		const box = element.getBoundingClientRect();
		const lines = [...element.querySelectorAll<HTMLElement>('.view-lines > .view-line')]
			.map(line => {
				const { top, left, height } = line.getBoundingClientRect();
				return { top: Math.round(top - box.top), left: left - box.left, height, text: textOf(line) };
			})
			.sort((a, b) => a.top - b.top);
		results.push({
			scrollTop: editor.getScrollTop(),
			scrollLeft: editor.getScrollLeft(),
			scrollWidth: editor.getScrollWidth(),
			scrollHeight: editor.getScrollHeight(),
			contentLeft: layout.contentLeft,
			contentWidth: layout.contentWidth,
			lines,
			places: input.places.map(([line, column]) => {
				if (line > model.getLineCount()) {
					return null;
				}
				const lastColumn = Math.min(column, model.getLineMaxColumn(line));
				return editor.getOffsetForColumn(line, lastColumn);
			}),
		});
	};
	await read();
	for (const step of input.steps) {
		if (step.scrollTop !== undefined) {
			editor.setScrollTop(step.scrollTop);
		}
		if (step.scrollLeft !== undefined) {
			editor.setScrollLeft(step.scrollLeft);
		}
		if (step.reveal) {
			editor.revealPosition({ lineNumber: step.reveal[0], column: step.reveal[1] });
		}
		if (step.insert) {
			const [lineNumber, column] = step.insert.at;
			model.applyEdits([{ range: { startLineNumber: lineNumber, startColumn: column, endLineNumber: lineNumber, endColumn: column }, text: step.insert.text }]);
		}
		if (step.remove) {
			const [startLineNumber, startColumn, endLineNumber, endColumn] = step.remove;
			model.applyEdits([{ range: { startLineNumber, startColumn, endLineNumber, endColumn }, text: '' }]);
		}
		if (step.options) {
			editor.updateOptions(step.options);
		}
		await read();
	}
	const font = editor.getOption(EditorOption.fontInfo);
	editor.dispose();
	model.dispose();
	element.remove();
	return {
		width: font.typicalHalfwidthCharacterWidth,
		fullWidth: font.typicalFullwidthCharacterWidth - font.letterSpacing,
		isMonospace: font.isMonospace,
		results,
	};
}

(globalThis as unknown as { answer: typeof answer }).answer = answer;
