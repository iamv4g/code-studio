// Runs the original TypeScript. Usage: node upstream.mjs <cases.jsonl> <results.jsonl>
import './linux.js';
import { runBatches } from '../batches.mjs';
import './emptyTokenLists.js';
import './linesWithoutBrackets.js';
import { addCursors } from './addCursors.js';
import { annotations } from './annotations.js';
import { arrays } from './arrays.js';
import { arraysFind } from './arraysFind.js';
import { bracketParser } from './bracketParser.js';
import { bracketEdits, bracketLength, bracketTree } from './bracketTree.js';
import { cancellation } from './cancellation.js';
import { changeCase } from './changeCase.js';
import { charCode } from './charCode.js';
import { characterClassifier } from './characterClassifier.js';
import { codeEditor } from './codeEditor.js';
import { collation } from './collation.js';
import { color } from './color.js';
import { columnRange } from './columnRange.js';
import { completionItemKinds } from './completionItemKinds.js';
import { cursorCommands } from './cursorCommands.js';
import { cursorConfiguration } from './cursorConfiguration.js';
import { cursorController } from './cursorController.js';
import { cursorTyping } from './cursorTyping.js';
import { cursorDelete, cursorWords } from './cursorWords.js';
import { cursors } from './cursors.js';
import { debounce } from './debounce.js';
import { defaultLinesDiff, packageLinesDiff } from './defaultLinesDiff.js';
import { diffAlgorithms } from './diffAlgorithms.js';
import { editOperation } from './editOperation.js';
import { editStack } from './editStack.js';
import { editorConfiguration } from './editorConfiguration.js';
import { editorLayout } from './editorLayout.js';
import { eolCounter } from './eolCounter.js';
import { errors } from './errors.js';
import { event } from './event.js';
import { completionModel } from './completionModel.js';
import { suggestController } from './suggestController.js';
import { suggestModel } from './suggestModel.js';
import { wordSuggestions } from './wordSuggestions.js';
import { fuzzyScore } from './fuzzyScore.js';
import { glob } from './glob.js';
import { hierarchicalKind } from './hierarchicalKind.js';
import { indentation } from './indentation.js';
import { indentationCommands } from './indentationCommands.js';
import { intervalTree } from './intervalTree.js';
import { languageFeatures } from './languageFeatures.js';
import { languageRegistry, tokenizationRegistry } from './languageRegistry.js';
import { languageService } from './languageService.js';
import { languageBrackets, languageSupports } from './languageSupports.js';
import { lcsDiff } from './lcsDiff.js';
import { legacyLinesDiff } from './legacyLinesDiff.js';
import { lifecycle } from './lifecycle.js';
import { lineBreaks } from './lineBreaks.js';
import { lineEdit } from './lineEdit.js';
import { lineProjection } from './lineProjection.js';
import { linesLayout } from './linesLayout.js';
import { smartSelect } from './smartSelect.js';
import { snippetController } from './snippetController.js';
import { snippetParser } from './snippetParser.js';
import { snippetSession } from './snippetSession.js';
import { bracketCommands } from './bracketCommands.js';
import { bracketFrames } from './bracketFrames.js';
import { caretCommands } from './caretCommands.js';
import { comments } from './comments.js';
import { linesOperations } from './linesOperations.js';
import { lineRangeMapping } from './lineRangeMapping.js';
import { linesSliceCharSequence } from './linesSliceCharSequence.js';
import { sequenceOptimizations } from './sequenceOptimizations.js';
import { lineRange } from './lineRange.js';
import { lineTokens } from './lineTokens.js';
import { linkedList } from './linkedList.js';
import { liveMap } from './liveMap.js';
import { liveSet } from './liveSet.js';
import { modelUtils } from './modelUtils.js';
import { contiguousTokens, contiguousTokensLongRun, contiguousTokensStore, sparseTokens, sparseTokensStore } from './multilineTokens.js';
import { observables } from './observables.js';
import { offsetRange } from './offsetRange.js';
import { path } from './path.js';
import { pieceTree } from './pieceTree.js';
import { pieceTreeSearch } from './pieceTreeSearch.js';
import { position } from './position.js';
import { projectionData } from './projectionData.js';
import { range } from './range.js';
import { rangeMapping } from './rangeMapping.js';
import { rect } from './rect.js';
import { regex, regexScanner, regexSyntax } from './regex.js';
import { findController } from './findController.js';
import { findModel } from './findModel.js';
import { folding } from './folding.js';
import { foldingModel } from './foldingModel.js';
import { foldingRegions } from './foldingRegions.js';
import { foldingSyntax } from './foldingSyntax.js';
import { replacePattern } from './replacePattern.js';
import { rgba } from './rgba.js';
import { scrollable } from './scrollable.js';
import { selection } from './selection.js';
import { stringEdit } from './stringEdit.js';
import { stringsScenario } from './strings.js';
import { symbolKinds } from './symbolKinds.js';
import { textBuffer } from './textBuffer.js';
import { textChange } from './textChange.js';
import { textEdit } from './textEdit.js';
import { textLength } from './textLength.js';
import { textModel, typing } from './textModel.js';
import { textModelBrackets } from './textModelBrackets.js';
import { modelOptions, textModelEditSource, textModelEvents } from './textModelEvents.js';
import { textModelSearch } from './textModelSearch.js';
import { rangePriorityQueue, textModelTokens, tokenizationStates } from './textModelTokens.js';
import { textToCopy } from './textToCopy.js';
import { screenReaderPage } from './screenReaderPage.js';
import { textToHtml } from './textToHtml.js';
import { textmateLines } from './textmate.js';
import { textmateColors } from './textmate_colors.js';
import { textmatePlist } from './textmate_plist.js';
import { textmateTheme } from './textmate_theme.js';
import { colorValues, modelColors, themeColors } from './themeColors.js';
import { uint } from './uint.js';
import { undoRedo } from './undoRedo.js';
import { unicode } from './unicode.js';
import { uri } from './uri.js';
import { marginDecorations } from './marginDecorations.js';
import { mouseTarget } from './mouseTarget.js';
import { multicursor } from './multicursor.js';
import { wordHighlights } from './wordHighlights.js';
import { scrollCommands } from './scrollCommands.js';
import { viewController } from './viewController.js';
import { viewDecorations } from './viewDecorations.js';
import { viewLayout } from './viewLayout.js';
import { viewLines } from './viewLines.js';
import { scrollbar } from './scrollbar.js';
import { wheelZoom } from './wheelZoom.js';
import { viewModel } from './viewModel.js';
import { viewModelEvents } from './viewModelEvents.js';
import { viewModelLines } from './viewModelLines.js';
import { viewLineRenderer } from './viewLineRenderer.js';
import { viewZones } from './viewZones.js';
import { editorWidgets } from './editorWidgets.js';
import { glyphLanes, overviewZones } from './viewMargins.js';
import { indentGuides } from './indentGuides.js';
import { blockDecorations } from './blockDecorations.js';
import { overviewMarks } from './overviewMarks.js';
import { whitespace } from './whitespace.js';
import { words } from './words.js';

