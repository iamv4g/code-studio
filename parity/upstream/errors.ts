import { BugIndicatingError, CancellationError, ErrorHandler, errorHandler, onBugIndicatingError, onUnexpectedError, onUnexpectedExternalError, setUnexpectedErrorHandler } from '../../upstream/src/vs/base/common/errors.js';

const print = (error: any): string => error.message ?? error;

export function errors({ operations, message }: { operations: number[][]; message: string | null }): unknown {
	const log: string[] = [];
	const handler = new ErrorHandler();
	handler.setUnexpectedErrorHandler(error => log.push(`first: ${error}`));
	const unbind: (() => void)[] = [];
	let count = 0;

	// Some listeners change the list while it is being called.
	const add = (kind: number) => {
		const id = count++;
		const remove = handler.addListener(error => {
			log.push(`${id}: ${error}`);
			if (kind === 1) {
				remove();
			}
			if (kind === 2 && count < 20) {
				add(0);
			}
		});
		unbind.push(remove);
	};

	for (const [action, argument] of operations) {
		switch (action) {
			case 0: case 1: case 2:
				add(argument);
				break;
			case 3:
				// Also twice for the same listener.
				unbind[argument]?.();
				break;
			case 4: case 5:
				handler.onUnexpectedError(`error ${argument}`);
				break;
			case 6:
				handler.onUnexpectedExternalError(`external ${argument}`);
				break;
			default: {
				const previous = handler.getUnexpectedErrorHandler();
				handler.setUnexpectedErrorHandler(error => {
					log.push(`next: ${error}`);
					if (argument === 0) {
						previous(error);
					}
				});
			}
		}
	}
	return [log, runGlobal(), new BugIndicatingError(message ?? undefined).message];
}

function runGlobal(): string[] {
	const log: string[] = [];
	const previous = errorHandler.getUnexpectedErrorHandler();
	setUnexpectedErrorHandler(error => log.push(`handler: ${print(error)}`));
	const unbind = errorHandler.addListener(error => log.push(`listener: ${print(error)}`));
	for (const error of ['text', new CancellationError()]) {
		onUnexpectedError(error);
		onUnexpectedExternalError(error);
		onBugIndicatingError(error);
	}
	unbind();
	setUnexpectedErrorHandler(previous);
	return log;
}
