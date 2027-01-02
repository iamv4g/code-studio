/// All scenarios. Add a new one here and in `parity/upstream/main.ts`.
library;

import 'scenario.dart';
import 'scenarios/add_cursors.dart';
import 'scenarios/annotations.dart';
import 'scenarios/arrays.dart';
import 'scenarios/arrays_find.dart';
import 'scenarios/block_decorations.dart';
import 'scenarios/bracket_commands.dart';
import 'scenarios/bracket_frames.dart';
import 'scenarios/bracket_parser.dart';
import 'scenarios/bracket_tree.dart';
import 'scenarios/cancellation.dart';
import 'scenarios/caret_commands.dart';
import 'scenarios/change_case.dart';
import 'scenarios/char_code.dart';
import 'scenarios/character_classifier.dart';
import 'scenarios/code_editor.dart';
import 'scenarios/collation.dart';
import 'scenarios/color.dart';
import 'scenarios/column_range.dart';
import 'scenarios/comments.dart';
import 'scenarios/completion_item_kinds.dart';
import 'scenarios/completion_model.dart';
import 'scenarios/cursor_commands.dart';
import 'scenarios/cursor_configuration.dart';
import 'scenarios/cursor_controller.dart';
import 'scenarios/cursor_typing.dart';
import 'scenarios/cursor_words.dart';
import 'scenarios/cursors.dart';
import 'scenarios/debounce.dart';
import 'scenarios/default_lines_diff.dart';
import 'scenarios/diff_algorithms.dart';
import 'scenarios/edit_operation.dart';
import 'scenarios/edit_stack.dart';
import 'scenarios/editor_configuration.dart';
import 'scenarios/editor_layout.dart';
import 'scenarios/editor_widgets.dart';
import 'scenarios/eol_counter.dart';
import 'scenarios/errors.dart';
import 'scenarios/event.dart';
import 'scenarios/find_controller.dart';
import 'scenarios/find_model.dart';
import 'scenarios/folding.dart';
import 'scenarios/folding_model.dart';
import 'scenarios/folding_regions.dart';
import 'scenarios/folding_syntax.dart';
import 'scenarios/fuzzy_score.dart';
import 'scenarios/glob.dart';
import 'scenarios/hierarchical_kind.dart';
import 'scenarios/indent_guides.dart';
import 'scenarios/indentation.dart';
import 'scenarios/indentation_commands.dart';
import 'scenarios/interval_tree.dart';
import 'scenarios/language_features.dart';
import 'scenarios/language_registry.dart';
import 'scenarios/language_service.dart';
import 'scenarios/language_supports.dart';
import 'scenarios/lcs_diff.dart';
import 'scenarios/legacy_lines_diff.dart';
import 'scenarios/lifecycle.dart';
import 'scenarios/line_breaks.dart';
import 'scenarios/line_edit.dart';
import 'scenarios/line_projection.dart';
import 'scenarios/line_range.dart';
import 'scenarios/line_range_mapping.dart';
import 'scenarios/line_tokens.dart';
import 'scenarios/lines_layout.dart';
import 'scenarios/lines_operations.dart';
import 'scenarios/lines_slice_char_sequence.dart';
import 'scenarios/linked_list.dart';
import 'scenarios/live_map.dart';
import 'scenarios/live_set.dart';
import 'scenarios/margin_decorations.dart';
import 'scenarios/model_utils.dart';
import 'scenarios/mouse_target.dart';
import 'scenarios/multicursor.dart';
import 'scenarios/multiline_tokens.dart';
import 'scenarios/observables.dart';
import 'scenarios/offset_range.dart';
import 'scenarios/overview_marks.dart';
import 'scenarios/path.dart';
import 'scenarios/piece_tree.dart';
import 'scenarios/piece_tree_search.dart';
import 'scenarios/position.dart';
import 'scenarios/projection_data.dart';
import 'scenarios/range.dart';
import 'scenarios/range_mapping.dart';
import 'scenarios/rect.dart';
import 'scenarios/regex.dart';
import 'scenarios/replace_pattern.dart';
import 'scenarios/rgba.dart';
import 'scenarios/screen_reader_page.dart';
import 'scenarios/scroll_commands.dart';
import 'scenarios/scrollable.dart';
import 'scenarios/scrollbar.dart';
import 'scenarios/selection.dart';
import 'scenarios/sequence_optimizations.dart';
import 'scenarios/smart_select.dart';
import 'scenarios/snippet_controller.dart';
import 'scenarios/snippet_parser.dart';
import 'scenarios/snippet_session.dart';
import 'scenarios/string_edit.dart';
import 'scenarios/strings.dart';
import 'scenarios/suggest_controller.dart';
import 'scenarios/suggest_model.dart';
import 'scenarios/symbol_kinds.dart';
import 'scenarios/text_buffer.dart';
import 'scenarios/text_change.dart';
import 'scenarios/text_edit.dart';
import 'scenarios/text_length.dart';
import 'scenarios/text_model.dart';
import 'scenarios/text_model_brackets.dart';
import 'scenarios/text_model_events.dart';
import 'scenarios/text_model_search.dart';
import 'scenarios/text_model_tokens.dart';
import 'scenarios/text_to_copy.dart';
import 'scenarios/text_to_html.dart';
import 'scenarios/textmate.dart';
import 'scenarios/textmate_colors.dart';
import 'scenarios/textmate_plist.dart';
import 'scenarios/textmate_theme.dart';
import 'scenarios/theme_colors.dart';
import 'scenarios/uint.dart';
import 'scenarios/undo_redo.dart';
import 'scenarios/unicode.dart';
import 'scenarios/uri.dart';
import 'scenarios/view_controller.dart';
import 'scenarios/view_decorations.dart';
import 'scenarios/view_layout.dart';
import 'scenarios/view_line_renderer.dart';
import 'scenarios/view_lines.dart';
import 'scenarios/view_margins.dart';
import 'scenarios/view_model.dart';
import 'scenarios/view_model_events.dart';
import 'scenarios/view_model_lines.dart';
import 'scenarios/view_zones.dart';
import 'scenarios/wheel_zoom.dart';
import 'scenarios/whitespace.dart';
import 'scenarios/word_highlights.dart';
import 'scenarios/word_suggestions.dart';
import 'scenarios/words.dart';

