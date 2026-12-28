// Runs the page of `page.ts` in the browser of `port/chrome.json`, which has no
// window, and lets it answer the inputs of a file, one in each line.
//
// Usage: node parity/view/chrome.mjs PROGRAM FOLDER FONT INPUTS OUTPUTS [--as-linux]
import { spawn } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

const [executable, folder, font, inputs, outputs, asLinux] = process.argv.slice(2);

writeFileSync(join(folder, 'page.html'), `<!doctype html><meta charset="utf-8">
<link rel="stylesheet" href="page.css"><style>
@font-face { font-family: 'JetBrains Mono'; src: url(data:font/ttf;base64,${readFileSync(font).toString('base64')}); }
body { margin: 0 } </style><body><script src="page.js"></script>`);

const profile = mkdtempSync(join(tmpdir(), 'view-'));
const chrome = spawn(executable, [
	'--remote-debugging-port=0', `--user-data-dir=${profile}`, '--no-first-run',
	'--disable-background-networking', '--disable-component-update', '--window-size=1400,1000',
	// The widths of the font itself, as Flutter has them.
	'--force-device-scale-factor=2', '--font-render-hinting=none', '--enable-font-subpixel-positioning',
	// The runners do not let a program build a sandbox. The page is our own.
	...(process.env.CI ? ['--no-sandbox'] : []),
	// Upstream reads from it which system it runs on.
	...(asLinux ? ['--user-agent=Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36'] : []),
	'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe'] });


// What it writes is the only reason that it gives when it does not start.
let written = '';
chrome.stderr.on('data', data => written += data);
const pause = time => new Promise(resolve => setTimeout(resolve, time));
const ended = new Promise(resolve => {
	chrome.on('error', error => resolve(error.message));
	chrome.on('exit', async (code, signal) => {
		// The last that it has written may come later.
		await Promise.race([new Promise(resolve => chrome.stderr.on('close', resolve)), pause(500)]);
		resolve(`it ended with ${code ?? signal}`);
	});
});
const failed = ended.then(reason => {
	throw new Error(`The browser ${executable} cannot be used: ${reason}\n${written}`);
});

const isMac = process.platform === 'darwin' && !asLinux;
// The numbers of the keys that the browser wants. A letter has that of its sign.
const keyCodes = {
	Backspace: 8, Tab: 9, Escape: 27, PageUp: 33, PageDown: 34, End: 35, Home: 36,
	ArrowLeft: 37, ArrowUp: 38, ArrowRight: 39, ArrowDown: 40, Delete: 46,
};

/** Calls the interface for tools of the browser, and fails if it does. */
const inputOf = send => async (method, params) => {
	const { exceptionDetails } = await send(method, params);
	if (exceptionDetails) {
		throw new Error(JSON.stringify(exceptionDetails));
	}
};

/** Presses a key of `key_inputs.dart` in the browser. */
async function pressKey(send, { code, modifiers = [], text, compose, selected, commit }) {
	if (compose !== undefined) {
		await send('Input.imeSetComposition', { text: compose, selectionStart: selected[0], selectionEnd: selected[1] });
		return;
	}
	if (commit !== undefined) {
		await send('Input.insertText', { text: commit });
		return;
	}
	if (text !== undefined) {
		return typeText(send, text);
	}
	const has = name => modifiers.includes(name);
	const letter = /^Key(.)$/.exec(code)?.[1];
	const event = {
		code,
		key: letter ? (has('shift') ? letter : letter.toLowerCase()) : code,
		windowsVirtualKeyCode: letter ? letter.charCodeAt(0) : keyCodes[code],
		modifiers: (has('alt') ? 1 : 0) + (has(isMac ? 'winCtrl' : 'ctrlCmd') ? 2 : 0) + (has(isMac ? 'ctrlCmd' : 'winCtrl') ? 4 : 0) + (has('shift') ? 8 : 0),
	};
	for (const type of ['rawKeyDown', 'keyUp']) {
		await send('Input.dispatchKeyEvent', { type, ...event });
	}
}

/** With a key where a keyboard has one, else as an input method gives it. */
async function typeText(send, text) {
	if (!/^[ -~\n]$/.test(text)) {
		await send('Input.insertText', { text });
		return;
	}
	const isEnter = text === '\n';
	const event = isEnter ? { code: 'Enter', key: 'Enter', windowsVirtualKeyCode: 13 } : { key: text };
	await send('Input.dispatchKeyEvent', { type: 'keyDown', ...event, text: isEnter ? '\r' : text });
	await send('Input.dispatchKeyEvent', { type: 'keyUp', ...event });
}

async function answerInputs() {
	const browser = await new Promise(resolve => {
		chrome.stderr.on('data', () => {
			const match = /DevTools listening on (ws:\S+)/.exec(written);
			if (match) { resolve(new URL(match[1])); }
		});
	});
	const pages = await (await fetch(`http://${browser.host}/json`)).json();
	const socket = new WebSocket(pages.find(page => page.type === 'page').webSocketDebuggerUrl);
	await new Promise((resolve, reject) => {
		socket.addEventListener('open', resolve);
		socket.addEventListener('error', () => reject(new Error('The page of the browser cannot be reached.')));
	});
	const waiting = new Map();
	let onLoad;
	const loaded = new Promise(resolve => onLoad = resolve);
	socket.addEventListener('message', ({ data }) => {
		const { id, method, params, result, error } = JSON.parse(data);
		if (method === 'Page.loadEventFired') { onLoad(); }
		if (method === 'Runtime.bindingCalled') { onKeys(JSON.parse(params.payload)); }
		waiting.get(id)?.(error ? { exceptionDetails: error } : result);
		waiting.delete(id);
	});
	let last = 0;
	const send = (method, params) => {
		const id = ++last;
		const answer = new Promise(resolve => waiting.set(id, resolve));
		socket.send(JSON.stringify({ id, method, params }));
		return answer;
	};
	const evaluate = async expression => {
		const { result, exceptionDetails } = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
		if (exceptionDetails) {
			throw new Error(JSON.stringify(exceptionDetails.exception?.description ?? exceptionDetails));
		}
		return result.value;
	};
	const onKeys = async keys => {
		let failure = '';
		for (const key of keys) {
			await pressKey(inputOf(send), key).catch(error => failure = String(error));
		}
		await evaluate(`keysArePressed(${JSON.stringify(failure)})`);
	};
	// Not as an argument of the program: a question could reach the empty page
	// that is there before it.
	await send('Page.enable');
	await send('Runtime.enable');
	await send('Runtime.addBinding', { name: 'sendKeys' });
	// The page can have the focus without a window.
	await send('Emulation.setFocusEmulationEnabled', { enabled: true });
	await send('Page.navigate', { url: pathToFileURL(join(folder, 'page.html')).href });
	await loaded;
	await evaluate(`document.fonts.load("20px 'JetBrains Mono'").then(() => undefined)`);
	const lines = readFileSync(inputs, 'utf8').split('\n').filter(line => line);
	const answers = [];
	for (const line of lines) {
		answers.push(JSON.stringify(await evaluate(`answer(${line})`)));
	}
	writeFileSync(outputs, answers.map(answer => `${answer}\n`).join(''));
	socket.close();
}

try {
	await Promise.race([failed, answerInputs().catch(async error => {
		// It may be only the consequence of its end.
		await Promise.race([failed, pause(1000)]);
		throw error;
	})]);
} finally {
	failed.catch(() => {});
	chrome.kill();
	await ended;
	rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
}
