import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { ILanguageConfigurationService, ResolvedLanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { ModelDecorationOptions, TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { Event } from '../../upstream/src/vs/base/common/event.js';
import { IInstantiationService } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { UndoRedoService } from '../../upstream/src/vs/platform/undoRedo/common/undoRedoService.js';
import { check, keep, measure } from './measure.js';

const languageService = {
	languageIdCodec: { encodeLanguageId: () => 1, decodeLanguageId: () => 'plaintext' },
	requestRichLanguageFeatures: () => { },
} as unknown as ILanguageService;
const configuration = new ResolvedLanguageConfiguration('plaintext', {});
const configurations = {
	onDidChange: Event.None,
	getLanguageConfiguration: () => configuration,
} as unknown as ILanguageConfigurationService;
const instantiationService = {
	// eslint-disable-next-line @typescript-eslint/no-explicit-any
	createInstance: (constructor: any, ...args: unknown[]) =>
		new constructor(...args, languageService, configurations, instantiationService, { supportsLanguage: () => false }),
} as unknown as IInstantiationService;

for (const lines of [100, 10000]) {
	const text = Array.from({ length: lines }, (_, i) => `  const value${i} = compute(${i * 7919 % 10007}, "text");`).join('\n');
	let sum = 0;
	const vietnamese = Array.from({ length: lines }, (_, i) => i % 10 === 0
		? `  // Tính tổng các giá trị ở đây, dòng ${i}`
		: `  const value${i} = compute(${i * 7919 % 10007}, "text");`).join('\n');
	const create = (source = text) => {
		const model = new TextModel(source, 'plaintext', {
			...TextModel.DEFAULT_CREATION_OPTIONS,
			detectIndentation: false,
			isForSimpleWidget: false,
			largeFileOptimizations: true,
			bracketPairColorizationOptions: { enabled: false, independentColorPoolPerBracketType: false },
			// eslint-disable-next-line @typescript-eslint/no-explicit-any
		}, null, new UndoRedoService({} as any, {} as any), languageService, configurations, instantiationService);
		model.onDidChangeContent(event => sum += event.changes.length);
		return model;
	};
	let model = create();
	const middle = lines / 2;
	const name = `${lines} lines`;

	const type = (count: number, texts = ['x'], withInputMethod = false) => {
		let column = 10;
		for (let i = 0; i < count; i++) {
			const replaced = withInputMethod && i % 2 === 1 ? 1 : 0;
			model.pushEditOperations(
				[new Selection(middle, column, middle, column)],
				[{ range: new Range(middle, column - replaced, middle, column), text: texts[i % texts.length], forceMoveMarkers: true }],
				inverse => inverse.map(({ range }) => new Selection(range.endLineNumber, range.endColumn, range.endLineNumber, range.endColumn)),
			);
			column += 1 - replaced;
		}
	};

	measure(`${name}: type 100 characters and undo them`, 100, i => {
		if (i % 100 === 0) {
			model = create();
		}
		type(100);
		model.pushStackElement();
		model.undo();
	});
	const letters = 'Tiếng Việt đẹp và dễ đọc. '.split('');
	const typeAndUndo = (label: string, ...options: [string[]?, boolean?]) => measure(`${name}: ${label}`, 100, i => {
		if (i % 100 === 0) {
			model = create(vietnamese);
		}
		type(100, ...options);
		model.pushStackElement();
		model.undo();
	});
	typeAndUndo('type 100 characters among Vietnamese and undo');
	typeAndUndo('type 100 Vietnamese characters and undo', letters);
	typeAndUndo('type with an input method 100 times and undo', ['e', 'ê', 'o', 'ộ'], true);
	model = create();
	type(7, ['e', 'ê', 'o', 'ộ'], true);
	check(`${name}: typed line`, model.getLineContent(middle));
	const everywhere: { range: Range; text: string }[] = [];
	for (let line = 1; line <= lines; line += lines / 100) {
		everywhere.push({ range: new Range(line, 3, line, 8), text: 'final' });
	}
	const back = everywhere.map(({ range }) => ({ range, text: 'const' }));
	measure(`${name}: edit in 100 places at once`, 200, i => {
		if (i % 100 === 0) {
			model = create();
		}
		model.applyEdits(everywhere);
		model.applyEdits(back);
	});
	model = create();
	measure(`${name}: word at a position`, 1000, i => {
		for (let j = 0; j < 1000; j++) {
			const line = (i + j * 7919) % lines + 1;
			sum += model.getWordAtPosition(new Position(line, 10))!.endColumn;
		}
	});

	const searches: [string, string, boolean, boolean, string | null][] = [
		['a text', 'compute', false, false, null],
		['a text, with the case', 'compute', false, true, null],
		['a text that is not there', 'zzz', false, true, null],
		['a whole word', 'const', false, true, ' ().,;="'],
		['\\bvalue\\d+\\b', '\\bvalue\\d+\\b', true, true, null],
		['compute\\(\\d+', 'compute\\(\\d+', true, true, null],
		['"[^"]*"', '"[^"]*"', true, true, null],
		['[a-z]+Q', '[a-z]+Q', true, true, null],
		[';\\n\\s+const', ';\\n\\s+const', true, true, null],
	];
	for (const [label, text, isRegex, matchCase, separators] of searches) {
		const find = () => model.findMatches(text, false, isRegex, matchCase, separators, false, 1 << 30).length;
		measure(`${name}: find ${label}, for each line`, lines, () => { sum += find(); });
		check(`${name}: find ${label}`, find());
	}
	measure(`${name}: find the next match`, 100, i => {
		for (let j = 0; j < 100; j++) {
			const line = (i + j * 7919) % (lines - 1) + 1;
			sum += model.findNextMatch('compute', new Position(line, 30), false, true, null, false)!.range.startLineNumber;
		}
	});

	const options = ModelDecorationOptions.register({ description: 'test' });
	const decorations = Array.from({ length: lines }, (_, i) => ({ range: new Range(i + 1, 9, i + 1, 14), options }));
	let ids = model.deltaDecorations([], decorations);
	measure(`${name}: replace all decorations`, lines, () => {
		ids = model.deltaDecorations(ids, decorations);
	});
	measure(`${name}: type and replace all decorations`, lines, i => {
		model.applyEdits([i % 2 === 0 ? { range: new Range(1, 1, 1, 1), text: 'x' } : { range: new Range(1, 1, 1, 2), text: '' }]);
		ids = model.deltaDecorations(ids, decorations);
	});
	measure(`${name}: decorations of a line`, 1000, i => {
		for (let j = 0; j < 1000; j++) {
			const line = (i + j * 7919) % lines + 1;
			sum += model.getLineDecorations(line).length;
		}
	});
	check(`${name}: decorations`, model.getDecorationRange(ids[ids.length - 1]));
	const some = decorations.slice(Math.max(0, middle - 500)).slice(0, 1000);
	for (const [amount, among] of [['1000', some], ['all', decorations]] as const) {
		measure(`${name}: type among ${amount} decorations and read 50 lines`, 100, i => {
			if (i % 100 === 0) {
				model = create();
				model.deltaDecorations([], among);
			}
			for (let i = 0; i < 100; i++) {
				type(1);
				sum += model.getLinesDecorations(middle - 25, middle + 24).length;
			}
			model.pushStackElement();
			model.undo();
		});
	}
	check(`${name}: text`, model.getValue().length);
	keep(sum);
}
