import '../upstream/browserStandIns.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { computeRanges } from '../../upstream/src/vs/editor/contrib/folding/browser/indentRangeProvider.js';
import { createModel } from '../upstream/cursorSetup.js';
import { createTwoLanguages, twoLanguageNames } from '../upstream/indentation.js';
import { check, measure } from './measure.js';

const limit = { limit: 5000, update: () => { } };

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
		model.dispose();
	}
}
