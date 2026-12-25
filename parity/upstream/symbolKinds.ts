import { getAriaLabelForSymbol, SymbolKind, symbolKindNames, SymbolKinds } from '../../upstream/src/vs/editor/common/languages.js';

export function symbolKinds({ kind, name }: { kind: SymbolKind; name: string }): unknown {
	return [symbolKindNames[kind], SymbolKinds.toIcon(kind).id, getAriaLabelForSymbol(name, kind)];
}
