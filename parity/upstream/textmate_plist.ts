import { parsePLIST } from '../../upstream_packages/vscode-textmate/src/plist.js';

export function textmatePlist(text: string): unknown {
	return [parsePLIST(text)];
}
