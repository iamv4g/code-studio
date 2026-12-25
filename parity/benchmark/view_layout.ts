import { Event } from '../../upstream/src/vs/base/common/event.js';
import { Disposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { ViewLayout } from '../../upstream/src/vs/editor/common/viewLayout/viewLayout.js';
import { computeOptions } from '../upstream/cursorSetup.js';
import { check, keep, measure } from './measure.js';

for (const lineCount of [100, 100000]) {
	measureFile(lineCount);
}

function measureFile(lineCount: number): void {
	const configuration = { options: computeOptions({}, { height: 1000 }), onDidChange: Event.None } as unknown as IEditorConfiguration;
	const layout = new ViewLayout(configuration, lineCount, [], () => Disposable.None);
	let sum = 0;
	layout.onDidScroll(event => { sum += event.scrollTop; });
	layout.onDidContentSizeChange(event => { sum += event.contentHeight; });
	const range = layout.getContentHeight() - 1000;
	check(`${lineCount} lines`, `${layout.getContentHeight()} ${layout.getContentWidth()}`);

	measure(`${lineCount} lines: scroll`, 1, i => {
		layout.setScrollPosition({ scrollTop: i * 57 % range }, ScrollType.Immediate);
		sum += layout.getLinesViewportData().endLineNumber;
	});
	measure(`${lineCount} lines: a line comes and goes`, 2, () => {
		layout.onLinesInserted(50, 50);
		layout.onHeightMaybeChanged();
		sum += layout.getLinesViewportData().endLineNumber;
		layout.onLinesDeleted(50, 50);
		layout.onHeightMaybeChanged();
		sum += layout.getLinesViewportData().endLineNumber;
	});
	measure(`${lineCount} lines: a longer line`, 1, i => {
		layout.setMaxLineWidth(1000 + i % 1000);
		sum += layout.getContentWidth();
	});
	keep(sum);
	layout.dispose();
}
