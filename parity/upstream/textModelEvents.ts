import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { StringText } from '../../upstream/src/vs/editor/common/core/text/abstractText.js';
import { ProviderId, VersionedExtensionId } from '../../upstream/src/vs/editor/common/languages.js';
import { InjectedTextOptions, TextModelResolvedOptions } from '../../upstream/src/vs/editor/common/model.js';
import { LineFontChangingDecoration, LineHeightChangingDecoration } from '../../upstream/src/vs/editor/common/model/decorationProvider.js';
import { ModelDecorationInjectedTextOptions, ModelDecorationOptions } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { EditDeltaInfo, EditSources, EditSuggestionId, isAiEdit, isUserEdit, TextModelEditSource } from '../../upstream/src/vs/editor/common/textModelEditSource.js';
import { InternalModelContentChangeEvent, LineInjectedText, ModelLineHeightChanged, ModelLineHeightChangedEvent, ModelRawChange, ModelRawContentChangedEvent, ModelRawEOLChanged, ModelRawFlush, ModelRawLineChanged, ModelRawLinesDeleted, ModelRawLinesInserted, RawContentChangedType } from '../../upstream/src/vs/editor/common/textModelEvents.js';
import { RawEdit, toEdit } from './stringEdit.js';

type RawInjected = { content: string; widthInEm: number | null } | null;
interface RawEvent {
	changes: [kind: number, a: number, b: number, count: number][];
	versionId: number;
	flags: number;
}

function toInjected(raw: RawInjected): InjectedTextOptions | null {
	return raw && { content: raw.content, widthInEm: raw.widthInEm ?? undefined };
}

function toRawChange([kind, a, b, count]: RawEvent['changes'][number]): ModelRawChange {
	switch (kind) {
		case 0: return new ModelRawFlush();
		case 1: return new ModelRawLineChanged(a, b);
		case 2: return new ModelRawLinesDeleted(a, b, count);
		case 3: return new ModelRawLinesInserted(a, b, count);
		default: return new ModelRawEOLChanged();
	}
}

function toEvent({ changes, versionId, flags }: RawEvent): InternalModelContentChangeEvent {
	const raw = new ModelRawContentChangedEvent(changes.map(toRawChange), versionId, !!(flags & 1), !!(flags & 2));
	raw.resultingSelection = [];
	return new InternalModelContentChangeEvent(raw, {
		changes: changes.map((_, i) => ({ range: new Range(1, 1, 1, 1), rangeOffset: i, rangeLength: 0, text: String(versionId) })),
		eol: flags & 1 ? '\n' : '\r\n',
		versionId,
		isUndoing: !!(flags & 1),
		isRedoing: !!(flags & 2),
		isFlush: !!(flags & 4),
		isEolChange: !!(flags & 8),
		detailedReasons: [EditSources.unknown({ name: String(versionId) })],
		detailedReasonsChangeLengths: [changes.length],
	});
}

function showChange(change: ModelRawChange): unknown {
	switch (change.changeType) {
		case RawContentChangedType.Flush: return 1;
		case RawContentChangedType.LineChanged: return [2, change.lineNumber, change.lineNumberPostEdit];
		case RawContentChangedType.LinesDeleted: return [3, change.fromLineNumber, change.toLineNumber, change.lastUntouchedLinePostEdit];
		case RawContentChangedType.LinesInserted: return [4, change.fromLineNumber, change.fromLineNumberPostEdit, change.count, change.toLineNumber, change.toLineNumberPostEdit];
		case RawContentChangedType.EOLChanged: return 5;
	}
}

function showEvent({ rawContentChangedEvent: raw, contentChangedEvent: change }: InternalModelContentChangeEvent): unknown {
	return [
		raw.changes.map(showChange),
		raw.versionId,
		raw.isUndoing,
		raw.isRedoing,
		raw.resultingSelection === null,
		[1, 2, 3, 4, 5].map(type => raw.containsEvent(type)),
		change.changes.map(change => [change.rangeOffset, change.text]),
		change.eol,
		change.versionId,
		change.isUndoing,
		change.isRedoing,
		change.isFlush,
		change.isEolChange,
		change.detailedReasons.map(reason => reason.getType()),
		change.detailedReasonsChangeLengths,
	];
}