const scenarios: Record<string, (input: any) => unknown> = {
	annotations,
	arrays,
	arraysFind,
	bracketEdits,
	bracketLength,
	bracketParser,
	bracketTree,
	cancellation,
	changeCase,
	charCode,
	characterClassifier,
	codeEditor,
	collation,
	color,
	colorValues,
	modelColors,
	columnRange,
	completionItemKinds,
	contiguousTokens,
	contiguousTokensStore,
	contiguousTokensLongRun,
	cursorCommands,
	cursorConfiguration,
	cursorController,
	cursorDelete,
	cursorTyping,
	cursorWords,
	indentation,
	indentationCommands,
	cursors,
	debounce,
	diffAlgorithms,
	editOperation,
	editStack,
	editorConfiguration,
	editorLayout,
	eolCounter,
	errors,
	event,
	glob,
	completionModel,
	suggestModel,
	wordSuggestions,
	suggestController,
	fuzzyScore,
	hierarchicalKind,
	intervalTree,
	languageBrackets,
	languageFeatures,
	languageRegistry,
	languageService,
	languageSupports,
	lcsDiff,
	legacyLinesDiff,
	lifecycle,
	glyphLanes,
	lineBreaks,
	lineEdit,
	lineProjection,
	linesLayout,
	linesOperations,
	bracketCommands,
	bracketFrames,
	caretCommands,
	addCursors,
	smartSelect,
	snippetController,
	snippetParser,
	snippetSession,
	comments,
	lineRange,
	lineRangeMapping,
	linesSliceCharSequence,
	sequenceOptimizations,
	defaultLinesDiff,
	packageLinesDiff,
	lineTokens,
	textToHtml,
	textToCopy,
	screenReaderPage,
	linkedList,
	liveMap,
	modelOptions,
	liveSet,
	modelUtils,
	observables,
	offsetRange,
	path,
	pieceTree,
	pieceTreeSearch,
	overviewZones,
	position,
	projectionData,
	range,
	rangeMapping,
	rangePriorityQueue,
	rect,
	regex,
	regexScanner,
	regexSyntax,
	findController,
	findModel,
	folding,
	foldingModel,
	foldingRegions,
	foldingSyntax,
	replacePattern,
	rgba,
	scrollable,
	selection,
	sparseTokens,
	sparseTokensStore,
	stringEdit,
	strings: stringsScenario,
	symbolKinds,
	textBuffer,
	textChange,
	textEdit,
	textLength,
	textModel,
	typing,
	textModelBrackets,
	textModelEditSource,
	textModelEvents,
	textModelSearch,
	textModelTokens,
	textmateColors,
	textmateLines,
	textmatePlist,
	textmateTheme,
	themeColors,
	tokenizationRegistry,
	tokenizationStates,
	uint,
	undoRedo,
	unicode,
	uri,
	scrollCommands,
	viewController,
	marginDecorations,
	mouseTarget,
	multicursor,
	wordHighlights,
	viewDecorations,
	viewLayout,
	viewLines,
	scrollbar,
	wheelZoom,
	indentGuides,
	overviewMarks,
	blockDecorations,
	whitespace,
	viewModel,
	viewModelEvents,
	viewModelLines,
	viewZones,
	editorWidgets,
	viewLineRenderer,
	words,
};

const [casesPath, resultsPath] = process.argv.slice(2);
await runBatches(casesPath, resultsPath, async (line: string) => {
	const cases: Record<string, unknown[]> = JSON.parse(line);
	const results: Record<string, unknown[]> = {};
	for (const [name, inputs] of Object.entries(cases)) {
		const run = scenarios[name];
		if (!run) {
			throw new Error(`No upstream scenario "${name}"`);
		}
		results[name] = [];
		for (const input of inputs) {
			let result: unknown;
			try {
				result = run(input);
				// Only then, because waiting costs time.
				if (result instanceof Promise) {
					result = await result;
				}
			} catch {
				result = { threw: true };
			}
			results[name].push(result ?? null);
		}
	}
	return JSON.stringify(results);
});
