import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { IDisposable, toDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { URI } from '../../upstream/src/vs/base/common/uri.js';
import { IUndoRedoElement, IResourceUndoRedoElement, ResourceEditStackSnapshot, UndoRedoElementType, UndoRedoGroup, UndoRedoSource } from '../../upstream/src/vs/platform/undoRedo/common/undoRedo.js';
import { UndoRedoService } from '../../upstream/src/vs/platform/undoRedo/common/undoRedoService.js';

type Operation = [string, ...number[]];

export async function undoRedo(operations: Operation[]): Promise<unknown> {
	const log: unknown[] = [];
	const unexpectedErrorHandler = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(() => log.push('unexpected'));
	try {
		await run(operations, log);
		return log;
	} finally {
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
	}
}

class Thrown extends Error { }

/** Runs all that does not wait for an operation `end`. */
const settle = () => new Promise(resolve => setImmediate(resolve));

/**
 * Ends the undo and redo that upstream tries again without end, as the port does.
 *
 * This only decides whether a call is one of the two endless cases of
 * port/notes/platform.md. Then it lets upstream take the element for one that
 * cannot be split, or drop what the file could redo instead of trying again.
 * Every other call is upstream's own. So this comparison proves nothing about
 * these two cases: the Dart tests do.
 */
function endRetries(service: any): void {
	const { _tryToSplitAndUndo: undo, _tryToSplitAndRedo: redo } = service;

	const isStuck = (element: any, ignoreResources: any, next: unknown) => element.canSplit() && ignoreResources && next === element
		&& element.strResources.every((key: string) => ignoreResources.has(key));

	const callWith = (object: any, name: string, replacement: Function, call: () => unknown) => {
		object[name] = replacement;
		try {
			return call();
		} finally {
			// The method of the class again.
			delete object[name];
		}
	};

	service._tryToSplitAndUndo = (key: string, element: any, ...rest: unknown[]) => {
		const call = () => undo.call(service, key, element, ...rest);
		const next = service._editStacks.get(key)?.getClosestPastElement();
		return isStuck(element, rest[0], next) && service._isPartOfUndoGroup(element)
			? callWith(element, 'canSplit', () => false, call)
			: call();
	};

	service._tryToSplitAndRedo = (key: string, element: any, ...rest: unknown[]) => {
		const call = () => redo.call(service, key, element, ...rest);
		const next = service._editStacks.get(key)?.getClosestFutureElement();
		if (element.canSplit() && next === element && element.removedResources?.has(key)) {
			return callWith(service, '_redo', () => {
				const editStack = service._editStacks.get(key);
				editStack._future = [];
				editStack.versionId++;
			}, call);
		}
		return isStuck(element, rest[0], next)
			? callWith(element, 'canSplit', () => false, call)
			: call();
	};
}

async function run(operations: Operation[], log: unknown[]): Promise<void> {
	const resources = ['file:///dir/a', 'test:/b', 'test:/c'].map(text => URI.parse(text));
	const groups = [new UndoRedoGroup(), new UndoRedoGroup()];
	const sources = [new UndoRedoSource(), new UndoRedoSource()];
	const snapshots: ResourceEditStackSnapshot[] = [];
	const open: ((choice: number) => void)[] = [];
	let computer: IDisposable | undefined;
	let elements = 0;
	let done = 0;
	let failed = 0;

	const wait = <T>(result: (choice: number) => T, fails = false) => new Promise<T>((resolve, reject) => {
		open.push(choice => fails ? reject(new Thrown()) : resolve(result(choice)));
	});

	const dialogs = {
		async confirm({ message, primaryButton, cancelButton }: any) {
			log.push([message, primaryButton, cancelButton]);
			return { confirmed: await wait(choice => choice !== 2) };
		},
		async prompt({ message, buttons, cancelButton }: any) {
			log.push([message, ...buttons.map((button: any) => button.label)]);
			return { result: await wait(choice => (choice === 2 ? cancelButton : buttons[choice]).run()) };
		},
	};
	const notifications = {
		warn: (message: string) => log.push(message),
		error: (error: unknown) => log.push(error instanceof Thrown ? 'error' : 'other'),
	};
	const service = new UndoRedoService(dialogs as any, notifications as any);
	endRetries(service);

	const logResult = (result: Promise<void> | void) => {
		if (result) {
			log.push('future');
			result.then(() => done++, () => failed++);
		}
	};

	const act = (name: string, label: string, mode: number): Promise<void> | void => {
		log.push([name, label]);
		switch (mode) {
			case 1: return wait(() => { });
			case 2: throw new Thrown();
			case 3: return wait(() => { }, true);
			case 4: return logResult(service.undo(resources[0]));
			case 5: return logResult(service.redo(resources[1]));
		}
	};

	const prepareElement = (label: string, mode: number): Promise<IDisposable> | IDisposable | void => {
		log.push(['prepare', label]);
		const cleanup = toDisposable(() => log.push(['cleanup', label]));
		switch (mode) {
			case 1: return cleanup;
			case 2: return wait(() => cleanup);
			case 3: throw new Thrown();
			case 4: return wait(() => cleanup, true);
		}
	};

	const createElement = (label: string, resource: URI, confirmBeforeUndo: boolean, mode: number): IResourceUndoRedoElement => ({
		type: UndoRedoElementType.Resource,
		resource, label, confirmBeforeUndo, code: 'code',
		undo: () => act('undo', label, mode),
		redo: () => act('redo', label, mode),
	});

	const push = ([bits, workspace, group, source, confirm, split, prepare, mode]: number[]) => {
		const label = `e${'x'.repeat(elements++ % 3)}${elements}`;
		const affected = resources.filter((_, i) => bits & (1 << i));
		const element: IUndoRedoElement = workspace === 0 && affected.length === 1
			? createElement(label, affected[0], confirm === 0, mode)
			: {
				...createElement(label, affected[0], confirm === 0, mode),
				type: UndoRedoElementType.Workspace,
				resources: affected,
				prepareUndoRedo: () => prepareElement(label, prepare),
				...(split === 1 ? {
					split: () => affected.slice(mode === 1 ? 1 : 0).map(
						resource => createElement(`${label}${resource.path}`, resource, false, 0)),
				} : {}),
			};
		service.pushElement(
			element,
			group < 0 ? undefined : groups[group % 2],
			source < 0 ? undefined : sources[source % 2],
		);
	};

	const apply = ([name, ...args]: Operation) => {
		const i = args[0];
		switch (name) {
			case 'push': push(args); break;
			case 'undo': logResult(service.undo(resources[i])); break;
			case 'redo': logResult(service.redo(resources[i])); break;
			case 'undoSource': logResult(service.undo(sources[i])); break;
			case 'redoSource': logResult(service.redo(sources[i])); break;
			case 'end': open.shift()?.(i); break;
			case 'remove': service.removeElements(resources[i]); break;
			case 'snapshot':
				snapshots.push(service.createSnapshot(resources[i]));
				log.push(snapshots[snapshots.length - 1].elements.length);
				break;
			case 'restore':
				if (i < snapshots.length) {
					service.restoreSnapshot(snapshots[i]);
				}
				break;
			case 'valid':
				service.setElementsValidFlag(resources[i], args[2] === 0, element => element.label.length % 3 !== args[1]);
				break;
			case 'computer':
				computer?.dispose();
				computer = i === 0 ? undefined : service.registerUriComparisonKeyComputer('test', { getComparisonKey: () => 'shared' });
				break;
		}
	};

	const logState = () => log.push([
		done,
		failed,
		...resources.flatMap(resource => {
			const { past, future } = service.getElements(resource);
			return [
				service.canUndo(resource),
				service.canRedo(resource),
				service.hasElements(resource),
				service.getLastElement(resource)?.label ?? null,
				past.map(element => element.label),
				future.map(element => element.label),
			];
		}),
		...sources.flatMap(source => [service.canUndo(source), service.canRedo(source)]),
	]);

	for (const operation of operations) {
		try {
			apply(operation);
		} catch {
			log.push('threw');
		}
		await settle();
		logState();
	}
	for (let i = 0; i < 30 && open.length > 0; i++) {
		open.shift()!(0);
		await settle();
	}
	logState();
}
