import { URI } from '../../upstream/src/vs/base/common/uri.js';
import { compressConsecutiveTextChanges, TextChange } from '../../upstream/src/vs/editor/common/core/textChange.js';
import { IResourceUndoRedoElement, UndoRedoElementType } from '../../upstream/src/vs/platform/undoRedo/common/undoRedo.js';
import { UndoRedoService } from '../../upstream/src/vs/platform/undoRedo/common/undoRedoService.js';
import { check, keep, measure } from './measure.js';

let calls = 0;

class Element implements IResourceUndoRedoElement {
	readonly type = UndoRedoElementType.Resource;
	readonly label = 'typing';
	readonly code = 'typing';
	readonly confirmBeforeUndo = false;

	constructor(readonly resource: URI) { }

	undo(): void { calls++; }

	redo(): void { calls++; }
}

const fail = () => { throw new Error('Nothing has to be asked'); };
const resource = URI.parse('file:///home/user/project/lib/main.dart');
let sum = 0;
for (const count of [10, 1000]) {
	const services = 1000 / count;
	const elements = Array.from({ length: count }, () => new Element(resource));
	const create = () => {
		// eslint-disable-next-line @typescript-eslint/no-explicit-any
		const service = new UndoRedoService({ confirm: fail, prompt: fail } as any, { warn: fail, error: fail } as any);
		for (const element of elements) {
			service.pushElement(element);
		}
		return service;
	};

	measure(`${count} elements: push`, 1000, () => {
		for (let i = 0; i < services; i++) {
			sum += create().canUndo(resource) ? 1 : 0;
		}
	});
	const service = create();
	measure(`${count} elements: undo all and redo all`, 2000, () => {
		for (let i = 0; i < services; i++) {
			while (service.canUndo(resource)) {
				service.undo(resource);
			}
			while (service.canRedo(resource)) {
				service.redo(resource);
			}
		}
	});
	measure(`${count} elements: get the last one`, 1000, () => {
		for (let i = 0; i < 1000; i++) {
			sum += service.getLastElement(resource) === null ? 0 : 1;
		}
	});
}

for (const count of [10, 1000]) {
	const words = 1000 / count;
	const type = () => {
		let changes = [new TextChange(100, '', 100, 'x')];
		for (let i = 1; i < count; i++) {
			changes = compressConsecutiveTextChanges(changes, [new TextChange(100 + i, '', 100 + i, 'x')]);
		}
		return changes;
	};
	measure(`type ${count} characters into one change`, 1000, () => {
		for (let i = 0; i < words; i++) {
			sum += type()[0].newLength;
		}
	});
}
for (const count of [10, 1000]) {
	let random = 1;
	const edits = Array.from({ length: count }, () => {
		random = random * 48271 % 2147483647;
		return new TextChange(random % 1000000, '', random % 1000000, 'x');
	});
	measure(`edit ${count} scattered places in one element`, count, () => {
		let changes: TextChange[] | null = null;
		for (const edit of edits) {
			changes = compressConsecutiveTextChanges(changes, [edit]);
		}
		sum += changes!.length;
	});
}
const indices = Array.from({ length: 1000 }, (_, i) => i);
const format = indices.map(i => new TextChange(40 * i, '\t', 41 * i, '  '));
const next = indices.map(i => new TextChange(41 * i + 20, 'a', 41 * i + 20, 'b'));
measure('join 1000 changes with 1000 others', 1000, () => {
	sum += compressConsecutiveTextChanges(format, next).length;
});
const bytes = new Uint8Array(format.reduce((size, change) => size + change.writeSize(), 0));
measure('write 1000 changes and read them', 1000, () => {
	let offset = 0;
	for (const change of format) {
		offset = change.write(bytes, offset);
	}
	const read: TextChange[] = [];
	for (let offset = 0; offset < bytes.length;) {
		offset = TextChange.read(bytes, offset, read);
	}
	for (const change of read) {
		sum += change.newLength;
	}
});
keep(sum + calls);
check('changes', compressConsecutiveTextChanges(format, next).map(change => change.toString()).join('').length);
