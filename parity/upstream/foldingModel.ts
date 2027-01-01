import './browserStandIns.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { ModelDecorationOptions } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { TrackedRangeStickiness } from '../../upstream/src/vs/editor/common/model.js';
import { toSelectedLines } from '../../upstream/src/vs/editor/contrib/folding/browser/folding.js';
import { CollapseMemento, FoldingModel, getNextFoldLine, getParentFoldLine, getPreviousFoldLine, IDecorationProvider, setCollapseStateAtLevel, setCollapseStateForMatchingLines, setCollapseStateForRest, setCollapseStateForType, setCollapseStateLevelsDown, setCollapseStateLevelsUp, setCollapseStateUp, toggleCollapseState } from '../../upstream/src/vs/editor/contrib/folding/browser/foldingModel.js';
import { FoldingRegions, FoldSource } from '../../upstream/src/vs/editor/contrib/folding/browser/foldingRanges.js';
import { HiddenRangeModel } from '../../upstream/src/vs/editor/contrib/folding/browser/hiddenRangeModel.js';
import { computeRanges } from '../../upstream/src/vs/editor/contrib/folding/browser/indentRangeProvider.js';
import { createTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';

interface Input {
	lines: string[];
	steps: [string, ...any[]][];
}

type Selections = [number, number, number, number][];

const toSelection = (selection: [number, number, number, number]) => new Selection(...selection);

/** The model with the regions by indentation, every second one of a kind, and the lines that it hides. */
export function foldingModel(input: Input): unknown {
	const text = createTextModel(input.lines.join('\n'));
	const looks = new Map<string, ModelDecorationOptions>();
	const provider: IDecorationProvider = {
		getDecorationOption: (isCollapsed, isHidden, isManual) => {
			const name = `${isCollapsed} ${isHidden} ${isManual}`;
			if (!looks.has(name)) {
				looks.set(name, ModelDecorationOptions.register({ description: name, stickiness: isCollapsed || isManual ? TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges : TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges }));
			}
			return looks.get(name)!;
		},
		changeDecorations: callback => text.changeDecorations(callback),
		removeDecorations: ids => { text.deltaDecorations(ids, []); },
	};
	const model = new FoldingModel(text, provider);
	const hidden = new HiddenRangeModel(model);
	const log: unknown[] = [];
	model.onDidChange(() => log.push('regions'));
	hidden.onDidChange(ranges => log.push(ranges.map(range => [range.startLineNumber, range.endLineNumber])));
	text.onDidChangeContent(event => hidden.notifyChangeModelContent(event));

	let hasEdits = true;
	const update = (selections?: Selections) => {
		const found = computeRanges(text, false);
		const ranges = Array.from({ length: found.length }, (_, i) => ({ ...found.toFoldRange(i), type: found.getStartLineNumber(i) % 2 ? 'odd' : undefined }));
		model.update(FoldingRegions.fromFoldRanges(ranges), selections && toSelectedLines(selections.map(toSelection)));
		hasEdits = false;
	};
	let memento: CollapseMemento | undefined;
	const run = ([name, first, second, third]: [string, ...any[]]): unknown => {
		if (hasEdits && !['update', 'edit', 'undo', 'save', 'restore', 'adjust'].includes(name)) {
			update(); // As the commands do.
		}
		switch (name) {
			case 'update': return update(first);
			case 'edit': {
				hasEdits = true;
				const edits = (first as [[number, number, number, number], string][]).filter(([range]) => range[2] <= text.getLineCount());
				text.pushEditOperations(null, edits.map(([range, text]) => ({ range: new Range(...range), text })), () => null);
				return;
			}
			case 'undo': hasEdits = true; return void text.undo();
			case 'toggle': return toggleCollapseState(model, second ?? Number.MAX_VALUE, first);
			case 'down': return setCollapseStateLevelsDown(model, third, second ?? Number.MAX_VALUE, first);
			case 'up': return setCollapseStateLevelsUp(model, third, second, first);
			case 'next': return setCollapseStateUp(model, second, first);
			case 'level': return setCollapseStateAtLevel(model, second, third, first);
			case 'rest': return setCollapseStateForRest(model, second, first);
			case 'matching': return setCollapseStateForMatchingLines(model, /^\s*[a-c]/, first);
			case 'kind': return setCollapseStateForType(model, 'odd', first);
			case 'add': {
				const ranges = (first as [number, number][]).map(([start, end]) => ({ startLineNumber: start, endLineNumber: end, type: undefined, isCollapsed: true, source: FoldSource.userDefined }));
				return model.updatePost(FoldingRegions.fromFoldRanges(FoldingRegions.sanitizeAndMerge(model.regions, ranges, text.getLineCount())));
			}
			case 'remove': return model.removeManualRanges((first as Selections).map(toSelection));
			case 'save': memento = model.getMemento(); return memento?.map(({ startLineNumber, endLineNumber, isCollapsed, source, checksum }) => [startLineNumber, endLineNumber, isCollapsed, source, checksum]) ?? [];
			case 'restore': return model.applyMemento(memento ?? []);
			case 'adjust': {
				const selections = (first as Selections).map(selection => text.validateRange(toSelection(selection))).map((range, i) => Selection.fromRange(range, toSelection(first[i]).getDirection()));
				return hidden.adjustSelections(selections) ? selections.map(String) : null;
			}
		}
		throw new Error(name);
	};
	const results = input.steps.map(step => {
		const result = run(step) ?? null;
		const lines = Array.from({ length: text.getLineCount() }, (_, i) => i + 1);
		return [
			result,
			log.splice(0),
			model.regions.toString(),
			text.getAllDecorations().map(({ range, options }) => `${range} ${options.description}`).sort(),
			lines.filter(line => hidden.isHidden(line)),
			// Behind the last region upstream goes to a line 0, as it does not see that there is none.
			lines.map(line => [getParentFoldLine(line, model), getPreviousFoldLine(line, model), getNextFoldLine(line, model) || null]),
		];
	});
	hidden.dispose();
	model.dispose();
	results.push([log, text.getAllDecorations().length]);
	text.dispose();
	return results;
}
