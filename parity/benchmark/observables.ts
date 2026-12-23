import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { autorun, derived, IObservable, keepObserved, observableValue, transaction } from '../../upstream/src/vs/base/common/observable.js';
import { measure } from './measure.js';

const count = 1000;
const indices = Array.from({ length: count }, (_, i) => i);
let sum = 0;

{
	const source = observableValue('source', 0);
	const deriveds = indices.map(i => derived(reader => source.read(reader) + i));
	const run = autorun(reader => {
		for (const derived of deriveds) {
			sum += derived.read(reader);
		}
	});
	measure('deriveds of one source', count, i => source.set(i + 1, undefined));
	run.dispose();
}
{
	const source = observableValue('source', 0);
	let last: IObservable<number> = source;
	for (const _ of indices) {
		const previous = last;
		last = derived(reader => previous.read(reader) + 1);
	}
	const end = last;
	const run = autorun(reader => { sum += end.read(reader); });
	measure('chain of deriveds', count, i => source.set(i + 1, undefined));
	run.dispose();
}
{
	const sources = indices.map(() => observableValue('source', 0));
	const run = autorun(reader => {
		for (const source of sources) {
			sum += source.read(reader);
		}
	});
	measure('sources in a transaction', count, i => {
		transaction(tx => {
			for (const source of sources) {
				source.set(i + 1, tx);
			}
		});
	});
	run.dispose();
}
{
	const source = observableValue('source', 0);
	const runs = new DisposableStore();
	for (const _ of indices) {
		runs.add(autorun(reader => { sum += source.read(reader); }));
	}
	measure('autoruns of one source', count, i => source.set(i + 1, undefined));
	runs.dispose();
}
{
	const source = observableValue('source', 0);
	const deriveds = indices.map(i => derived(reader => source.read(reader) + i));
	measure('deriveds observed and left', count, () => {
		autorun(reader => {
			for (const derived of deriveds) {
				sum += derived.read(reader);
			}
		}).dispose();
	});
}
{
	const source = observableValue('source', 1);
	const value = derived(reader => source.read(reader));
	const observer = keepObserved(value);
	measure('reads of a known value', count, () => {
		for (const _ of indices) {
			sum += value.get();
		}
	});
	observer.dispose();
}
if (sum === 42) {
	console.log(sum);
}
