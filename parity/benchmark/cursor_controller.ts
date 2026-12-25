import { IdentityCoordinatesConverter } from '../../upstream/src/vs/editor/common/coordinatesConverter.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorsController } from '../../upstream/src/vs/editor/common/cursor/cursor.js';
import { DeleteOperations } from '../../upstream/src/vs/editor/common/cursor/cursorDeleteOperations.js';
import { CursorConfiguration, EditOperationType } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ICommand } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { ViewModelEventsCollector } from '../../upstream/src/vs/editor/common/viewModelEventDispatcher.js';
import { computeOptions, createModel } from '../upstream/cursorSetup.js';
import { createTwoLanguages, indentationLanguages, twoLanguageNames, twoLanguagesTokenizer } from '../upstream/indentation.js';
import { check, measure } from './measure.js';

/** As much of a view model as the cursors need, with the text as it is. */
class Editor {
	readonly cursors: CursorsController;
	eventCount = 0;
	private collector: ViewModelEventsCollector | null = null;

	constructor(private readonly model: TextModel, private readonly config: CursorConfiguration) {
		this.cursors = new CursorsController(model, model, new IdentityCoordinatesConverter(model), config);
		this.cursors.setHasFocus(true);
		model.registerViewModel({
			onDidChangeContentOrInjectedText: () => { },
			emitContentChangeEvent: (event: any) => this.collect(events => this.cursors.onModelContentChanged(events, event)),
		} as any);
	}

	private collect(callback: (events: ViewModelEventsCollector) => void): void {
		if (this.collector) {
			callback(this.collector);
			return;
		}
		const collector = this.collector = new ViewModelEventsCollector();
		callback(collector);
		this.collector = null;
		this.eventCount += collector.viewEvents.length + collector.outgoingEvents.length;
	}

	/** The view shows the lines of the cursors. */
	private show(): void {
		for (const selection of this.cursors.getSelections()) {
			this.model.tokenization.forceTokenization(selection.positionLineNumber);
		}
	}

	select(selections: Selection[]): void {
		this.collect(events => this.cursors.setSelections(events, 'api', selections, CursorChangeReason.Explicit));
	}

	type(text: string): void {
		this.collect(events => this.cursors.type(events, text, 'keyboard'));
		this.show();
	}

	deleteLeft(): void {
		const [shouldPushStackElementBefore, commands] = DeleteOperations.deleteLeft(this.cursors.getPrevEditOperationType(), this.config, this.model, this.cursors.getSelections(), this.cursors.getAutoClosedCharacters());
		if (shouldPushStackElementBefore) {
			this.model.pushStackElement();
		}
		this.collect(events => this.cursors.executeCommands(events, commands as ICommand[], 'delete'));
		this.cursors.setPrevEditOperationType(EditOperationType.DeletingLeft);
		this.show();
	}
}

TokenizationRegistry.register(twoLanguageNames[0], twoLanguagesTokenizer);
for (const lines of [100, 100000]) {
	const configurations = createTwoLanguages(indentationLanguages);
	const text: string[] = [];
	for (let i = 0; i < lines; i += 5) {
		text.push(
			`function f${i}(a, b) {`,
			`    if (a > ${i}) {`,
			`        const value${i} = compute(${i * 7919 % 10007}, "text");`,
			'    }',
			'}',
		);
	}
	const model = createModel(text.join('\n'), configurations, { languages: twoLanguageNames });
	model.tokenization.forceTokenization(model.getLineCount());
	const editor = new Editor(model, new CursorConfiguration(twoLanguageNames[0], model.getOptions(), { options: computeOptions({}) } as any, configurations));

	for (const count of lines > 5000 ? [1, 1000] : [1]) {
		const first = Math.floor(lines / 10) * 5 - Math.floor(count / 2) * 5 + 3;
		const start: Selection[] = [];
		for (let line = first; line < first + count * 5; line += 5) {
			start.push(Selection.fromPositions(new Position(line, model.getLineMaxColumn(line))));
		}

		/** Runs `keys` keys from `start` and takes all back. */
		const row = (name: string, keys: number, run: () => void) => measure(`${lines} lines, ${count} cursors: ${name}`, keys * count, () => {
			editor.select(start);
			run();
			while (model.canUndo()) {
				model.undo();
			}
		});

		row('type a letter', 20, () => {
			for (const letter of 'abcdefghijklmnopqrst') {
				editor.type(letter);
			}
		});
		row('type a pair', 2, () => {
			editor.type('(');
			editor.type(')');
		});
		row('Enter and a letter', 4, () => {
			for (const key of ['\n', 'a', '\n', 'a']) {
				editor.type(key);
			}
		});
		row('delete a character', 20, () => {
			for (let i = 0; i < 20; i++) {
				editor.deleteLeft();
			}
		});
	}
	check(`${lines} lines`, model.getValueLength());
	check(`${lines} lines: events`, editor.eventCount > 0 ? 1 : 0);
	editor.cursors.dispose();
	model.dispose();
}
