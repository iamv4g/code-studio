import { URI, uriToFsPath } from '../../upstream/src/vs/base/common/uri.js';

type Input = {
	text: string;
	file: string;
	components: [string, string, string, string, string];
	isStrict: boolean;
	fragments: string[];
};

export function uri({ text, file, components, isStrict, fragments }: Input): unknown {
	const [scheme, authority, path, query, fragment] = components;
	const all = [
		() => URI.parse(text, isStrict),
		() => URI.parse(text.substring(text.indexOf(':') + 1)),
		() => URI.file(file),
		() => URI.from({ scheme, authority, path, query, fragment }, isStrict),
		() => URI.parse(text).with({ scheme, path }),
		() => URI.parse(text).with({ authority, query, fragment }),
		() => URI.joinPath(URI.parse(text), ...fragments),
		() => URI.revive({ scheme, authority, path, query, fragment }),
	];
	return all.map(create => attempt(() => {
		const uri = create();
		// The caches, which the port does not have, only get into JSON when they are filled.
		const json = uri.toJSON();
		return [
			uri.scheme,
			uri.authority,
			uri.path,
			uri.query,
			uri.fragment,
			uri.fsPath,
			uriToFsPath(uri, true),
			uri.toString(true),
			attempt(() => uri.toString()),
			json,
		];
	}));
}

function attempt(body: () => unknown): unknown {
	try {
		return body();
	} catch (error) {
		return (error as Error).message;
	}
}
