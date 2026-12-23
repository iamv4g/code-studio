import { Emitter, Event } from '../../upstream/src/vs/base/common/event.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { DisposableStore, IDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { MicrotaskDelay } from '../../upstream/src/vs/base/common/symbols.js';

type Operation = [number, number];
type Input = {
	delay: number | null;
	leading: boolean;
	flush: boolean;
	doesMergeThrow: boolean;
	programs: Operation[][];
	operations: Operation[];
};

export function debounce(input: Input): unknown {
	const log: unknown[] = [];
	const clock = new Clock();
	const global = globalThis as Record<string, unknown>;
	const { setTimeout, clearTimeout, queueMicrotask } = global;
	const unexpectedErrorHandler = errorHandler.getUnexpectedErrorHandler();
	try {
		global.setTimeout = (callback: () => void, delay: number) => clock.add(delay, callback);
		global.clearTimeout = (timer: Timer) => clock.remove(timer);
		global.queueMicrotask = (callback: () => void) => clock.microtasks.push(callback);
		errorHandler.setUnexpectedErrorHandler(() => log.push('unexpected'));
		run(input, clock, log);
		return log;
	} finally {
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
		Object.assign(global, { setTimeout, clearTimeout, queueMicrotask });
	}
}

function run({ delay, leading, flush, doesMergeThrow, programs, operations }: Input, clock: Clock, log: unknown[]): void {
	const emitter = new Emitter<number>();
	const store = new DisposableStore();
	const event = Event.debounce<number, number>(emitter.event, (last, e) => {
		if (doesMergeThrow && e === 3) {
			throw new Error();
		}
		return (last ?? 0) + e;
	}, delay ?? MicrotaskDelay, leading, flush, undefined, store);
	const listeners: (IDisposable | null)[] = [];
	let depth = 0;
	let calls = 0;

	const apply = ([action, i]: Operation) => {
		switch (action) {
			case 0: case 1: case 2: case 3: case 4: case 5:
				emitter.fire(i);
				break;
			case 6: case 7: case 8: {
				const id = listeners.length;
				listeners.push(null);
				listeners[id] = event(e => {
					log.push([id, e ?? null]);
					if (depth > 2 || calls++ > 30) {
						return;
					}
					depth++;
					programs[i % 4].forEach(apply);
					depth--;
				});
				break;
			}
			case 9: case 10:
				listeners[i]?.dispose();
				break;
			case 11: case 12:
				if (depth === 0) {
					clock.runMicrotasks();
				}
				break;
			case 13: case 14:
				if (depth === 0) {
					clock.advance(i);
				}
				break;
			default:
				if (i === 0) {
					store.dispose();
				}
		}
		log.push([emitter.hasListeners(), clock.timers.length]);
	};

	operations.forEach(apply);
	clock.runMicrotasks();
	clock.advance(9);
}

type Timer = { time: number; callback: () => void };

class Clock {
	private _now = 0;
	readonly timers: Timer[] = [];
	readonly microtasks: (() => void)[] = [];

	add(delay: number, callback: () => void): Timer {
		const timer = { time: this._now + delay, callback };
		// Behind those of the same time.
		const index = this.timers.findIndex(other => other.time > timer.time);
		this.timers.splice(index === -1 ? this.timers.length : index, 0, timer);
		return timer;
	}

	remove(timer: Timer): void {
		const index = this.timers.indexOf(timer);
		if (index !== -1) {
			this.timers.splice(index, 1);
		}
	}

	runMicrotasks(): void {
		while (this.microtasks.length) {
			this.microtasks.shift()!();
		}
	}

	advance(time: number): void {
		const end = this._now + time;
		while (this.timers.length && this.timers[0].time <= end) {
			const timer = this.timers.shift()!;
			this._now = timer.time;
			timer.callback();
			this.runMicrotasks();
		}
		this._now = end;
	}
}