export function textModelEvents(input: { text: string; decorations: { range: [number, number, number, number]; before: RawInjected; after: RawInjected }[]; events: [RawEvent, RawEvent]; lines: number[]; range: [number, number] }): unknown {
	const injected = LineInjectedText.fromDecorations(input.decorations.map(({ range, before, after }, i) => ({
		id: String(i),
		ownerId: i,
		range: new Range(...range),
		options: ModelDecorationOptions.createDynamic({ description: 'test', before: toInjected(before), after: toInjected(after) }),
	})));
	const line = injected.filter(text => text.lineNumber === 1);
	const [a, b] = input.events.map(toEvent);
	const heights = new ModelLineHeightChangedEvent(input.lines.map(line => new ModelLineHeightChanged(0, '', line, null)));
	const [start, count] = input.range;
	const changed = injected.length > 0 ? injected[0].withText('new') : null;

	return [
		injected.map(({ ownerId, lineNumber, column, options, order }) => [ownerId, lineNumber, column, options.content, options.widthInEm ?? null, order]),
		LineInjectedText.applyInjectedText(input.text, line),
		LineInjectedText.applyInjectedText(input.text, null),
		LineInjectedText.getFixedWidthInjectedTextRanges(line).map(({ startOffset, endOffset, widthInEm }) => [startOffset, endOffset, widthInEm]),
		...(changed ? [[changed.column, changed.options.content, changed.options.widthInEm ?? null]] : []),
		showEvent(a),
		showEvent(a.merge(b)),
		heights.affects(new Range(start, 1, start + count, 1)),
		heights.affects(new Position(start, 1)),
	];
}

export function textModelEditSource(input: { names: (string | null)[]; kind: number; flag: boolean; filter: Record<string, boolean>; text: string; edit: RawEdit }): unknown {
	const [a, b, c, d, e, f, g, h, i] = input.names.map(name => name ?? undefined);
	const { flag, text } = input;
	const provider = flag ? new ProviderId(a, b, c) : undefined;
	const extension = VersionedExtensionId.tryCreate(a, b);
	const kinds = ['compositionType', 'compositionEnd', 'type', 'paste', 'cut', 'executeCommands', 'executeCommand'] as const;
	const delta = (info: EditDeltaInfo) => [info.linesAdded, info.linesRemoved, info.charsAdded, info.charsRemoved];

	const sources: TextModelEditSource[] = [
		EditSources.unknown({ name: a }),
		EditSources.rename(a, b ?? ''),
		EditSources.chatApplyEdits({
			modelId: a, autoTier: b, fusionModel: c, sessionId: d, requestId: e, languageId: f ?? '', mode: g, extensionId: extension,
			codeBlockSuggestionId: h === undefined ? undefined : EditSuggestionId.newId(() => h), harness: i, agentSessionId: h, chatSessionId: g,
		}),
		EditSources.agentHostChatApplyEdits({ modelId: a, autoTier: b, fusionModel: c, sessionId: d ?? '', requestId: e ?? '', harness: f ?? '', agentSessionId: g, chatSessionId: h }),
		EditSources.chatUndoEdits(),
		EditSources.chatReset(),
		EditSources.inlineCompletionAccept({ nes: flag, requestUuid: d ?? '', languageId: e ?? '', providerId: provider, correlationId: f }),
		EditSources.inlineCompletionPartialAccept({ nes: flag, requestUuid: d ?? '', languageId: e ?? '', providerId: provider, correlationId: f, type: flag ? 'word' : 'line' }),
		EditSources.inlineChatApplyEdit({ modelId: a, autoTier: b, requestId: c, sessionId: d, languageId: e ?? '', extensionId: extension }),
		EditSources.reloadFromDisk(),
		EditSources.cursor({ kind: kinds[input.kind], detailedSource: a }),
		EditSources.setValue(),
		EditSources.eolChange(),
		EditSources.applyEdits(),
		EditSources.snippet(),
		EditSources.suggest({ providerId: provider }),
		EditSources.codeAction({ kind: a, providerId: provider }),
	];
	// A property that has no value and that the filter asks for: undefined here, null in Dart
	const filtered = (source: TextModelEditSource) => source.toKey(1, input.filter).replaceAll(':undefined', ':null');
	return [
		...sources.map(source => [
			source.toString(),
			source.metadata.source,
			source.getType(),
			...[0, 1, 2, 3].map(level => source.toKey(level)),
			filtered(source),
			isAiEdit(source),
			isUserEdit(source),
		]),
		String(provider ?? null),
		provider?.toStringWithoutVersion() ?? null,
		String(extension ?? null),
		delta(EditDeltaInfo.fromText(text)),
		delta(EditDeltaInfo.fromEdit(toEdit(input.edit, text.length), new StringText(text))),
	];
}

