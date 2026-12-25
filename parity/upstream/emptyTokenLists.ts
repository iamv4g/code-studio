import { ContiguousTokensEditing, EMPTY_LINE_TOKENS } from '../../upstream/src/vs/editor/common/tokens/contiguousTokensEditing.js';
import { ContiguousTokensStore } from '../../upstream/src/vs/editor/common/tokens/contiguousTokensStore.js';

/**
 * Gives every line of a `ContiguousTokensStore` the same list when an edit has deleted all of its tokens. Each text
 * model has such a store, so this is for all scenarios with a model.
 *
 * Upstream makes a new empty list instead of `EMPTY_LINE_TOKENS` when the tokens ended before the text. It does not
 * recognize that list later, and the port does. port/notes/tokens.md has the reasons.
 *
 * This only acts when there is such a list, in fewer than 1 of 10000 inputs with a text model. So the comparison proves
 * nothing about them: a test in contiguous_tokens_store_test.dart does.
 */
const { acceptEdit } = ContiguousTokensStore.prototype;
ContiguousTokensStore.prototype.acceptEdit = function (...edit) {
	const original = ContiguousTokensEditing.delete;
	ContiguousTokensEditing.delete = (...tokens) => {
		const result = original(...tokens);
		return result?.byteLength === 0 ? EMPTY_LINE_TOKENS : result;
	};
	try {
		acceptEdit.apply(this, edit);
	} finally {
		ContiguousTokensEditing.delete = original;
	}
};
