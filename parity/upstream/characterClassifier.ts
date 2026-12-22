import { CharacterClassifier, CharacterSet } from '../../upstream/src/vs/editor/common/core/characterClassifier.js';

const codes = [-1, 0, 97, 254, 255, 256, 257, 0x3000];

export function characterClassifier([defaultValue, operations]: [number, [number, number][]]): unknown {
	const classifier = new CharacterClassifier<number>(defaultValue);
	const set = new CharacterSet();
	const state = () => codes.flatMap(code => [classifier.get(code), set.has(code)]);
	return [
		state(),
		...operations.map(([code, value]) => {
			if (code === -2) {
				classifier.clear();
				set.clear();
			} else {
				classifier.set(code, value);
				set.add(code);
			}
			return state();
		}),
	];
}
