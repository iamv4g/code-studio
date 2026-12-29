import { BracketTokens } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/brackets.js';

/**
 * Lets the first tree of a text count its lines also when the language has no brackets, as the port does. Each text
 * model can have such a tree, so this is for all scenarios with a model.
 *
 * Upstream has no expression then, and its `FastTokenizer` makes one text of everything that is one line long.
 * port/notes/model.md has the reasons. This expression finds nothing, so that only the ends of the lines are left. The
 * other tokenizer gives the same with it as with none.
 */
const { getRegExpStr } = BracketTokens.prototype;
BracketTokens.prototype.getRegExpStr = function () {
	return getRegExpStr.call(this) ?? '(?!)';
};