const names = ['className', 'blockClassName', 'glyphMarginClassName', 'linesDecorationsClassName', 'lineNumberClassName', 'firstLineDecorationClassName', 'marginClassName', 'inlineClassName', 'beforeContentClassName', 'afterContentClassName', 'fontSize', 'fontFamily', 'fontWeight', 'fontStyle'];

interface RawOptions { tabSize: number; indentSize: number | 'tabSize'; flags: number }

const resolve = ({ tabSize, indentSize, flags }: RawOptions) => new TextModelResolvedOptions({
	tabSize,
	indentSize,
	insertSpaces: !!(flags & 1),
	defaultEOL: flags & 2 ? 2 : 1,
	trimAutoWhitespace: !!(flags & 4),
	bracketPairColorizationOptions: { enabled: !!(flags & 8), independentColorPoolPerBracketType: !!(flags & 16) },
});

export function modelOptions(input: { options: [RawOptions, RawOptions]; names: (string | null)[]; lineHeight: number | null; flags: number; stickiness: number; zIndex: number; lane: number; injected: [string | null, number | null] }): unknown {
	const [a, b] = input.options.map(resolve);
	const event = a.createChangeEvent(b);
	const flag = (bit: number) => (input.flags & 1 << bit) !== 0;
	const { lane } = input;
	const [content, width] = input.injected;
	const injected: InjectedTextOptions = {
		content: content ?? '',
		inlineClassName: content,
		inlineClassNameAffectsLetterSpacing: flag(0),
		widthInEm: width ?? undefined,
		cursorStops: lane,
	};
	const options = ModelDecorationOptions.createDynamic({
		...Object.fromEntries(names.map((name, i) => [name, input.names[i]])),
		description: 'test',
		stickiness: input.stickiness,
		shouldFillLineOnLineBreak: flag(0),
		blockIsAfterEnd: flag(1),
		blockDoesNotCollapse: flag(2),
		isWholeLine: flag(3),
		showIfCollapsed: flag(4),
		collapseOnReplaceEdit: flag(5),
		zIndex: input.zIndex,
		glyphMargin: lane === 0 ? undefined : { position: lane, persistLane: flag(6) },
		lineHeight: input.lineHeight,
		linesDecorationsTooltip: input.names[0],
		inlineClassNameAffectsLetterSpacing: flag(7),
		after: flag(8) ? injected : null,
		before: flag(9) ? injected : null,
		hideInCommentTokens: flag(1),
		hideInStringTokens: flag(2),
		textDirection: flag(0) ? 1 : null,
	});
	const show = (text: ModelDecorationInjectedTextOptions | null) => text &&
		[text.content, text.inlineClassName, text.inlineClassNameAffectsLetterSpacing, text.widthInEm ?? null, text.cursorStops ?? 0];

	return [
		[a.tabSize, a.indentSize, String(a.originalIndentSize), a.insertSpaces],
		a.equals(b),
		[event.tabSize, event.indentSize, event.insertSpaces, event.trimAutoWhitespace],
		options.stickiness,
		options.className,
		options.shouldFillLineOnLineBreak,
		options.blockClassName,
		options.blockIsAfterEnd,
		options.blockDoesNotCollapse ?? null,
		options.isWholeLine,
		options.showIfCollapsed,
		options.collapseOnReplaceEdit,
		options.zIndex,
		options.glyphMarginClassName,
		options.glyphMargin ? options.glyphMargin.position - 1 : null,
		options.glyphMargin ? options.glyphMargin.persistLane ?? false : null,
		options.lineHeight,
		options.fontSize,
		options.affectsFont,
		options.linesDecorationsClassName,
		options.linesDecorationsTooltip,
		options.lineNumberClassName,
		options.firstLineDecorationClassName,
		options.marginClassName,
		options.inlineClassName,
		options.inlineClassNameAffectsLetterSpacing,
		options.beforeContentClassName,
		options.afterContentClassName,
		show(options.after),
		show(options.before),
		options.hideInCommentTokens,
		options.hideInStringTokens,
		options.textDirection ?? null,
		LineFontChangingDecoration.toKey(new LineFontChangingDecoration(lane, 'a', input.flags)) === LineHeightChangingDecoration.toKey(new LineHeightChangingDecoration(1, 'a', input.flags, null)),
	];
}
