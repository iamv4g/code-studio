import { combinedDisposable, Disposable, DisposableMap, DisposableStore, DisposableTracker, dispose, disposeOnReturn, IDisposable, IReference, MutableDisposable, RefCountedDisposable, ReferenceCollection } from '../../upstream/src/vs/base/common/lifecycle.js';

export function lifecycle({ kinds, operations, tracker }: any): unknown {
	const log: unknown[] = [];
	const warn = console.warn;
	console.warn = (stack: string) => log.push(stack.split('\n')[0].replace(/^Error: /, ''));
	try {
		new Run(log, kinds).run(operations);
	} finally {
		console.warn = warn;
	}
	return [log, runTracker(tracker)];
}

function runTracker({ stacks, operations, maxReported }: { stacks: string[]; operations: number[][]; maxReported: number }): unknown {
	const tracker = new DisposableTracker();
	const disposables = [0, 1, 2, 3, 4, 5].map(i => new Tracked(i));
	for (const [action, i, j] of operations) {
		switch (action) {
			case 0: case 1: case 2: case 3: {
				const source = new Error();
				source.stack = stacks[j % stacks.length];
				tracker.trackDisposable(disposables[i], source);
				break;
			}
			case 4: case 5:
				// A parent has a larger number, so that there is no cycle.
				tracker.setParent(disposables[i], i < j ? disposables[j] : null);
				break;
			case 6:
				tracker.markAsDisposed(disposables[i]);
				break;
			default:
				tracker.markAsSingleton(disposables[i]);
		}
	}
	const result = tracker.computeLeakingDisposables(maxReported);
	return [
		tracker.getTrackedDisposables().map(d => (d as Tracked).id),
		...(result ? [
			result.leaks.map(leak => (leak.value as Tracked).id),
			// A stack that ends earlier has no next line.
			result.details.replaceAll('continue with undefined', 'continue with null'),
		] : []),
	];
}

class Tracked implements IDisposable {
	constructor(readonly id: number) { }
	dispose(): void { }
}

class Item implements IDisposable {
	constructor(readonly id: number, private readonly _onDispose: () => void) { }
	dispose(): void { this._onDispose(); }
}

class Owner extends Disposable {
	own(o: IDisposable): void { this._register(o); }
}

class Collection extends ReferenceCollection<string> {
	constructor(private readonly _log: unknown[]) { super(); }
	protected createReferencedObject(key: string, argument?: number): string {
		this._log.push(`create ${key}`);
		return `${key}-${argument ?? 'none'}`;
	}
	protected destroyReferencedObject(key: string, object: string): void {
		this._log.push(`destroy ${key} ${object}`);
	}
}

class Run {
	private readonly _store = new DisposableStore();
	private readonly _map = new DisposableMap<number, Item>();
	private readonly _mutable = new MutableDisposable<Item>();
	private readonly _owner = new Owner();
	private readonly _collection: Collection;
	private readonly _references: IReference<string>[] = [];
	private readonly _items: Item[];
	private readonly _counted: RefCountedDisposable;
	private _depth = 0;
	private _changes = 0;

	constructor(private readonly _log: unknown[], private readonly _kinds: number[]) {
		this._collection = new Collection(_log);
		this._items = _kinds.map((_, i) => this._create(i));
		this._counted = new RefCountedDisposable(this._items[0]);
	}

	private _create(id: number): Item {
		return new Item(id, () => {
			this._log.push(`dispose ${id}`);
			// Disposables that dispose of each other would never end.
			if (this._depth > 3 || this._changes++ > 30) {
				return;
			}
			this._depth++;
			const next = this._items[(id + 1) % this._items.length];
			const other = this._items[(id + 3) % this._items.length];
			try {
				switch (this._kinds[id]) {
					case 0:
						throw new Error(`error ${id}`);
					case 1:
						this._store.delete(other);
						break;
					case 2:
						this._store.add(other);
						break;
					case 3:
						this._store.deleteAndLeak(other);
						this._map.deleteAndLeak(other.id);
						break;
					case 4:
						this._map.set(other.id, other);
						break;
					case 5:
						this._store.deleteAndLeak(next);
						this._store.add(other);
						this._store.add(next);
						break;
					case 6:
						this._map.deleteAndLeak(next.id);
						this._map.set(other.id, other, true);
						this._map.set(next.id, next);
						break;
				}
			} finally {
				this._depth--;
			}
		});
	}

	run(operations: number[][]): void {
		for (const [action, i, j] of operations) {
			try {
				this._log.push(this._apply(action, i, j) ?? null);
			} catch (error: any) {
				this._log.push(error instanceof AggregateError
					? [error.message, ...error.errors.map(e => e.message)]
					: error.message);
			}
		}
		this._log.push([this._store.isDisposed, this._map.size, this._mutable.value?.id ?? null]);
	}

	private _apply(action: number, i: number, j: number): unknown {
		const item = this._items[i];
		switch (action) {
			case 0: case 1: case 2:
				return this._store.add(item) === item;
			case 3:
				return this._store.delete(item);
			case 4:
				return this._store.deleteAndLeak(item);
			case 5:
				return this._store.clear();
			case 6:
				return i < 2 ? this._store.dispose() : undefined;
			case 7:
				if (i < 4) {
					this._store.add(this._store);
				}
				return this._store.delete(this._store);
			case 8: case 9:
				return this._map.set(i, item, j < 4);
			case 10:
				return this._map.set(i, this._items[j]);
			case 11:
				return this._map.deleteAndDispose(i);
			case 12:
				return this._map.deleteAndLeak(i)?.id;
			case 13:
				return this._map.clearAndDisposeAll();
			case 14:
				return i < 2 ? this._map.dispose() : undefined;
			case 15:
				return [
					this._map.has(i),
					this._map.get(i)?.id ?? null,
					[...this._map.keys()],
					[...this._map.values()].map(value => value.id),
					[...this._map].map(entry => entry[0]),
				];
			case 16: case 17:
				this._mutable.value = item;
				return this._mutable.value?.id;
			case 18:
				return this._mutable.clear();
			case 19:
				return this._mutable.clearAndLeak()?.id;
			case 20:
				return i < 2 ? this._mutable.dispose() : undefined;
			case 21:
				return i < 6 ? this._owner.own(i === 0 ? this._owner : this._items[j]) : this._owner.dispose();
			case 22:
				if (i < 3) {
					this._counted.acquire();
				} else {
					this._counted.release();
				}
				return undefined;
			case 23: {
				const reference = this._collection.acquire(`key ${i % 2}`, ...(j < 4 ? [j] : []));
				this._references.push(reference);
				return reference.object;
			}
			case 24:
				return this._references[i]?.dispose();
			default: {
				const combined = combinedDisposable(item, this._items[j]);
				combined.dispose();
				combined.dispose();
				dispose([item, this._items[j]]);
				Disposable.None.dispose();
				disposeOnReturn(store => store.add(item));
				return undefined;
			}
		}
	}
}
