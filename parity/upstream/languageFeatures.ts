import { IDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { URI } from '../../upstream/src/vs/base/common/uri.js';
import { LanguageFeatureRegistry } from '../../upstream/src/vs/editor/common/languageFeatureRegistry.js';
import { LanguageFilter, LanguageSelector, score } from '../../upstream/src/vs/editor/common/languageSelector.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';

const uris = [
	'file:///x/a.js',
	'file:///x/y/b.js',
	'file:///z/a.js',
	'cell:///x/a.js#1',
	'cell:/x/b.ts',
	'git:x',
	'file:///x/[id].js',
].map(uri => URI.parse(uri));

interface Filter {
	language: string | null;
	scheme: string | null;
	pattern: string | null;
	base: string | null;
	notebookType: string | null;
	hasAccessToAllModels: boolean;
	exclusive: boolean;
	isBuiltin: boolean;
}

interface Input {
	notebooks: ([string, string] | null)[];
	synchronized: boolean[];
	steps: { register?: Filter | Filter[]; dispose?: number; uri?: number; language?: string; recursive?: boolean }[];
}

const isPlain = (raw: Filter) => !!raw.language && raw.language !== '*' && !raw.scheme && raw.pattern === null && !raw.notebookType
	&& !raw.hasAccessToAllModels && !raw.exclusive && !raw.isBuiltin;

const toFilter = (raw: Filter): string | LanguageFilter => isPlain(raw) ? raw.language! : ({
	language: raw.language ?? undefined,
	scheme: raw.scheme ?? undefined,
	pattern: raw.pattern === null ? undefined : raw.base === null ? raw.pattern : { base: raw.base, pattern: raw.pattern },
	notebookType: raw.notebookType ?? undefined,
	hasAccessToAllModels: raw.hasAccessToAllModels,
	exclusive: raw.exclusive,
	isBuiltin: raw.isBuiltin,
});

export function languageFeatures(input: Input): unknown {
	const notebooks = input.notebooks.map(raw => raw ? { uri: URI.parse(raw[0]), type: raw[1] } : undefined);
	const registry = new LanguageFeatureRegistry<number>(uri => notebooks[uris.indexOf(uri)]);
	const counts: number[] = [];
	const listener = registry.onDidChange(count => counts.push(count));
	const selectors: LanguageSelector[] = [];
	const registrations: IDisposable[] = [];
	const answers: unknown[] = [];
	for (const step of input.steps) {
		if (step.register) {
			const selector = Array.isArray(step.register) ? step.register.map(toFilter) : toFilter(step.register);
			registrations.push(registry.register(selector, selectors.length % 5));
			selectors.push(selector);
		} else if (step.dispose !== undefined) {
			registrations[step.dispose]?.dispose();
		} else {
			const index = step.uri!;
			const isSynchronized = input.synchronized[index];
			const model = {
				uri: uris[index],
				getLanguageId: () => step.language,
				isTooLargeForSyncing: () => !isSynchronized && index % 2 === 0,
				isForSimpleWidget: !isSynchronized && index % 2 === 1,
			} as unknown as ITextModel;
			answers.push({
				ordered: registry.ordered(model, step.recursive),
				all: registry.all(model),
				groups: registry.orderedGroups(model),
				has: registry.has(model),
				scores: selectors.map(selector => score(selector, uris[index], step.language!, isSynchronized, notebooks[index]?.uri, notebooks[index]?.type)),
				allNoModel: registry.allNoModel().sort((a, b) => a - b),
				languages: [...registry.registeredLanguageIds].sort(),
			});
		}
	}
	registrations.forEach(registration => registration.dispose());
	listener.dispose();
	return { answers, counts };
}
