import '../upstream/browserStandIns.js';
import { RestrictedRenderingContext } from '../../upstream/src/vs/editor/browser/view/renderingContext.js';
import { DecorationsOverviewRuler } from '../../upstream/src/vs/editor/browser/viewParts/overviewRuler/decorationsOverviewRuler.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { ViewFlushedEvent } from '../../upstream/src/vs/editor/common/viewEvents.js';
import { ViewContext } from '../../upstream/src/vs/editor/common/viewModel/viewContext.js';
import { IColorTheme } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { createConfigurations, createModel, createViewModel } from '../upstream/cursorSetup.js';
import { check, keep, measure } from './measure.js';

const lines = 20000;

function measureMarks(wrapping: string, count: number): void {
	const configurations = createConfigurations({});
	const model = createModel(Array(lines).fill('const value = compute(first, second);').join('\n'), configurations);
	const { configuration, viewModel } = createViewModel(model, { wordWrap: wrapping === 'on' ? 'wordWrapColumn' : 'off', wordWrapColumn: 20 }, configurations);
	const { options } = configuration;
	const resized = {
		...configuration,
		options: {
			get: (id: EditorOption) => id === EditorOption.pixelRatio ? 2
				: id === EditorOption.layoutInfo ? { ...options.get(id) as object, overviewRuler: { top: 0, right: 0, width: 14, height: 800 } }
					: id === EditorOption.hideCursorInOverviewRuler ? true
						: options.get(id),
		},
	} as unknown as IEditorConfiguration;
	const theme = { type: 'dark', getColor: () => undefined } as unknown as IColorTheme;
	let painted = 0;
	const canvas = { fillStyle: '', fillRect() { painted++; }, clearRect() { }, beginPath() { }, moveTo() { }, lineTo() { }, stroke() { } };
	globalThis.document = { createElement: () => ({ style: {}, setAttribute() { }, getContext: () => canvas }) } as unknown as Document;
	const ruler = new DecorationsOverviewRuler(new ViewContext(resized, theme, viewModel));
	model.deltaDecorations([], Array.from({ length: count }, (_, i) => {
		const line = 1 + Math.floor(i * lines / count);
		return { range: new Range(line, 7, line, 12), options: { description: 'measured', overviewRuler: { color: '#d18616', position: 2 } } };
	}));
	const findMarks = () => {
		painted = 0;
		// As after a text with other lines.
		ruler.onFlushed(new ViewFlushedEvent());
		ruler.render(undefined as unknown as RestrictedRenderingContext);
		return painted;
	};

	const name = `${count} marks, wrapping ${wrapping}`;
	check(name, findMarks());
	measure(`${name}: nothing changed`, 1, () => keep(findMarks()));
	measure(`${name}: Enter and undo`, 2, () => {
		model.applyEdits([{ range: new Range(10000, 1, 10000, 1), text: '\n' }]);
		keep(findMarks());
		model.applyEdits([{ range: new Range(10000, 1, 10001, 1), text: '' }]);
		keep(findMarks());
	});
	ruler.dispose();
	viewModel.dispose();
	model.dispose();
}

for (const wrapping of ['off', 'on']) {
	for (const count of [100, 1000, 10000]) {
		measureMarks(wrapping, count);
	}
}
