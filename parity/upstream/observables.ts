import { errorHandler, onBugIndicatingError, setUnexpectedErrorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Emitter, Event } from '../../upstream/src/vs/base/common/event.js';
import { IDisposable, toDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { Derived } from '../../upstream/src/vs/base/common/observableInternal/observables/derivedImpl.js';
import { KeepAliveObserver } from '../../upstream/src/vs/base/common/observableInternal/utils/utils.js';
import { autorun, autorunHandleChanges, derived, derivedHandleChanges, derivedOpts, IObservable, IObserver, IReader, ITransaction, keepObserved, observableFromEvent, observableSignal, observableSignalFromEvent, observableValue, recomputeInitiallyAndOnChange, recordChanges, runOnChange, transaction } from '../../upstream/src/vs/base/common/observable.js';

/**
 * When nobody observes a derived, the port ends the subscriptions of its
 * computation also if that throws, but not if it brought an observer. Upstream
 * does the opposite in both cases; port/notes/base.md has the reasons.
 *
 * This only decides whether a call is one of these two cases. All others are
 * upstream's own. So this comparison proves nothing about the two: the Dart
 * tests do.
 */
const { get, onLastObserverRemoved } = Derived.prototype as any;
Derived.prototype.get = function (this: any) {
	const isObserved = this._observers.size > 0;
	try {
		return get.call(this);
	} catch (error) {
		if (!isObserved) {
			this.onLastObserverRemoved();
		}
		throw error;
	}
};
(Derived.prototype as any).onLastObserverRemoved = function (this: any) {
	if (this._observers.size === 0) {
		onLastObserverRemoved.call(this);
	}
};

/**
 * When the reaction of `recomputeInitiallyAndOnChange` is disposed of in a
 * transaction, it asks once more at the end, when maybe nobody observes the
 * derived any more. If the computation then throws, the port reports the error.
 * Upstream lets it out of the transaction, and leaves the other observers
 * without the end of their update; see port/notes/base.md. An error of the
 * function that gets the value goes on as upstream has it.
 *
 * So this comparison proves nothing about who gets the error here: the Dart
 * tests do.
 */
const { endUpdate } = KeepAliveObserver.prototype;
KeepAliveObserver.prototype.endUpdate = function (this: any, observable: any) {
	let isReported = false;
	const report = <T>(ask: () => T): T => {
		const isObserved = observable._observers.size > 0;
		try {
			return ask();
		} catch (error) {
			if (!isObserved) {
				isReported = true;
				onBugIndicatingError(error);
			}
			throw error;
		}
	};
	try {
		endUpdate.call(this, {
			get: () => report(() => observable.get()),
			reportChanges: () => report(() => observable.reportChanges()),
		} as IObservable<unknown>);
	} catch (error) {
		if (!isReported) {
			throw error;
		}
		this._counter--;
	}
};

const sourceCount = 4;
const reactionCount = 5;

type Input = {
	sources: number[];
	deriveds: { kind: number; isKept: boolean; throws: boolean; steps: number[][]; tracked: number[] }[];
	reactions: { kind: number; steps: number[][]; tracked: number[] }[];
	operations: number[][][];
};

export function observables(input: Input): unknown {
	const previous = errorHandler.getUnexpectedErrorHandler();
	const run = new Run(input);
	setUnexpectedErrorHandler(error => run.log.push(['error', messageOf(error)]));
	try {
		return run.run();
	} finally {
		setUnexpectedErrorHandler(previous);
	}
}

function messageOf(error: any): string {
	return typeof error === 'string' ? error : error.message;
}

function numberOf(value: unknown): number {
	return typeof value === 'number' ? value : 0;
}

class Run {
	readonly log: unknown[] = [];
	private readonly observables: IObservable<unknown>[] = [];
	private readonly setters: ((value: number, tx: ITransaction | undefined, change: number | undefined) => void)[] = [];
	private readonly running: (IDisposable | undefined)[] = [];
	private budget = 12;

	constructor(private readonly input: Input) { }

	run(): unknown {
		this.createNodes();
		this.input.operations.forEach((steps, index) => {
			this.log.push(['operation', index]);
			try {
				if (steps.length === 1) {
					this.operate(steps[0], undefined);
				} else {
					transaction(tx => {
						for (const step of steps) {
							this.operate(step, tx);
						}
					});
				}
			} catch (error) {
				this.log.push(['threw', messageOf(error)]);
			}
		});
		return this.log;
	}

	private createNodes(): void {
		for (const kind of this.input.sources) {
			switch (kind) {
				case 0: case 1: {
					const value = observableValue<number>('value', kind);
					this.observables.push(value);
					this.setters.push((v, tx) => value.set(v, tx));
					break;
				}
				case 2: {
					const value = observableValue<number, number | undefined>('value', 0);
					this.observables.push(value);
					this.setters.push((v, tx, change) => value.set(v, tx, change));
					break;
				}
				case 3: {
					const signal = observableSignal<number | undefined>('signal');
					this.observables.push(signal);
					this.setters.push((_, tx, change) => signal.trigger(tx, change));
					break;
				}
				case 4: {
					const emitter = new Emitter<number>();
					this.observables.push(observableSignalFromEvent(this, emitter.event));
					this.setters.push(v => emitter.fire(v));
					break;
				}
				default: {
					const emitter = new Emitter<number>();
					let current = 1;
					this.observables.push(observableFromEvent(this, emitter.event, args => {
						this.log.push(['value of event', args ?? null]);
						return current;
					}));
					this.setters.push(v => {
						current = v;
						emitter.fire(v);
					});
				}
			}
		}
		this.input.deriveds.forEach((input, index) => {
			const node = this.createDerived(sourceCount + index, input);
			this.observables.push(node);
			if (input.isKept) {
				keepObserved(node);
			}
		});
	}

	private createDerived(id: number, { kind, throws, steps, tracked }: Input['deriveds'][0]): IObservable<unknown> {
		const compute = (reader: IReader, report?: (change: number) => void) =>
			this.follow(`derived ${id}`, steps, reader, report, throws);
		switch (kind) {
			case 0: case 1:
				return derived(reader => compute(reader));
			case 2:
				return derivedOpts<number>({
					equalsFn: (a, b) => (a ?? 0) % 3 === (b ?? 0) % 3,
					onLastObserverRemoved: () => this.log.push(['unobserved', id]),
				}, reader => compute(reader));
			case 3:
				return this.observables[tracked[0]].map((value, reader) => numberOf(value) + compute(reader));
			default:
				return derivedHandleChanges({ changeTracker: recordChanges(this.trackedOf(tracked)) }, (reader: any, changes) => {
					this.logChanges(`derived ${id}`, changes);
					return compute(reader, change => reader.reportChange(change));
				});
		}
	}

	private trackedOf(tracked: number[]): Record<string, any> {
		// A letter, because keys that are numbers come in their own order.
		return Object.fromEntries(tracked.map(id => [`n${id}`, this.observables[id]]));
	}

	private logChanges(who: string, summary: any): void {
		this.log.push([who, 'changes', ...summary.changes.map(({ key, change }: any) =>
			[Number(key.substring(1)), change ?? null, numberOf(summary[key])])]);
	}

	private follow(who: string, steps: number[][], reader: IReader, report: ((change: number) => void) | undefined, canThrow: boolean): number {
		this.log.push([who, 'start']);
		let sum = 0;
		for (const [action, id] of steps) {
			switch (action) {
				case 0: case 1: case 2: case 3: case 4:
					sum += numberOf(this.observables[id].read(reader));
					break;
				case 5: case 6: case 7:
					if (sum % 2 === 1) {
						sum += numberOf(this.observables[id].read(reader));
					}
					break;
				case 8:
					sum += numberOf(this.observables[id].get());
					break;
				case 9: case 10:
					if (this.budget > 0) {
						this.budget--;
						this.log.push([who, 'sets', id % sourceCount]);
						this.setters[id % sourceCount](sum % 5, undefined, sum % 2 === 1 ? sum : undefined);
					}
					break;
				case 11:
					if (canThrow && sum % 5 === id % 3) {
						throw `${who} has ${sum}`;
					}
					break;
				case 12: {
					// The value when it is disposed of, as in Dart
					reader.store.add(toDisposable(() => this.log.push([who, 'store', sum])));
					break;
				}
				case 13:
					reader.delayedStore.add(toDisposable(() => this.log.push([who, 'delayed store', sum])));
					break;
				case 14:
					report?.(sum);
					break;
				default:
					if (id >= sourceCount + 2 && who.startsWith('reaction')) {
						this.stop(id % reactionCount);
					}
			}
		}
		this.log.push([who, 'end', sum]);
		return sum;
	}

	private operate([action, id, value]: number[], tx: ITransaction | undefined): void {
		if (action < 8) {
			this.setters[id % sourceCount](value, tx, action < 2 ? value : undefined);
		} else if (action < 11) {
			this.log.push(['get', id, numberOf(this.observables[id].get())]);
		} else if (action === 11) {
			this.stop(id % reactionCount);
		} else {
			this.start(id % reactionCount);
		}
	}

	private stop(index: number): void {
		const running = this.running[index];
		this.running[index] = undefined;
		running?.dispose();
	}

	private start(index: number): void {
		if (this.running[index]) {
			return;
		}
		const { kind, steps, tracked } = this.input.reactions[index];
		const target = this.observables[tracked[0]];
		const who = `reaction ${index}`;
		const log = (value: unknown) => { this.log.push([who, numberOf(value)]); };
		const follow = (reader: IReader) => { this.follow(who, steps, reader, undefined, true); };
		this.running[index] = (() => {
			switch (kind) {
				case 0: case 1: case 2: case 3: case 4:
					return autorun(follow);
				case 5: case 6:
					return autorunHandleChanges({ changeTracker: recordChanges(this.trackedOf(tracked)) }, (reader, changes) => {
						this.logChanges(who, changes);
						follow(reader);
					});
				case 14:
					return autorunHandleChanges({
						changeTracker: {
							createChangeSummary: () => [] as unknown[],
							handleChange: ({ change }, changes) => {
								changes.push(change ?? null);
								return change === undefined;
							},
						},
					}, (reader, changes) => {
						this.log.push([who, changes]);
						follow(reader);
					});
				case 7:
					return runOnChange(target, (value, previous, deltas) => {
						this.log.push([who, numberOf(value), numberOf(previous), deltas]);
					});
				case 8:
					return recomputeInitiallyAndOnChange(target, log);
				case 9:
					return recomputeInitiallyAndOnChange(target);
				case 10:
					return Event.fromObservable(target)(log);
				case 11:
					return Event.fromObservableLight(target)(() => log(1));
				case 12:
					return keepObserved(target);
				default: {
					const observer = new LoggingObserver(who, this.log);
					target.addObserver(observer);
					target.reportChanges();
					return toDisposable(() => target.removeObserver(observer));
				}
			}
		})();
	}
}

class LoggingObserver implements IObserver {
	constructor(private readonly name: string, private readonly log: unknown[]) { }

	beginUpdate(): void {
		this.log.push([this.name, 'begin']);
	}

	endUpdate(observable: IObservable<unknown>): void {
		this.log.push([this.name, 'end']);
		observable.reportChanges();
	}

	handlePossibleChange(): void {
		this.log.push([this.name, 'possible change']);
	}

	handleChange(_observable: unknown, change: unknown): void {
		this.log.push([this.name, 'change', change ?? null]);
	}
}
