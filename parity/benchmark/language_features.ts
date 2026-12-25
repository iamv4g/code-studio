import { match } from '../../upstream/src/vs/base/common/glob.js';
import { URI } from '../../upstream/src/vs/base/common/uri.js';
import { LanguageFeatureRegistry } from '../../upstream/src/vs/editor/common/languageFeatureRegistry.js';
import { LanguageSelector } from '../../upstream/src/vs/editor/common/languageSelector.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { check, keep, measure } from './measure.js';

const path = '/home/user/work/project/packages/editor/lib/src/view/lines.dart';
const deep = `/${'folder/'.repeat(40)}file.dart`;
for (const [name, pattern, text] of [
	['**/*.dart', '**/*.dart', path],
	['**/lines.dart', '**/lines.dart', path],
	['**/view/lines.dart', '**/view/lines.dart', path],
	['**/*.{ts,js,dart}', '**/*.{ts,js,dart}', path],
	['**/lib/**/*.dart', '**/lib/**/*.dart', path],
	['**/src/*/l*.dart', '**/src/*/l*.dart', path],
	['**/l[a-z]nes.*', '**/l[a-z]nes.*', path],
	['no match, **/test/**/*_test.dart', '**/test/**/*_test.dart', path],
	['no match, 3 times ** in 40 folders', '**/folder/**/x/**/*.ts', deep],
]) {
	check(`match ${name}`, match(pattern, text));
	measure(`match ${name}`, 1000, () => {
		let result = 0;
		for (let i = 0; i < 1000; i++) {
			if (match(pattern, text)) {
				result++;
			}
		}
		keep(result);
	});
}

const patterns = Array.from({ length: 1000 }, (_, i) => `**/lib${i}/**/*.{dart,ts}`);
measure('first match of a new pattern', 1000, run => {
	let result = 0;
	for (const pattern of patterns) {
		if (match(`${pattern}${run}`, path)) {
			result++;
		}
	}
	keep(result);
});

for (const count of [1, 10, 100]) {
	const registry = new LanguageFeatureRegistry<number>();
	for (let i = 0; i < count; i++) {
		const selectors: LanguageSelector[] = [
			i % 8 === 0 ? 'dart' : `language${i}`,
			{ language: 'dart', scheme: i % 8 === 1 ? 'file' : 'git' },
			{ pattern: '**/*.dart' },
			['typescript', { language: '*', isBuiltin: true }],
		];
		registry.register(selectors[i % 4], i);
	}
	const models = [0, 1].map(i => ({
		uri: URI.parse(`file:///home/user/work/project/lib/file${i}.dart`),
		getLanguageId: () => 'dart',
		isTooLargeForSyncing: () => false,
		isForSimpleWidget: false,
	}) as unknown as ITextModel);
	check(`${count} providers`, registry.ordered(models[0]).join(' '));
	for (const [name, mask] of [['1 text', 0], ['2 texts in turn', 1]] as const) {
		measure(`${count} providers, ordered for ${name}`, 1000, () => {
			let result = 0;
			for (let i = 0; i < 1000; i++) {
				result += registry.ordered(models[i & mask]).length;
			}
			keep(result);
		});
		measure(`${count} providers, has and all for ${name}`, 1000, () => {
			let result = 0;
			for (let i = 0; i < 1000; i++) {
				if (registry.has(models[i & mask])) {
					result += registry.all(models[i & mask]).length;
				}
			}
			keep(result);
		});
	}
	measure(`${count} providers, one more and away again`, 100, () => {
		for (let i = 0; i < 100; i++) {
			registry.register('x', -1).dispose();
		}
	});
}
