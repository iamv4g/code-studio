import { Event } from '../../upstream/src/vs/base/common/event.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { EncodedTokenizationResult, IBackgroundTokenizationStore, IState, TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { ILanguageConfigurationService, ResolvedLanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { BracketPairsTextModelPart } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsImpl.js';
import { IModelDecoration } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { HorizontalGuidesState } from '../../upstream/src/vs/editor/common/textModelGuides.js';
import { IInstantiationService } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { UndoRedoService } from '../../upstream/src/vs/platform/undoRedo/common/undoRedoService.js';
import { check, keep, measure } from './measure.js';

const block = [
	'  function name(a, b) {',
	'    if (a[0] === b) {',
	'      call({ x: [1, 2], y: b }, 3);',
	'',
	'      const value = a.map(x => x + 1);',
	'    } else {',
	'      return b(a);',
	'    }',
	'    call(value);',
	'  }',
];

const state: IState = { clone: () => state, equals: () => true };
let store: IBackgroundTokenizationStore;
TokenizationRegistry.register('l1', {
	getInitialState: () => state,
	createBackgroundTokenizer: (_, backgroundStore) => {
		store = backgroundStore;
		return { requestTokens: () => { }, reportMismatchingTokens: () => { }, dispose: () => { } };
	},
	tokenize: undefined!,
	tokenizeEncoded: line => {
		const tokens = new Uint32Array(2 * (line.length + 7 >> 3));
		for (let i = 0; i < tokens.length; i += 2) {
			tokens[i] = 4 * i;
			tokens[i + 1] = 1 | 1 << 10 | (1 + i) << 15;
		}
		return new EncodedTokenizationResult(tokens, [], state);
	},
});

const configuration = new ResolvedLanguageConfiguration('l1', { brackets: [['{', '}'], ['[', ']'], ['(', ')']] });
const configurations = { onDidChange: Event.None, getLanguageConfiguration: () => configuration } as unknown as ILanguageConfigurationService;
const languageService = {
	languageIdCodec: { encodeLanguageId: (id: string) => Number(id.substring(1)), decodeLanguageId: (id: number) => `l${id}` },
	requestRichLanguageFeatures: () => { },
} as unknown as ILanguageService;
const instantiationService = {
	createInstance: (constructor: any, ...args: unknown[]) =>
		new constructor(...args, languageService, configurations, instantiationService, { supportsLanguage: () => false }),
} as unknown as IInstantiationService;

const create = (text: string, languageId: string) => new TextModel(text, languageId, {
	tabSize: 2,
	indentSize: 'tabSize',
	insertSpaces: true,
	detectIndentation: false,
	trimAutoWhitespace: true,
	defaultEOL: 1,
	isForSimpleWidget: false,
	largeFileOptimizations: true,
	bracketPairColorizationOptions: { enabled: false, independentColorPoolPerBracketType: false },
}, null, new UndoRedoService({} as any, {} as any), languageService, configurations, instantiationService);

