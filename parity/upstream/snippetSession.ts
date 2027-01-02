import './browserStandIns.js';
import { groupBy } from '../../upstream/src/vs/base/common/arrays.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { commonPrefixLength, getLeadingWhitespace } from '../../upstream/src/vs/base/common/strings.js';
import { URI } from '../../upstream/src/vs/base/common/uri.js';
import { IActiveCodeEditor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { EditOperation, ISingleEditOperation } from '../../upstream/src/vs/editor/common/core/editOperation.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { FormatString, Marker, Placeholder, SnippetParser, Text, TextmateSnippet, Transform, Variable } from '../../upstream/src/vs/editor/contrib/snippet/browser/snippetParser.js';
import { OneSnippet, SnippetSession } from '../../upstream/src/vs/editor/contrib/snippet/browser/snippetSession.js';
import { SelectionBasedVariableResolver } from '../../upstream/src/vs/editor/contrib/snippet/browser/snippetVariables.js';
import { createCodeEditorServices, instantiateTestCodeEditor, TestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { ServiceCollection } from '../../upstream/src/vs/platform/instantiation/common/serviceCollection.js';
import { ILabelService } from '../../upstream/src/vs/platform/label/common/label.js';
import { IWorkspaceContextService } from '../../upstream/src/vs/platform/workspace/common/workspace.js';
import { followBeforeTelling } from './editsWithinEdits.js';
import './snippetParser.js';
import { endQuietly } from './textModel.js';
import { correct } from './viewModel.js';

interface Input {
	text: string;
	steps: [string, any?, any?][];
}

/** Upstream goes by the last text before the variable, which can be in the middle of a line. */
const resolveSelection = SelectionBasedVariableResolver.prototype.resolve;
SelectionBasedVariableResolver.prototype.resolve = function (variable: Variable) {
	const { _model, _selection } = this as any;
	const isSelection = variable.name === 'SELECTION' || variable.name === 'TM_SELECTED_TEXT';
	const value: string = isSelection ? _model.getValueInRange(_selection) : '';
	if (!value || _selection.startLineNumber === _selection.endLineNumber) {
		return resolveSelection.call(this, variable);
	}
	const before = variable.snippet!.toString().substring(0, variable.snippet!.offset(variable));
	const start = before.lastIndexOf('\n') + 1;
	let indentation = getLeadingWhitespace(before, start);
	if (start > 0) {
		const there = getLeadingWhitespace(_model.getLineContent(_selection.startLineNumber), 0, _selection.startColumn - 1);
		indentation = indentation.substring(commonPrefixLength(indentation, there));
	}
	return value.replace(/\n/g, '\n' + indentation);
};

/** Upstream joins a text at the start of an edit to the text before it, and leaves its lines as they are. */
const parseFragment = SnippetParser.prototype.parseFragment;
SnippetParser.prototype.parseFragment = function (value, snippet) {
	const wall = new TextmateSnippet();
	(snippet.children as Marker[]).push(wall);
	const result = parseFragment.call(this, value, snippet);
	(snippet.children as Marker[]).splice(snippet.children.indexOf(wall), 1);
	return result;
};

/** Upstream puts the indentation before an edit again that an edit right before it has taken away. */
const adjustWhitespace = SnippetSession.adjustWhitespace;
SnippetSession.adjustWhitespace = function (model, position, adjustIndentation, snippet, filter) {
	const index = filter && adjustIndentation ? snippet.children.findIndex(child => filter.has(child) && child instanceof Text) : -1;
	const first = snippet.children[index] as Text | undefined;
	const line = first?.value.split(/\r\n|\r|\n/)[0];
	const isAfterLineEnd = first && /[\r\n]$/.test(snippet.toString().substring(0, snippet.offset(first)));
	const result = adjustWhitespace.call(SnippetSession, model, position, adjustIndentation, snippet, filter);
	if (isAfterLineEnd && snippet.children.slice(0, index).every(child => !filter!.has(child) || child.toString() === '')) {
		const now = snippet.children[index] as Text;
		now.value = [model.normalizeIndentation(line!), ...now.value.split('\n').slice(1)].join('\n');
	}
	return result;
};

/** Upstream throws if what one cursor takes the place of reaches another one. */
const fromSelections = SnippetSession.createEditsAndSnippetsFromSelections;
SnippetSession.createEditsAndSnippetsFromSelections = function (...args) {
	const result = fromSelections.apply(SnippetSession, args);
	let last: Range | undefined;
	for (const edit of result.edits.map((edit, i) => ({ edit, i })).sort((a, b) => Range.compareRangesUsingStarts(a.edit.range, b.edit.range) || a.i - b.i).map(({ edit }) => edit)) {
		if (last && Range.getStartPosition(edit.range).isBefore(Range.getEndPosition(last))) {
			const start = Range.getEndPosition(last);
			const end = Range.getEndPosition(edit.range);
			edit.range = Range.fromPositions(start, start.isBefore(end) ? end : start);
		}
		last = Range.lift(edit.range);
	}
	return result;
};

const one = OneSnippet.prototype as any;
const many = SnippetSession.prototype as any;

/** Between two edits the text can remove the white space of a line that it has indented itself. Upstream counts it still. */
const initialize = one.initialize;
one.initialize = function (textChange: unknown) {
	initialize.call(this, textChange);
	const text = this._editor.getModel();
	let { lineNumber } = text.getPositionAt(this._offset);
	for (const child of this._snippet.children) {
		const lines = child.toString().split('\n');
		if (child instanceof Text) {
			const isGone = (line: string, i: number) => i > 0 && line.trim() === '' && text.getLineContent(lineNumber + i) === '';
			child.value = lines.map((line: string, i: number) => isGone(line, i) ? '' : line).join('\n');
		}
		lineNumber += lines.length - 1;
	}
};

/** The snippets into which others go, until the first of those is there. */
let merging: any[] | undefined;

/**
 * Upstream goes by the order of the cursors, which can be another one than that of the places. After an undo several can
 * have the same place, and then the order of their snippets in the text counts.
 */
function sortByPlaces(snippets: any[], others: any[]): void {
	const active = snippets.flatMap(snippet => snippet._placeholderGroups[snippet._placeholderGroupsIdx].map((placeholder: Placeholder) =>
		({ offset: snippet._offset, range: snippet._editor.getModel().getDecorationRange(snippet._placeholderDecorations.get(placeholder)) })));
	const order = active.map((it, i) => ({ ...it, i })).sort((a, b) => Range.compareRangesUsingStarts(a.range, b.range) || a.offset - b.offset || a.i - b.i);
	const sorted = [...others].sort((a, b) => a._offset - b._offset);
	order.forEach(({ i }, rank) => others[i] = sorted[rank]);
}

/** A clone of upstream does not know its parents. */
function adopt(marker: Marker): void {
	for (const child of marker.children) {
		child.parent = marker;
		adopt(child);
	}
}

/** A snippet that is not in the text yet, for the same place. */
function copy(snippet: any): any {
	const clone = snippet._snippet.clone();
	adopt(clone);
	const result: any = new OneSnippet(snippet._editor, clone, snippet._snippetLineLeadingWhitespace);
	result._offset = snippet._offset;
	return result;
}

/** Makes the places of all placeholders again, when the text is as it was after the snippet was inserted. */
many.restore = function () {
	this._snippets = this._inserted.map(copy);
	for (const snippet of this._snippets) {
		snippet.move(true);
	}
};

/** Upstream goes by the order of the edits that undo. The text gives those that touch in the order of their places. */
for (const name of ['insert', 'merge']) {
	const change = many[name];
	many[name] = function (...args: unknown[]) {
		const editor = this._editor;
		const executeEdits = editor.executeEdits;
		editor.executeEdits = (source: unknown, edits: unknown, endCursorState: (edits: any[]) => unknown) => executeEdits.call(editor, source, edits, (undoEdits: any[]) => {
			const result = endCursorState(undoEdits.filter(edit => edit.identifier).sort((a, b) => a.identifier.major - b.identifier.major));
			if (name === 'insert') {
				this._versionInserted = editor.getModel().getAlternativeVersionId();
				this._inserted = this._snippets.map(copy);
			}
			return result;
		});
		merging = this._snippets;
		try {
			change.apply(this, args);
		} finally {
			merging = undefined;
			delete editor.executeEdits;
		}
	};
}

const hidden = new WeakMap<Placeholder, Transform | undefined>();
const transformOf = (placeholder: Placeholder) => hidden.has(placeholder) ? hidden.get(placeholder) : placeholder.transform;

/** Upstream gives the lines of the value their depth once more, each time that the user goes on. */
function withDepth(transform: Transform, indent: (text: string) => string): Transform {
	const result = transform.clone();
	(result as any)._children = transform.children.map(part => part instanceof Text
		? new Text(indent(part.value))
		: new FormatString((part as FormatString).index, (part as FormatString).shorthandName, (part as FormatString).ifValue && indent((part as FormatString).ifValue!), (part as FormatString).elseValue && indent((part as FormatString).elseValue!)));
	return result;
}

/** Upstream makes changes that change nothing, and throws if one place lies in another, or if two meet in the middle of a character after an undo. */
function transform(snippets: any[], editor: IActiveCodeEditor): void {
	const model = editor.getModel();
	let edits: ISingleEditOperation[] = [];
	const changed = new Map<Placeholder, ISingleEditOperation>();
	for (const snippet of snippets) {
		for (const placeholder of snippet._placeholderGroups[snippet._placeholderGroupsIdx] ?? []) {
			const transform = transformOf(placeholder);
			const place = transform && model.getDecorationRange(snippet._placeholderDecorations.get(placeholder));
			if (place) {
				const range = model.validateRange(place);
				const depth = snippet._depths?.get(placeholder) ?? snippet._snippetLineLeadingWhitespace;
				const value = model.getValueInRange(range);
				const result = withDepth(transform, text => text.split('\n').map((line, i) => i > 0 ? model.normalizeIndentation(depth + line) : line).join('\n')).resolve(value);
				if (result !== value) {
					changed.set(placeholder, EditOperation.replace(range, result));
				}
			}
		}
	}
	edits = [...changed].filter(([placeholder]) => {
		for (let marker: Marker = placeholder.parent; marker; marker = marker.parent) {
			if (changed.has(marker as Placeholder)) {
				return false;
			}
		}
		return true;
	}).map(([, edit]) => edit);
	edits = edits.map((edit, i) => ({ edit, i })).sort((a, b) => Range.compareRangesUsingStarts(a.edit.range, b.edit.range) || a.i - b.i).map(({ edit }) => edit);
	let last: Range | undefined;
	edits = edits.filter(({ range }) => {
		const isFree = !last || Range.getEndPosition(last).isBeforeOrEqual(Range.getStartPosition(range));
		last = isFree ? Range.lift(range) : last;
		return isFree;
	});
	if (edits.length > 0) {
		editor.executeEdits('snippet.placeholderTransform', edits);
	}
}

/** Upstream also transforms places that it leaves out because they are gone. */
const move = many._move;
many._move = function (fwd: boolean | undefined) {
	if (fwd !== undefined) {
		transform(this._snippets, this._editor);
	}
	const placeholders: Placeholder[] = this._snippets.flatMap((snippet: any) => snippet._snippet.placeholders);
	for (const placeholder of placeholders) {
		if (placeholder.transform) {
			hidden.set(placeholder, placeholder.transform);
			placeholder.transform = undefined;
		}
	}
	const result = move.call(this, fwd);
	for (const placeholder of placeholders) {
		placeholder.transform = transformOf(placeholder);
	}
	return result;
};

/** Upstream forgets how deep the line stands into which an inner snippet goes, and what was inside of its place. */
const merge = one.merge;
one.merge = function (others: any[]) {
	if (merging) {
		sortByPlaces(merging, others);
		merging = undefined;
	}
	const nested = others.slice(0, this.activePlaceholderCount);
	// It gives those inside of the last place the first numbers.
	const active: Placeholder[] = this._placeholderGroups[this._placeholderGroupsIdx];
	const isLast = active[0].isFinalTabstop;
	if (isLast) {
		active.forEach(placeholder => placeholder.index = 1000);
	}
	merge.call(this, others);
	if (isLast) {
		const placeholders: Placeholder[] = this._snippet.placeholders;
		const last = Math.max(...placeholders.map(({ index }) => index));
		placeholders.forEach(placeholder => placeholder.index = placeholder.index === last ? 0 : placeholder.index);
		this._placeholderGroups = groupBy(placeholders, Placeholder.compareByIndex);
	}
	this._depths ??= new Map();
	for (const other of nested) {
		for (const placeholder of other._snippet.placeholders) {
			this._depths.set(placeholder, other._snippetLineLeadingWhitespace);
		}
	}
	const left = new Set(this._snippet.placeholders);
	for (const [placeholder, id] of this._placeholderDecorations) {
		if (!left.has(placeholder)) {
			this._editor.removeDecorations([id]);
			this._placeholderDecorations.delete(placeholder);
		}
	}
};

/** Upstream throws if a place is not there at every cursor. */
const isWithin = many.isSelectionWithinPlaceholders;
many.isSelectionWithinPlaceholders = function () {
	if (!this.hasPlaceholder) {
		return false;
	}
	const snippets: any[] = this._snippets;
	const possible: Map<number, Range[]>[] = snippets.map(snippet => snippet.computePossibleSelections());
	snippets.forEach((snippet, i) => snippet.computePossibleSelections = () => new Map([...possible[i]].filter(([index]) => possible.every(map => map.has(index)))));
	const result = isWithin.call(this);
	snippets.forEach(snippet => delete snippet.computePossibleSelections);
	return result;
};

export function snippetSession(input: Input): unknown {
	const store = new DisposableStore();
	const services = createCodeEditorServices(store, new ServiceCollection(
		[ILabelService, { getUriLabel: (uri: URI) => uri.fsPath } as any],
		[IWorkspaceContextService, { getWorkspace: () => ({ id: '', folders: [] }) } as any],
	));
	const configurations = services.get(ILanguageConfigurationService);
	const text = store.add(instantiateTextModel(services, input.text, null, {
		bracketColorizationOptions: { enabled: false, independentColorPoolPerBracketType: false },
	}, URI.file('/foo/bar.baz.txt')));
	endQuietly(text);
	followBeforeTelling(text);
	const editor = store.add(instantiateTestCodeEditor(services, text, {})) as unknown as TestCodeEditor & IActiveCodeEditor;
	correct(editor.getViewModel()! as any);
	let session: SnippetSession | undefined;
	try {
		return input.steps.map(([name, first, second]) => {
			const options = second && { overwriteBefore: 0, overwriteAfter: 0, adjustWhitespace: true, clipboardText: undefined, overtypingCapturer: undefined, ...second };
			switch (name) {
				case 'select': editor.setSelections((first as [number, number, number, number][]).map(selection => new Selection(...selection))); break;
				case 'type': editor.trigger('keyboard', 'type', { text: first }); break;
				case 'cut': editor.trigger('keyboard', 'cut', {}); break;
				case 'undo': text.undo(); break;
				case 'insert':
					session?.dispose();
					session = new SnippetSession(editor, first, options, configurations);
					session.insert();
					break;
				case 'edits': {
					session?.dispose();
					const edits = first.map(([range, template, keepWhitespace]: any) => ({ range: text.validateRange(new Range(...range as [number, number, number, number])), template, keepWhitespace: keepWhitespace ?? undefined }));
					const sorted = edits.map(({ range }: any) => range).sort(Range.compareRangesUsingStarts);
					session = undefined;
					// Upstream throws.
					if (!sorted.some((range: Range, i: number) => i > 0 && range.getStartPosition().isBefore(sorted[i - 1].getEndPosition()))) {
						session = new SnippetSession(editor, edits, options, configurations);
						session.insert();
					}
					break;
				}
				case 'merge': if (session?.hasPlaceholder) { session.merge(first, options); } break;
				case 'next': if (session?.hasPlaceholder) { session.next(); } break;
				case 'previous': if (session?.hasPlaceholder) { session.prev(); } break;
			}
			const choice = session?.activeChoice;
			return [
				text.getValue(),
				editor.getSelections()!.map(String),
				text.getAllDecorations().filter(({ options }) => options.className?.endsWith('snippet-placeholder')).map(({ range, options }) => `${range} ${options.className}`).sort(),
				...session ? [
					session.hasPlaceholder, session.isAtFirstPlaceholder, session.isAtLastPlaceholder, session.hasChoice,
					choice ? [choice.choice.options.map(String), String(choice.range)] : null,
					session.isSelectionWithinPlaceholders(),
					String(session.hasPlaceholder ? session.getEnclosingRange() ?? null : null),
				] : [],
			];
		});
	} finally {
		session?.dispose();
		store.dispose();
	}
}
