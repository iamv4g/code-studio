import { URI } from '../../upstream/src/vs/base/common/uri.js';
import { ISelection, Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { TextChange } from '../../upstream/src/vs/editor/common/core/textChange.js';
import { EndOfLineSequence, ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { MultiModelEditStackElement, SingleModelEditStackData, SingleModelEditStackElement } from '../../upstream/src/vs/editor/common/model/editStack.js';

type Selections = [number, number, number, number][] | null;

interface Operation {
	kind: number;
	single: boolean;
	model: number;
	after: Selections;
	crlf: boolean;
	version: number;
	changes: [number, string, string][];
}

const toSelections = (selections: Selections) => selections && selections.map(([a, b, c, d]) => new Selection(a, b, c, d));

function toChanges(input: [number, string, string][]): TextChange[] {
	const changes: TextChange[] = [];
	let oldEnd = 0;
	let newEnd = 0;
	for (const [gap, oldText, newText] of input) {
		const change = new TextChange(oldEnd + gap, oldText, newEnd + gap, newText);
		changes.push(change);
		oldEnd = change.oldEnd;
		newEnd = change.newEnd;
	}
	return changes;
}

const describeSelections = (selections: ISelection[] | null) => selections ? `[${selections.join(', ')}]` : 'null';

const describeData = (data: SingleModelEditStackData) => [
	data.beforeVersionId,
	data.afterVersionId,
	data.beforeEOL,
	data.afterEOL,
	describeSelections(data.beforeCursorState),
	describeSelections(data.afterCursorState),
	data.changes.join(', '),
];

function createModel(path: string, crlf: boolean, log: unknown[]): ITextModel {
	const uri = URI.from({ scheme: 'test', path });
	const apply = (name: string) => (changes: TextChange[], eol: EndOfLineSequence, version: number, selection: Selection[] | null) => {
		log.push([`${name} ${uri}`, changes.join(', '), eol, version, describeSelections(selection)]);
	};
	const model = {
		uri,
		getAlternativeVersionId: () => 1,
		getEOL: () => crlf ? '\r\n' : '\n',
		_applyUndo: apply('undo'),
		_applyRedo: apply('redo'),
	};
	return model as unknown as ITextModel;
}

export function editStack(input: { paths: string[]; crlf: boolean; before: Selections; operations: Operation[] }): unknown {
	const log: unknown[] = [];
	const before = toSelections(input.before);
	const models = input.paths.map(path => createModel(path, input.crlf, log));
	const singles = models.map(model => new SingleModelEditStackElement('label', 'code', model, before));
	const multi = new MultiModelEditStackElement('label', 'code', singles);

	const undoRedo = (body: () => void) => {
		try {
			body();
		} catch (error) {
			log.push((error as Error).message);
		}
	};

	for (const operation of input.operations) {
		const index = operation.model % models.length;
		const model = models[index];
		const element = operation.single ? singles[index] : multi;
		const data = SingleModelEditStackData.create(model, before);
		data.append(model, toChanges(operation.changes), operation.crlf ? EndOfLineSequence.CRLF : EndOfLineSequence.LF, operation.version, toSelections(operation.after));
		switch (operation.kind) {
			case 0: element.close(); break;
			case 1: element.open(); break;
			case 2: log.push(element.heapSize(model.uri)); break;
			case 3: element.setModel(model.uri); break;
			case 4: element.setModel(model); break;
			case 5: undoRedo(() => element.undo()); break;
			case 6: undoRedo(() => element.redo()); break;
			default:
				log.push(element.canAppend(model));
				element.append(model, data.changes, data.afterEOL, data.afterVersionId, data.afterCursorState);
		}
		log.push([
			`${element}`,
			multi.getMissingModels().map(uri => `${uri}`),
			Array.from(new Uint8Array(data.serialize())),
			describeData(SingleModelEditStackData.deserialize(data.serialize())),
		]);
	}
	return log;
}
