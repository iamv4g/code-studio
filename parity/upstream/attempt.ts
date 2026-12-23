import { BugIndicatingError } from '../../upstream/src/vs/base/common/errors.js';

/** Returns the result of `body`, or the message of the bug it reports. */
export function attempt(body: () => unknown): unknown {
	try {
		return body() ?? null;
	} catch (error) {
		if (error instanceof BugIndicatingError) {
			return { bug: error.message };
		}
		throw error;
	}
}
