/**
 * What the files of the browser want to find when they are loaded, for the scenarios that run commands without a page.
 * It has to be the first import of such a scenario.
 */
const nothing = () => { };
const element = () => ({ style: {}, classList: { add: nothing, remove: nothing }, append: nothing, appendChild: nothing, setAttribute: nothing, removeAttribute: nothing, addEventListener: nothing, getContext: () => ({}) });

const page = { createElement: element, addEventListener: nothing, head: element(), body: element(), documentElement: element() };

Object.assign(globalThis, {
	document: page,
	window: {
		document: page,
		navigator: { userAgent: 'node' },
		location: { search: '' },
		addEventListener: nothing,
		matchMedia: () => ({ matches: false, addEventListener: nothing }),
	},
	HTMLElement: class { },
	customElements: { define: nothing, get: nothing },
});
