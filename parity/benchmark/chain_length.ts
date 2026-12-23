import { setUnexpectedErrorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { autorun, derived, IObservable, observableValue } from '../../upstream/src/vs/base/common/observable.js';

function canCompute(length: number): boolean {
	let hasFailed = false;
	setUnexpectedErrorHandler(() => { hasFailed = true; });
	try {
		const source = observableValue('source', 0);
		let last: IObservable<number> = source;
		for (let i = 0; i < length; i++) {
			const previous = last;
			last = derived(reader => previous.read(reader) + 1);
		}
		const end = last;
		let seen = -1;
		const run = autorun(reader => { seen = end.read(reader); });
		if (hasFailed || seen !== length) {
			return false;
		}
		source.set(1, undefined);
		run.dispose();
		return !hasFailed && seen === length + 1;
	} catch {
		return false;
	}
}

for (let i = 0; i < 40; i++) {
	canCompute(300);
}
let works = 100;
let fails = 20000;
while (fails - works > 10) {
	const length = (works + fails) >> 1;
	if (canCompute(length)) {
		works = length;
	} else {
		fails = length;
	}
}
console.log(`longest chain of deriveds\t${works}`);
