import './browserStandIns.js';
import { CancellationToken } from '../../upstream/src/vs/base/common/cancellation.js';
import { FoldingRange, FoldingRangeKind } from '../../upstream/src/vs/editor/common/languages.js';
import { IndentRangeProvider } from '../../upstream/src/vs/editor/contrib/folding/browser/indentRangeProvider.js';
import { SyntaxRangeProvider } from '../../upstream/src/vs/editor/contrib/folding/browser/syntaxRangeProvider.js';
import { TestLanguageConfigurationService } from '../../upstream/src/vs/editor/test/common/modes/testLanguageConfigurationService.js';
import { createTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';

interface Input {
	lines: string[];
	limit: number;
	providers: ([number, number, string | null][] | null)[];
}

/** The regions that several providers find together, with the indentation for none of them. */
export async function foldingSyntax(input: Input): Promise<unknown> {
	const text = createTextModel(input.lines.join('\n'));
	const service = new TestLanguageConfigurationService();
	let computed: unknown;
	const limit = { limit: input.limit, update: (count: number, limited: number | false) => { computed = [count, limited]; } };
	const provider = new SyntaxRangeProvider(
		text,
		input.providers.map(ranges => ({
			provideFoldingRanges: () => ranges?.map(([start, end, kind]): FoldingRange => ({ start, end, kind: kind === null ? undefined : FoldingRangeKind.fromValue(kind) })),
		})),
		() => { },
		limit,
		new IndentRangeProvider(text, service, limit),
	);
	const regions = (await provider.compute(CancellationToken.None))!;
	const result = [regions.toString(), Array.from({ length: regions.length }, (_, i) => regions.getType(i) ?? null), computed];
	provider.dispose();
	service.dispose();
	text.dispose();
	return result;
}