const scenarios = <Scenario>[
  AnnotationsScenario(),
  ArraysScenario(),
  ArraysFindScenario(),
  BracketEditsScenario(),
  BracketLengthScenario(),
  BracketParserScenario(),
  BracketTreeScenario(),
  CancellationScenario(),
  ChangeCaseScenario(),
  CharCodeScenario(),
  CharacterClassifierScenario(),
  CollationScenario(),
  ColorScenario(),
  ColorValuesScenario(),
  ModelColorsScenario(),
  ColumnRangeScenario(),
  CompletionItemKindsScenario(),
  ContiguousTokensScenario(),
  ContiguousTokensStoreScenario(),
  ContiguousTokensLongRunScenario(),
  CursorCommandsScenario(),
  CursorConfigurationScenario(),
  CursorControllerScenario(),
  CursorDeleteScenario(),
  CursorTypingScenario(),
  CursorWordsScenario(),
  IndentationScenario(),
  IndentationCommandsScenario(),
  CursorsScenario(),
  DebounceScenario(),
  DiffAlgorithmsScenario(),
  EditOperationScenario(),
  EditStackScenario(),
  EditorConfigurationScenario(),
  EditorLayoutScenario(),
  EolCounterScenario(),
  ErrorsScenario(),
  EventScenario(),
  GlobScenario(),
  FuzzyScoreScenario(),
  CompletionModelScenario(),
  SuggestModelScenario(),
  WordSuggestionsScenario(),
  SuggestControllerScenario(),
  HierarchicalKindScenario(),
  IntervalTreeScenario(),
  LanguageBracketsScenario(),
  LanguageFeaturesScenario(),
  LanguageRegistryScenario(),
  LanguageServiceScenario(),
  LanguageSupportsScenario(),
  LcsDiffScenario(),
  LegacyLinesDiffScenario(),
  LifecycleScenario(),
  GlyphLanesScenario(),
  LineBreaksScenario(),
  LineEditScenario(),
  LineProjectionScenario(),
  LinesLayoutScenario(),
  LinesOperationsScenario(),
  BracketCommandsScenario(),
  BracketFramesScenario(),
  CaretCommandsScenario(),
  AddCursorsScenario(),
  SmartSelectScenario(),
  SnippetControllerScenario(),
  SnippetParserScenario(),
  SnippetSessionScenario(),
  CommentsScenario(),
  LineRangeMappingScenario(),
  LinesSliceCharSequenceScenario(),
  SequenceOptimizationsScenario(),
  DefaultLinesDiffScenario(),
  PackageLinesDiffScenario(),
  LineRangeScenario(),
  LineTokensScenario(),
  TextToHtmlScenario(),
  TextToCopyScenario(),
  ScreenReaderPageScenario(),
  LinkedListScenario(),
  LiveMapScenario(),
  ModelOptionsScenario(),
  LiveSetScenario(),
  ModelUtilsScenario(),
  ObservablesScenario(),
  OffsetRangeScenario(),
  PathScenario(),
  PieceTreeScenario(),
  PieceTreeSearchScenario(),
  OverviewZonesScenario(),
  PositionScenario(),
  ProjectionDataScenario(),
  RangeMappingScenario(),
  RangePriorityQueueScenario(),
  RangeScenario(),
  RectScenario(),
  RegexScenario(),
  RegexScannerScenario(),
  RegexSyntaxScenario(),
  FindControllerScenario(),
  FindModelScenario(),
  FoldingScenario(),
  FoldingModelScenario(),
  FoldingRegionsScenario(),
  FoldingSyntaxScenario(),
  ReplacePatternScenario(),
  TextmateColorsScenario(),
  TextmateLinesScenario(),
  TextmatePlistScenario(),
  TextmateThemeScenario(),
  RgbaScenario(),
  ScrollableScenario(),
  SelectionScenario(),
  SparseTokensScenario(),
  SparseTokensStoreScenario(),
  StringEditScenario(),
  StringsScenario(),
  SymbolKindsScenario(),
  TextBufferScenario(),
  TextChangeScenario(),
  TextEditScenario(),
  TextLengthScenario(),
  TextModelScenario(),
  TypingScenario(),
  TextModelBracketsScenario(),
  TextModelEditSourceScenario(),
  TextModelEventsScenario(),
  TextModelSearchScenario(),
  TextModelTokensScenario(),
  ThemeColorsScenario(),
  TokenizationRegistryScenario(),
  TokenizationStatesScenario(),
  UintScenario(),
  UndoRedoScenario(),
  UnicodeScenario(),
  UriScenario(),
  CodeEditorScenario(),
  ScrollCommandsScenario(),
  ViewControllerScenario(),
  MarginDecorationsScenario(),
  EditorWidgetsScenario(),
  MouseTargetScenario(),
  MulticursorScenario(),
  WordHighlightsScenario(),
  WhitespaceScenario(),
  IndentGuidesScenario(),
  OverviewMarksScenario(),
  BlockDecorationsScenario(),
  ViewDecorationsScenario(),
  ViewLayoutScenario(),
  ViewLinesScenario(),
  ScrollbarScenario(),
  WheelZoomScenario(),
  ViewModelEventsScenario(),
  ViewModelScenario(),
  ViewModelLinesScenario(),
  ViewLineRendererScenario(),
  ViewZonesScenario(),
  WordsScenario(),
];

/// Runs every input of [cases], which maps scenario names to input lists.
Map<String, Object?> runAll(Map<String, Object?> cases) => {
  for (final scenario in scenarios)
    if (cases[scenario.name] case final List<Object?> inputs)
      scenario.name: [for (final input in inputs) _run(scenario, input)],
};

Object? _run(Scenario scenario, Object? input) {
  try {
    return scenario.run(input);
  } on Object {
    // The comparison reports this, also when upstream fails for the same input.
    return const {'threw': true};
  }
}
