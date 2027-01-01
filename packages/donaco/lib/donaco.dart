/// A pure Dart port of the platform-independent core of the VS Code editor.
///
/// This package must stay free of Flutter, `dart:io`, `dart:ui` and web
/// libraries, so that both Flutter and Jaspr views can be built on it.
library;

export 'src/base/common/arrays.dart' show CallbackIterable;
export 'src/base/common/async.dart';
export 'src/base/common/cancellation.dart';
export 'src/base/common/color.dart';
export 'src/base/common/errors.dart';
export 'src/base/common/event.dart';
export 'src/base/common/glob.dart' show GlobPattern;
export 'src/base/common/html_content.dart';
export 'src/base/common/lifecycle.dart';
export 'src/base/common/observable.dart';
export 'src/base/common/platform.dart';
export 'src/base/common/scrollable.dart' show ScrollbarVisibility;
export 'src/base/common/themables.dart';
export 'src/base/common/uri.dart';
export 'src/editor/browser/config/char_width_reader.dart';
export 'src/editor/browser/config/editor_configuration.dart';
export 'src/editor/browser/config/font_measurements.dart';
export 'src/editor/browser/config/tab_focus.dart';
export 'src/editor/browser/controller/edit_context/clipboard_utils.dart'
    show
        ClipboardAction,
        ClipboardContent,
        ClipboardFile,
        ClipboardMetadata,
        IEditorClipboard;
export 'src/editor/browser/editor_extensions.dart';
export 'src/editor/browser/key_binding.dart'
    show KeyBinding, KeyBindingWeight, KeyCode, KeyPress;
export 'src/editor/browser/services/editor_services.dart';
export 'src/editor/browser/view_parts/content_widgets/content_widgets.dart'
    hide ContentWidgetInView, WidgetPlace, WidgetRoom;
export 'src/editor/browser/view_parts/editor_widgets.dart';
export 'src/editor/browser/view_parts/glyph_margin/glyph_margin.dart'
    show GlyphMarginWidget, GlyphMarginWidgets;
export 'src/editor/browser/view_parts/overlay_widgets/overlay_widgets.dart';
export 'src/editor/browser/view_parts/view_zones/view_zones.dart';
export 'src/editor/browser/widget/code_editor/code_editor.dart';
export 'src/editor/common/config/editor_configuration.dart';
export 'src/editor/common/config/editor_layout_info.dart';
export 'src/editor/common/config/editor_options.dart';
export 'src/editor/common/config/editor_zoom.dart';
export 'src/editor/common/config/font_info.dart';
export 'src/editor/common/core/character_classifier.dart';
export 'src/editor/common/core/edit_operation.dart';
export 'src/editor/common/core/editor_color_registry.dart';
export 'src/editor/common/core/edits/edit.dart';
export 'src/editor/common/core/edits/length_edit.dart';
export 'src/editor/common/core/edits/line_edit.dart';
export 'src/editor/common/core/edits/string_edit.dart';
export 'src/editor/common/core/edits/text_edit.dart';
export 'src/editor/common/core/misc/eol_counter.dart';
export 'src/editor/common/core/misc/rgba.dart';
export 'src/editor/common/core/misc/text_model_defaults.dart';
export 'src/editor/common/core/position.dart';
export 'src/editor/common/core/range.dart';
export 'src/editor/common/core/ranges/column_range.dart';
export 'src/editor/common/core/ranges/line_range.dart';
export 'src/editor/common/core/ranges/offset_range.dart';
export 'src/editor/common/core/ranges/range_mapping.dart'
    show MappedPosition, MappedRange, PositionOrRange;
export 'src/editor/common/core/ranges/range_single_line.dart';
export 'src/editor/common/core/selection.dart';
export 'src/editor/common/core/text/abstract_text.dart';
export 'src/editor/common/core/text/position_to_offset.dart';
export 'src/editor/common/core/text/text_length.dart';
export 'src/editor/common/core/text_change.dart';
export 'src/editor/common/core/word_character_classifier.dart';
export 'src/editor/common/core/word_helper.dart';
export 'src/editor/common/cursor_events.dart' show CursorChangeReason;
export 'src/editor/common/diff/lines_diff_computer.dart';
export 'src/editor/common/diff/range_mapping.dart';
export 'src/editor/common/editor_common.dart';
export 'src/editor/common/language_feature_registry.dart'
    show LanguageFeatureRegistry;
export 'src/editor/common/language_selector.dart'
    show LanguageFilter, LanguageFilters, LanguageSelector;
export 'src/editor/common/languages.dart'
    show
        CompletionContext,
        CompletionItem,
        CompletionItemKind,
        CompletionItemProviderDefaults,
        CompletionList,
        CompletionTriggerKind,
        DocumentHighlight,
        DocumentHighlightKind,
        FoldingRange,
        FoldingRangeKind,
        FoldingRangeProviderDefaults,
        ICompletionItemProvider,
        IDocumentHighlightProvider,
        IFoldingRangeProvider,
        IMultiDocumentHighlightProvider,
        ISelectionRangeProvider,
        ProviderResult,
        EncodedTokenizationResult,
        IState,
        ITokenizationSupport,
        Token,
        TokenizationResult,
        tokenizationRegistry;
export 'src/editor/common/languages/language.dart';
export 'src/editor/common/languages/language_configuration.dart';
export 'src/editor/common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationService;
export 'src/editor/common/languages/modes_registry.dart'
    show kPlaintextLanguageId;
export 'src/editor/common/model.dart'
    hide
        IAttachedView,
        ITextBuffer,
        ITextBufferBuilder,
        ITextBufferFactory,
        IReadonlyTextBuffer,
        InternalModelContentChange,
        shouldSynchronizeModel,
        kFirstLineDetectionLengthLimit;
