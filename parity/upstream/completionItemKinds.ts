import { CompletionItemKind, CompletionItemKinds } from '../../upstream/src/vs/editor/common/languages.js';

export function completionItemKinds({ kind, name }: { kind: CompletionItemKind; name: string }): unknown {
	return [CompletionItemKinds.toLabel(kind), CompletionItemKinds.toIcon(kind).id, CompletionItemKinds.fromString(name), CompletionItemKind.Snippet + 1];
}
