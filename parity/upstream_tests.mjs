// Lists the tests that upstream test files register, without running them.
//
// Usage: node parity/upstream_tests.mjs FILE...
//
// Prints one JSON object with the names of the tests by file, in their order.
// The files are paths of the ledger: from the root of the VS Code repository, or
// from `upstream_packages/` on. A test that a loop
// or a helper registers has its final name. A test file that another one imports
// registers its tests too: they do not count for the importing file.
import { mkdtempSync, readFileSync, realpathSync, rmSync, writeSync } from 'node:fs';
import { builtinModules } from 'node:module';
import { tmpdir } from 'node:os';
import { dirname, join, relative } from 'node:path';
import { pathToFileURL } from 'node:url';
import { build } from 'esbuild';

const files = process.argv.slice(2);
const outdir = mkdtempSync(join(tmpdir(), 'upstream_tests'));
process.on('exit', () => rmSync(outdir, { recursive: true, force: true }));

// The bundler gives real paths, and `upstream` can be a link.
const upstream = realpathSync('upstream');
const ofPackages = new Map(files.filter(file => file.startsWith('upstream_packages/')).map(file => [realpathSync(file), file]));
const testFiles = {
	name: 'test files',
	setup(build) {
		// Its functions come from an import there, and not from the global names.
		build.onResolve({ filter: /^vitest$/ }, () => ({ path: 'vitest', namespace: 'vitest' }));
		build.onLoad({ filter: /.*/, namespace: 'vitest' }, () => ({ contents: 'module.exports = globalThis;' }));
		// The tests of a package load what is built from its sources, which is not
		// here. Nothing of it runs either. The tests of vscode-textmate read their names
		// from files, one of them with the helpers beside it.
		const forNames = ['fs', 'path', './themeTest', './resolver'];
		build.onResolve({ filter: /.*/ }, ({ path, importer }) => ofPackages.has(importer) && !(forNames.includes(path) && ofPackages.get(importer).startsWith('upstream_packages/vscode-textmate/')) ? { path, namespace: 'package' } : undefined);
		// Nothing of a package runs while the tests are only registered.
		build.onResolve({ filter: /^[^./]/ }, ({ path, kind }) => {
			if (kind === 'entry-point' || path.startsWith('node:') || builtinModules.includes(path)) { return undefined; }
			return { path, namespace: 'package' };
		});
		build.onLoad({ filter: /.*/, namespace: 'package' }, () => ({ contents: 'module.exports = __anything;' }));
		// What a file imports is loaded before its first line.
		build.onLoad({ filter: /\.test\.ts$/ }, ({ path }) => ({
			contents: `__testFile(${JSON.stringify(ofPackages.get(path) ?? relative(upstream, path))});${readFileSync(path, 'utf8')}`,
			loader: 'ts',
		}));
	},
};
await build({
	entryPoints: files.map((file, index) => ({ in: file.startsWith('upstream_packages/') ? realpathSync(file) : join(upstream, file), out: `${index}` })),
	outdir,
	outExtension: { '.js': '.mjs' },
	bundle: true,
	platform: 'node',
	format: 'esm',
	logLevel: 'warning',
	loader: { '.css': 'empty', '.ttf': 'empty' },
	tsconfigRaw: { compilerOptions: { experimentalDecorators: true, useDefineForClassFields: false } },
	plugins: [testFiles],
});

/** Has every member, can be called and constructed, and gives itself. */
const anything = new Proxy(class { }, {
	get: (target, name) => name === 'prototype' ? target.prototype : typeof name === 'symbol' || name === '__esModule' ? undefined : anything,
	getPrototypeOf: () => anything,
	apply: () => anything,
	construct: () => anything,
});
let names = [];
let current;
let loaded;
const nothing = () => { };
const suite = (_, body) => body.call({ timeout: nothing, slow: nothing, retries: nothing });
const test = name => {
	if (loaded === current) { names.push(name); }
};
// Mocha runs neither the body of a skipped suite nor a skipped test.
suite.skip = test.skip = nothing;
suite.only = suite;
test.only = test;
Object.assign(globalThis, {
	__anything: anything,
	__dirname: '',
	__testFile: file => { loaded = file; },
	// Where FileAccess finds the files of upstream, such as the folders of fixtures.
	_VSCODE_FILE_ROOT: join(upstream, 'src'),
	suite, test, describe: suite, it: test,
	setup: nothing, teardown: nothing, suiteSetup: nothing, suiteTeardown: nothing,
	beforeEach: nothing, afterEach: nothing, before: nothing, after: nothing,
});

// What the files of the browser look for when they are loaded.
const matchMedia = () => ({ matches: false, addEventListener: nothing });
const page = { document: anything, location: { search: '' }, addEventListener: nothing, matchMedia };
Object.assign(globalThis, page, {
	window: { ...page, navigator: { userAgent: 'node' } },
	self: globalThis,
	HTMLElement: class { },
	customElements: { define: nothing, get: nothing },
});

const result = {};
for (const [index, file] of files.entries()) {
	names = [];
	current = file;
	loaded = undefined;
	// Where the tests of a package find their cases.
	globalThis.__dirname = file.startsWith('upstream_packages/') ? dirname(file) : '';
	await import(pathToFileURL(join(outdir, `${index}.mjs`)).href);
	if (loaded !== file) { throw new Error(`${file} was not loaded`); }
	result[file] = names;
}
writeSync(1, JSON.stringify(result));
// Some files leave timers behind.
process.exit(0);
