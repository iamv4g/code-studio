import { createEventDeliveryQueue, Emitter, Event, ListenerLeakError, ListenerRefusalError, PauseableEmitter } from '../../upstream/src/vs/base/common/event.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { IDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';

type Operation = [number, number, number];
type Options = { isShared: boolean; kind: number; threshold: number; name: string; callbacks: (number | null)[] };

class Thrown { }

export function event({ emitters, programs, operations }: { emitters: Options[]; programs: Operation[][]; operations: Operation[] }): unknown {
	const { log: consoleLog, warn } = console;
	const unexpectedErrorHandler = errorHandler.getUnexpectedErrorHandler();
	console.log = console.warn = () => { };
	try {
		const run = new Run(emitters, programs);
		errorHandler.setUnexpectedErrorHandler(() => run.log.push('unexpected'));
		operations.forEach(operation => run.apply(operation));
		return run.log;
	} finally {
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
		console.log = consoleLog;
		console.warn = warn;
	}
}

class Run {
	readonly log: unknown[] = [];
	private readonly _queue = createEventDeliveryQueue();
	private readonly _listeners: IDisposable[] = [];
	private _depth = 0;
	private _calls = 0;
	private readonly _emitters: Emitter<number>[];
	private readonly _filtered: Event<number>[];

	constructor(emitters: Options[], private readonly _programs: Operation[][]) {
		this._emitters = emitters.map((options, i) => this._create(i, options));
		this._filtered = this._emitters.map(emitter => Event.filter(emitter.event, e => e % 2 === 0));
	}

	private _create(id: number, { isShared, kind, threshold, name, callbacks }: Options): Emitter<number> {
		const note = (index: number, what: string) => () => {
			this.log.push(`${what} ${id} ${this._emitters[id].hasListeners()}`);
			this._runProgram(callbacks[index]);
		};
		const onListenerError = (error: unknown) => {
			if (error instanceof ListenerLeakError) {
				this.log.push([
					error instanceof ListenerRefusalError,
					error.listenerCount,
					// The rest depends on the stack traces.
					error.details.split(/MOST|HINT/)[0],
					error.message.split(', ')[0],
				]);
			} else {
				this.log.push(error instanceof Thrown ? 'thrown' : 'error');
			}
			this._runProgram(callbacks[5]);
		};
		const deliveryQueue = isShared ? this._queue : undefined;
		if (kind === 3) {
			return new PauseableEmitter({ merge: events => events.reduce((a, b) => a + b), onListenerError, deliveryQueue });
		}
		return new (kind < 2 ? Emitter : PauseableEmitter)<number>({
			onWillAddFirstListener: note(0, 'will add first'),
			onDidAddFirstListener: note(1, 'did add first'),
			onDidAddListener: note(2, 'did add'),
			onDidRemoveLastListener: note(3, 'did remove last'),
			onWillRemoveListener: note(4, 'will remove'),
			onListenerError,
			leakWarningThreshold: threshold,
			leakWarningName: name,
			deliveryQueue,
		});
	}

	private _runProgram(program: number | null): void {
		if (program === null || this._depth > 3 || this._calls++ > 40) {
			return;
		}
		this._depth++;
		try {
			this._programs[program].forEach(operation => this._apply(operation));
		} finally {
			this._depth--;
		}
	}

	private _listener(program: number): (event: number | undefined) => void {
		const id = this._listeners.length;
		return event => {
			this.log.push([id, event ?? null]);
			this._runProgram(program);
		};
	}

	apply(operation: Operation): void {
		try {
			this._apply(operation);
		} catch (error) {
			this.log.push(error instanceof Thrown ? 'thrown to the caller' : 'error to the caller');
		}
	}

	private _apply([action, i, j]: Operation): void {
		const emitter = this._emitters[i];
		const listen = (event: Event<number>) => {
			const listener = this._listener(j);
			this._listeners.push(event(listener));
		};
		switch (action) {
			case 0: case 1: case 2: case 3: case 4:
				emitter.fire(j);
				break;
			case 5: case 6: case 7: case 8: case 9:
				listen(emitter.event);
				break;
			case 10: case 11: case 12:
				this._listeners[j]?.dispose();
				break;
			case 13:
				this._listeners.at(-1)?.dispose();
				break;
			case 14:
				if (j < 2) {
					emitter.dispose();
				}
				break;
			case 15:
				if (emitter instanceof PauseableEmitter) {
					emitter.pause();
					this.log.push(emitter.isPaused);
				}
				break;
			case 16:
				if (emitter instanceof PauseableEmitter) {
					emitter.resume();
					this.log.push(emitter.isPaused);
				}
				break;
			case 17:
				if (this._depth > 0) {
					throw new Thrown();
				}
				break;
			case 18:
				listen(Event.once(emitter.event));
				break;
			case 19:
				listen(this._filtered[i]);
				break;
			case 20:
				listen(Event.any(emitter.event, this._emitters[j % 3].event, Event.None));
				break;
			case 21:
				listen(Event.chain(emitter.event, $ => $
					.map(e => Math.floor(e / 2))
					.latch()
					.filter(e => e !== j)
					.reduce<number>((last, e) => (last ?? 0) + e)
					.forEach(e => this.log.push(`chain ${e}`))));
				break;
			case 22: {
				const listener = this._listener(j);
				this._listeners.push(Event.runAndSubscribe(emitter.event, listener, (j < 4 ? j : undefined) as number));
				break;
			}
			default:
				this.log.push(this._emitters.map(emitter => emitter.hasListeners()));
		}
	}
}