export 'src/editor/common/model/text_model.dart' show ModelDecorationOptions;
export 'src/editor/common/services/language_features.dart';
export 'src/editor/common/text_model_edit_source.dart';
export 'src/editor/common/text_model_events.dart'
    show
        ModelContentChangedEvent,
        ModelDecorationsChangedEvent,
        ModelFontChangedEvent,
        ModelLanguageChangedEvent,
        ModelLanguageConfigurationChangedEvent,
        ModelLineHeightChangedEvent,
        ModelOptionsChangedEvent,
        ModelTokensChangedEvent;
export 'src/editor/common/view_events.dart' show VerticalRevealType;
export 'src/editor/common/view_layout/lines_layout.dart' show WhitespaceId;
export 'src/editor/common/view_model/view_model_impl.dart' show ViewState;
export 'src/editor/common/view_model_event_dispatcher.dart'
    show ContentSizeChangedEvent, CursorStateChangedEvent, ScrollChangedEvent;
export 'src/editor/contrib/anchor_select/browser/anchor_select.dart'
    show SelectionAnchor, SelectionAnchorCommands;
export 'src/editor/contrib/bracket_matching/browser/bracket_frames.dart'
    show BracketFrames;
export 'src/editor/contrib/bracket_matching/browser/bracket_matching.dart'
    show BracketCommands;
export 'src/editor/contrib/caret_operations/browser/caret_operations.dart'
    show CaretCommands;
export 'src/editor/contrib/clipboard/browser/clipboard.dart'
    show ClipboardCommand, ClipboardCommands;
export 'src/editor/contrib/comment/browser/comment.dart' show CommentCommands;
export 'src/editor/contrib/cursor_undo/browser/cursor_undo.dart'
    show CursorUndo, CursorUndoCommands;
export 'src/editor/contrib/find/browser/expression_search.dart';
export 'src/editor/contrib/find/browser/find_box.dart';
export 'src/editor/contrib/find/browser/find_controller.dart'
    show FindArguments, FindCommands, FindController, FindField, FindSeed;
export 'src/editor/contrib/find/browser/find_services.dart';
export 'src/editor/contrib/find/browser/find_state.dart';
export 'src/editor/contrib/folding/browser/folding.dart'
    show FoldingController, FoldingViewState;
export 'src/editor/contrib/folding/browser/folding_commands.dart'
    show FoldingArguments, FoldingCommands;
export 'src/editor/contrib/folding/browser/folding_decorations.dart'
    show kEditorFoldBackground, kEditorFoldPlaceholderForeground;
export 'src/editor/contrib/folding/browser/folding_model.dart'
    show FoldMemento, FoldingModel;
export 'src/editor/contrib/folding/browser/folding_ranges.dart'
    show FoldRange, FoldSource, FoldingRegion, FoldingRegions;
export 'src/editor/contrib/folding/browser/region_provider.dart'
    show FoldingLimit;
export 'src/editor/contrib/indentation/browser/auto_indent_on_paste.dart'
    show AutoIndentOnPaste;
export 'src/editor/contrib/indentation/browser/indentation.dart'
    show ChangeIndentationSizeEditorCommand, IndentationCommands;
export 'src/editor/contrib/insert_final_new_line/browser/insert_final_new_line.dart'
    show FinalNewLineCommands;
export 'src/editor/contrib/line_selection/browser/line_selection.dart'
    show LineSelectionCommands;
export 'src/editor/contrib/lines_operations/browser/lines_operations.dart'
    show LinesCommands, SortLinesEditorCommand;
export 'src/editor/contrib/multicursor/browser/add_cursors.dart'
    show AddCursorCommands;
export 'src/editor/contrib/multicursor/browser/multicursor.dart'
    show MultiCursorCommands, MultiCursorController;
export 'src/editor/contrib/multicursor/browser/selection_highlighter.dart';
export 'src/editor/contrib/smart_select/browser/smart_select.dart'
    show SmartSelectCommands;
export 'src/editor/contrib/snippet/browser/snippet_controller.dart';
export 'src/editor/contrib/snippet/browser/snippet_environment.dart';
export 'src/editor/contrib/snippet/browser/snippet_parser.dart'
    show Choice, SnippetParser;
export 'src/editor/contrib/snippet/browser/snippet_session.dart'
    show SnippetEdit, SnippetInsertOptions;
export 'src/editor/contrib/snippet/browser/snippet_variables.dart'
    show OvertypedText;
export 'src/editor/contrib/suggest/browser/suggest_controller.dart';
export 'src/editor/contrib/suggest/browser/suggest_item.dart' show SuggestItem;
export 'src/editor/contrib/suggest/browser/suggest_list.dart';
export 'src/editor/contrib/suggest/browser/suggest_memory.dart'
    show ISuggestMemoryStorage;
export 'src/editor/contrib/word_highlighter/browser/word_highlighter.dart';
export 'src/editor/contrib/word_part_operations/browser/word_part_operations.dart'
    show WordPartCommands;
export 'src/nls.dart' show MessageLookup, messageLookup;
export 'src/platform/accessibility/common/accessibility.dart';
export 'src/platform/configuration/common/configuration.dart';
export 'src/platform/dialogs/common/dialogs.dart';
export 'src/platform/notification/common/notification.dart';
export 'src/platform/notification/common/notification_message.dart';
export 'src/platform/quickinput/common/quick_input.dart';
export 'src/platform/theme/common/color_registry.dart';
export 'src/platform/theme/common/theme.dart';
export 'src/platform/theme/common/theme_service.dart';
export 'src/platform/undo_redo/common/undo_redo.dart';
export 'src/platform/undo_redo/common/undo_redo_service.dart';

/// The VS Code release this package follows.
const String kUpstreamVersion = '1.151.0';
