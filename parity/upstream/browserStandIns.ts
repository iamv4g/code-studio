/**
 * What the files of the browser want to find when they are loaded, for the scenarios that run commands without a page.
 * It has to be the first import of such a scenario.
 */
const nothing = () => { };
const element = () => ({ style: {}, classList: { add: nothing, remove: nothing }, appendChild: nothing, setAttribute: nothing, addEventListener: nothing });

Object.assign(globalThis, {
	window: {
		document: { createElement: element, addEventListener: nothing, head: element(), body: element(), documentElement: element() },
		navigator: { userAgent: 'node' },
		location: { search: '' },
		addEventListener: nothing,
		matchMedia: () => ({ matches: false, addEventListener: nothing }),
	},
	HTMLElement: class { },
	customElements: { define: nothing, get: nothing },
});
