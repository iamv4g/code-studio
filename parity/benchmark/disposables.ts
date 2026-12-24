import { Emitter } from '../../upstream/src/vs/base/common/event.js';
import { DisposableMap, DisposableStore, IDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { keep, measure } from './measure.js';

let calls = 0;

class Counter implements IDisposable {
	dispose(): void {
		calls = (calls + 1) % 1000003;
	}
}

for (const count of [2, 100, 10000]) {
	const disposables = Array.from({ length: count }, () => new Counter());
	const stores = 10000 / count;
	measure(`store with ${count}: add all and dispose`, stores * count, () => {
		for (let i = 0; i < stores; i++) {
			const store = new DisposableStore();
			for (const disposable of disposables) {
				store.add(disposable);
			}
			store.dispose();
		}
	});
	const store = new DisposableStore();
	disposables.forEach(disposable => store.add(disposable));
	measure(`store with ${count}: delete one and add it`, 1000, () => {
		for (let i = 0; i < 1000; i++) {
			const disposable = disposables[i * 7919 % count];
			store.delete(disposable);
			store.add(disposable);
		}
	});
	store.dispose();
	const map = new DisposableMap<number, IDisposable>();
	measure(`map with ${count}: set all and clear`, stores * count, () => {
		for (let i = 0; i < stores; i++) {
			for (let key = 0; key < count; key++) {
				map.set(key, disposables[key]);
			}
			map.clearAndDisposeAll();
		}
	});
	map.dispose();
}

let sum = 0;
for (const count of [1, 3, 1000]) {
	const emitters = 3000 / count;
	measure(`emitter with ${count}: listen and dispose`, emitters * count, () => {
		for (let i = 0; i < emitters; i++) {
			const emitter = new Emitter<number>();
			const store = new DisposableStore();
			for (let j = 0; j < count; j++) {
				store.add(emitter.event(value => { sum += value; }));
			}
			store.dispose();
			emitter.dispose();
		}
	});
	const emitter = new Emitter<number>();
	for (let j = 0; j < count; j++) {
		emitter.event(value => { sum = (sum + value) % 1000003; });
	}
	measure(`emitter with ${count}: fire, for each listener`, 3000, () => {
		for (let i = 0; i < emitters; i++) {
			emitter.fire(i);
		}
	});
	emitter.dispose();
}
keep(sum + calls);
