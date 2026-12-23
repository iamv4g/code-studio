import { cancelOnDispose, CancellationToken, CancellationTokenSource } from '../../upstream/src/vs/base/common/cancellation.js';
import { CancellationError } from '../../upstream/src/vs/base/common/errors.js';
import { DisposableStore, dispose, IDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';

export function cancellation(input: [number, number, number][]): unknown {
	const log: unknown[] = [];
	const warn = console.warn;
	console.warn = () => log.push('warning');
	try {
		run(input, log);
	} finally {
		console.warn = warn;
	}
	return log;
}

function run(input: [number, number, number][], log: unknown[]): void {
	const lifetimes = [new DisposableStore(), new DisposableStore()];
	const sources = [new CancellationTokenSource()];
	const tokens: CancellationToken[] = [CancellationToken.None, CancellationToken.Cancelled, sources[0].token];
	const listeners: IDisposable[] = [];
	for (const [action, i, j] of input) {
		const source = sources[i % sources.length];
		const token = tokens[i % tokens.length];
		const other = tokens[j % tokens.length];
		switch (action) {
			case 0:
				sources.push(new CancellationTokenSource(j < 3 ? token : undefined));
				break;
			case 1:
				tokens.push(source.token);
				break;
			case 2: case 3: {
				const inputs = [token, other];
				if (i > 3) {
					inputs.push(tokens[tokens.length - 1]);
				}
				const any = CancellationToken.any(inputs, lifetimes[j % 2]);
				log.push(tokens.map(token => token === any));
				tokens.push(any);
				break;
			}
			case 4: case 5: case 6: {
				const id = listeners.length;
				listeners.push(token.onCancellationRequested(() => {
					log.push(`listener ${id}`);
					if (j === 1) { sources[i % sources.length].cancel(); }
					if (j === 2) { lifetimes[i % 2].dispose(); }
					if (j === 3) { sources[i % sources.length].dispose(); }
					if (j === 4) { listeners[i % listeners.length].dispose(); }
				}));
				break;
			}
			case 7:
				listeners[i]?.dispose();
				break;
			case 8: case 9:
				source.cancel();
				break;
			case 10:
				source.dispose(j < 3);
				break;
			default:
				if (j < 2) {
					lifetimes[j].dispose();
				} else {
					tokens.push(cancelOnDispose(lifetimes[j % 2]));
				}
		}
		log.push(tokens.map(token => [token.isCancellationRequested, throws(token)]));
	}
	dispose(listeners);
}

function throws(token: CancellationToken): boolean {
	try {
		CancellationToken.throwIfCanceled(token);
		return false;
	} catch (error) {
		if (error instanceof CancellationError) {
			return true;
		}
		throw error;
	}
}
