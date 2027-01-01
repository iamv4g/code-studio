import '../upstream/browserStandIns.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { ITextModel, TrackedRangeStickiness } from '../../upstream/src/vs/editor/common/model.js';
import { ModelDecorationOptions } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { toSelectedLines } from '../../upstream/src/vs/editor/contrib/folding/browser/folding.js';
import { FoldingModel, setCollapseStateLevelsDown, toggleCollapseState } from '../../upstream/src/vs/editor/contrib/folding/browser/foldingModel.js';
import { HiddenRangeModel } from '../../upstream/src/vs/editor/contrib/folding/browser/hiddenRangeModel.js';
import { computeRanges } from '../../upstream/src/vs/editor/contrib/folding/browser/indentRangeProvider.js';
import { createModel } from '../upstream/cursorSetup.js';
import { createTwoLanguages, twoLanguageNames } from '../upstream/indentation.js';
import { check, measure } from './measure.js';

const limit = { limit: 5000, update: () => { } };

const options = () => ModelDecorationOptions.register({ description: 'folding', isWholeLine: true, firstLineDecorationClassName: 'folding', stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges });
const [hiddenLook, collapsedLook, expandedLook] = [options(), options(), options()];

function measureModel(name: string, text: ITextModel, most: number): void {
	const model = new FoldingModel(text, {
		getDecorationOption: (isCollapsed, isHidden) => isHidden ? hiddenLook : isCollapsed ? collapsedLook : expandedLook,
		changeDecorations: callback => text.changeDecorations(callback),
		removeDecorations: ids => { text.deltaDecorations(ids, []); },
	});
	const hidden = new HiddenRangeModel(model);
	text.onDidChangeContent(event => hidden.notifyChangeModelContent(event));
	const line = Math.floor(text.getLineCount() / 2) + 4;
	const update = (range: Range, inserted: string) => {
		text.applyEdits([{ range, text: inserted }]);
		model.update(computeRanges(text, false, undefined, { limit: most, update: () => { } }), toSelectedLines([new Selection(line, 1, line, 1)]));
	};
	const measureEdits = (state: string) => {
		measure(`${name}${state}: update after a letter`, 2, () => {
			update(new Range(line, 20, line, 20), 'x');
			update(new Range(line, 20, line, 21), '');
		});
		measure(`${name}${state}: update after a line`, 2, () => {
			update(new Range(line, 1, line, 1), '\n');
			update(new Range(line, 1, line + 1, 1), '');
		});
	};
	update(new Range(line, 1, line, 1), '');
	measureEdits('');
	measure(`${name}: fold all and unfold`, 2, () => {
		setCollapseStateLevelsDown(model, true);
		setCollapseStateLevelsDown(model, false);
	});
	measure(`${name}: fold one and unfold`, 2, () => {
		toggleCollapseState(model, 1, [line]);
		toggleCollapseState(model, 1, [line]);
	});
	setCollapseStateLevelsDown(model, true);
	measureEdits(', all folded');
	check(`hidden in ${name}`, hidden.hiddenRanges.length);
	hidden.dispose();
	model.dispose();
}

for (const markers of [undefined, { start: /^\s*\/\/\s*#?region\b/, end: /^\s*\/\/\s*#?endregion\b/ }]) {
	const service = createTwoLanguages([{}, {}]);
	for (const lines of [1000, 100000]) {
		const content: string[] = [];
		for (let i = 0; i < lines; i += 10) {
			content.push(`class Name${i} {`, `    method${i}(a, b) {`, `        if (a > ${i}) {`, `            const someValue${i} = compute_it(${i * 7919 % 10007});`, '        }', `        return "some text that is a bit longer ${i}";`, '    }', '', `    field${i} = 1;`, '}');
		}
		const model = createModel(content.join('\n'), service, { languages: twoLanguageNames });
		const compute = () => computeRanges(model, false, markers, limit);
		const name = `${lines} lines${markers ? ' with markers' : ''}`;
		measure(`${name}: anew`, 1, () => compute());
		const line = Math.floor(lines / 2) + 4;
		const edit = (range: Range, text: string) => {
			model.applyEdits([{ range, text }]);
			compute();
		};
		measure(`${name}: after a letter`, 2, () => {
			edit(new Range(line, 20, line, 20), 'x');
			edit(new Range(line, 20, line, 21), '');
		});
		measure(`${name}: after a line`, 2, () => {
			edit(new Range(line, 1, line, 1), '\n');
			edit(new Range(line, 1, line + 1, 1), '');
		});
		const regions = compute();
		check(`regions in ${name}`, regions.length);
		const last = regions.length - 1;
		check(`the last one in ${name}`, `[ -] ${regions.getStartLineNumber(last)}/${regions.getEndLineNumber(last)}`);
		if (!markers) {
			for (const most of lines > 5000 ? [5000, 65000] : [5000]) {
				measureModel(`${lines} lines, at most ${most}`, model, most);
			}
		}
		model.dispose();
	}
}
