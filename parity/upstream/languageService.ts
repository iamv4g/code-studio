import { IDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { URI } from '../../upstream/src/vs/base/common/uri.js';
import { ILanguageExtensionPoint } from '../../upstream/src/vs/editor/common/languages/language.js';
import { clearConfiguredLanguageAssociations, ILanguageAssociation, registerConfiguredLanguageAssociation } from '../../upstream/src/vs/editor/common/services/languagesAssociations.js';
import { LanguageService } from '../../upstream/src/vs/editor/common/services/languageService.js';

const ids = ['a', 'b', 'Ab', 'c', 'plaintext', 'none'];
const names = ['Ay', 'AY', 'Bee', 'a', '', 'Tiếng Việt'];
const mimeTypes = ['text/x', 'text/y', 'text/x-a', 'text/z'];
const extensions = ['.a', '.A', '.d.a', 'b', '.b.a', '', '.việt'];
const filenames = ['x.a', 'Make', 'make', 'y', ''];
const patterns = ['*.a', '*.b.a', '?.a', '**/dir/*', '/dir/x*', 'M*', '{x,y}', '', '**/*.a', '[xy].*', '.*'];
const files = [
	'file:///dir/x.a', 'file:///X.A', 'file:///dir/.d.a', 'file:///other/y',
	'file:///Make', 'test:make.b.a', 'untitled:Untitled-1', 'file:///',
	'http://host/dir/x.b?x.a#y', 'vscode-notebook-cell:/dir/x.a',
	'data:text/plain;label:x.a;base64,AA==', 'data:;label:;a,', 'data:x.a',
	'data:;label:y;label:Make;description:x.a,', 'file:///d/z.VI%E1%BB%86T',
];
const lines = ['', '#!/usr/bin/node', '#! x', 'x', '\ufeffx', 'yb', '\ufeff'];

class Service extends LanguageService {
	setLanguages(languages: ILanguageExtensionPoint[]): void {
		this._registry.setDynamicLanguages(languages);
	}

	// As the service of the workbench, after it has read the settings.
	setAssociations(associations: ILanguageAssociation[]): void {
		clearConfiguredLanguageAssociations();
		associations.forEach(registerConfiguredLanguageAssociation);
		this._onDidChange.fire();
	}
}

type Raw = Record<string, any>;

const toUri = (text: string | null) => text === null ? null : URI.parse(text);

function toDefinition(raw: Raw): ILanguageExtensionPoint {
	const given = Object.fromEntries(Object.entries(raw).filter(([, value]) => value !== null)) as Raw;
	const icon = toUri(raw.icon);
	return { ...given, id: raw.id, configuration: toUri(raw.configuration) ?? undefined, icon: icon ? { light: icon, dark: icon } : undefined };
}

function toAssociation(raw: Raw): ILanguageAssociation {
	const of = <T>(key: string, all: T[]) => raw.kind === key ? all[raw.value % all.length] : undefined;
	return {
		id: raw.id, mime: raw.mime, extension: of('extension', extensions), filename: of('filename', filenames),
		filepattern: of('filenamePattern', patterns),
	};
}

export function languageService(input: { selections: [string, string | null, string | null][]; steps: [string, any][] }): unknown {
	const warn = console.warn;
	console.warn = () => { };
	const service = new Service();
	const registrations: IDisposable[] = [];
	const events: unknown[] = [];
	service.onDidRequestBasicLanguageFeatures(id => events.push(['basic', id]));
	service.onDidRequestRichLanguageFeatures(id => events.push(['rich', id]));
	const selections = input.selections.map(([kind, value, firstLine]) => kind === 'id' ? service.createById(value)
		: kind === 'mime' ? service.createByMimeType(value)
			: service.createByFilepathOrFirstLine(toUri(value), firstLine ?? undefined));
	const listeners = selections.slice(0, 3).map((selection, i) => selection.onDidChange(id => events.push([i, id])));

	const guess = (file: string, line: string) => {
		const id = service.guessLanguageIdByFilepathOrFirstLine(toUri(file), line);
		// The port has null for it.
		return id === 'unknown' ? null : id;
	};
	const take = () => [
		events.splice(0),
		selections.map(selection => selection.languageId),
		service.getRegisteredLanguageIds(),
		service.getSortedRegisteredLanguageNames().map(it => [it.languageName, it.languageId]),
		ids.map(id => [
			service.isRegisteredLanguageId(id), service.languageIdCodec.encodeLanguageId(id), service.getLanguageName(id), service.getMimeType(id),
			service.getExtensions(id), service.getFilenames(id), service.getIcon(id)?.light.toString() ?? null,
			service.getConfigurationFiles(id).map(String), service.getLanguageIdByLanguageName(id),
		]),
		[...names.map(name => service.getLanguageIdByLanguageName(name)), ...mimeTypes.map(it => service.getLanguageIdByMimeType(it))],
		files.flatMap(file => lines.map(line => guess(file, line))),
	];
	try {
		return [take(), ...input.steps.map(([kind, value]) => {
			switch (kind) {
				case 'register':
					registrations.push(service.registerLanguage(toDefinition(value)));
					service.requestBasicLanguageFeatures('a');
					break;
				case 'dispose':
					registrations.splice(value, 1).forEach(it => it.dispose());
					service.requestRichLanguageFeatures('b');
					break;
				case 'dynamic':
					service.setLanguages(value.map(toDefinition));
					break;
				default:
					service.setAssociations(value.map(toAssociation));
			}
			return take();
		})];
	} finally {
		[...listeners, ...registrations, service].forEach(it => it.dispose());
		clearConfiguredLanguageAssociations();
		console.warn = warn;
	}
}