for (const lines of [100, 10000, 100000]) {
	const text = ['namespace x {', ...Array.from({ length: lines - 2 }, (_, i) => i < lines - 10 ? block[i % 10] : '  call(value);'), '}'].join('\n');
	const name = `${lines} lines`;
	const plain = create(text, 'l2');
	const model = create(text, 'l1');
	model.tokenization.forceTokenization(lines);
	store!.backgroundTokenizationFinished();

	const build = (model: TextModel, i: number) => {
		// New options make a new tree.
		model.updateOptions({ tabSize: 2 + i % 2 });
		return model.bracketPairs.findNextBracket(new Position(1, 1))!.range.startColumn;
	};
	measure(`${name}: make the tree without tokens, for each line`, lines, i => keep(build(plain, i)));
	measure(`${name}: make the tree with tokens, for each line`, lines, i => keep(build(model, i)));
	model.updateOptions({ tabSize: 2 });

	const middle = Math.floor(lines / 20) * 10 + 4;
	const first = Math.max(1, middle - 25);
	const last = first + 49;
	const visible = new Range(first, 1, last, model.getLineMaxColumn(last));
	const brackets = model.bracketPairs;
	const guides = model.guides;
	const position = new Position(middle, 13);

	const readBrackets = () => {
		let count = 0;
		brackets.getBracketsInRange(visible).toArray().forEach(bracket => { count += bracket.nestingLevel + bracket.range.startColumn; });
		return count;
	};
	// The last line is not counted: the port has guides there that upstream leaves out, see port/notes/model.md.
	const readGuides = () => {
		const lines = guides.getLinesBracketGuides(first, last, position, {
			includeInactive: true, horizontalGuides: HorizontalGuidesState.EnabledForActive, highlightActive: true,
		});
		let count = 0;
		for (let i = 0; i < lines.length - 1; i++) {
			count += lines[i].length;
		}
		return count;
	};

	for (const [action, isRead] of [['type and delete a character', false], ['type, delete and read the brackets', true]] as const) {
		measure(`${name}: ${action}`, 20, () => {
			for (let i = 0; i < 10; i++) {
				for (const [range, text] of [[new Range(middle, 13, middle, 13), '('], [new Range(middle, 13, middle, 14), '']] as const) {
					model.applyEdits([{ range, text }]);
					if (isRead) {
						keep(readBrackets());
					}
				}
			}
		});
		keep(readBrackets());
	}
	measure(`${name}: the brackets of 50 lines`, 1, () => keep(readBrackets()));
	measure(`${name}: the pairs of 50 lines`, 1, () => keep(brackets.getBracketPairsInRange(visible).toArray().length));
	measure(`${name}: match a bracket`, 1, () => keep(brackets.matchBracket(position)![0].startColumn));
	measure(`${name}: the brackets around a position`, 1, () => keep(brackets.findEnclosingBrackets(position)![0].startColumn));
	measure(`${name}: the next and the last bracket`, 2, () => {
		keep(brackets.findNextBracket(position)!.range.startColumn);
		keep(brackets.findPrevBracket(position)!.range.startColumn);
	});
	measure(`${name}: the guides of the indentation of 50 lines`, 1, () => keep(guides.getLinesIndentGuides(first, last).length));
	measure(`${name}: the active guide of the indentation`, 1, () => keep(guides.getActiveIndentGuide(middle, first, last).indent));
	measure(`${name}: the guides of the brackets of 50 lines`, 1, () => keep(readGuides()));

	const limited = new BracketPairsTextModelPart(model, configurations);
	Object.defineProperty(limited, 'canBuildAST', { get: () => false });
	measure(`${name}: match a bracket without a tree, for each line`, lines, () => keep(limited.matchBracket(new Position(1, 13))![1].startLineNumber));
	measure(`${name}: the brackets around, without a tree`, 1, () => keep(limited.findEnclosingBrackets(position)![0].startColumn));

	model.updateOptions({ bracketColorizationOptions: { enabled: true, independentColorPoolPerBracketType: false } });
	const readColorsOf = (decorations: IModelDecoration[]) => {
		let count = 0;
		for (const decoration of decorations) {
			count += decoration.range.startColumn + decoration.options.inlineClassName!.length;
		}
		return count;
	};
	// As a view reads what it shows.
	const readColors = () => readColorsOf(model.getDecorationsInRange(visible));
	// As a hover reads the line below it.
	const readColorsByLine = () => {
		let count = 0;
		for (let line = first; line <= last; line++) {
			count += readColorsOf(model.getLineDecorations(line));
		}
		return count;
	};
	keep(readColors() + readColorsByLine());
	measure(`${name}: the colors of the brackets of 50 lines`, 1, () => keep(readColors()));
	measure(`${name}: the colors of the brackets of 50 lines, line by line`, 1, () => keep(readColorsByLine()));

	check(name, [
		readColors(),
		readColorsByLine(),
		readBrackets(),
		readGuides(),
		brackets.getBracketPairsInRange(visible).toArray().length,
		brackets.matchBracket(position)![1],
		brackets.findEnclosingBrackets(position)![0],
		limited.matchBracket(new Position(1, 13))![1],
		limited.findEnclosingBrackets(position)![0],
		guides.getLinesIndentGuides(first, last).reduce((a, b) => a + b),
		guides.getActiveIndentGuide(middle, first, last).startLineNumber,
	].join(' '));
}
