/// What only a view of the editor needs of its core, beside `donaco.dart`.
///
/// It is for the packages that draw the editor, `fonaco` and `jonaco`, and may
/// change without notice. An application imports `donaco.dart`.
library;

export 'src/base/browser/ui/scrollbar/mouse_wheel.dart';
export 'src/base/browser/ui/scrollbar/scrollbar_state.dart';
export 'src/base/browser/ui/scrollbar/scrollbar_visibility.dart';
export 'src/base/common/char_code.dart';
export 'src/base/common/scrollable.dart'
    show ScrollEvent, ScrollState, Scrollable;
export 'src/base/common/strings.dart'
    show getCharContainingOffset, isFullWidthCharacter;
export 'src/editor/browser/controller/edit_context/clipboard_utils.dart'
    hide
        ClipboardAction,
        ClipboardContent,
        ClipboardFile,
        ClipboardMetadata,
        IEditorClipboard;
export 'src/editor/browser/controller/edit_context/edit_context.dart';
export 'src/editor/browser/controller/edit_context/screen_reader_content.dart';
export 'src/editor/browser/controller/edit_context/screen_reader_page.dart'
    show ScreenReaderPage;
export 'src/editor/browser/controller/edit_context/whole_text_input.dart';
export 'src/editor/browser/controller/mouse_handler.dart';
export 'src/editor/browser/controller/mouse_target.dart';
export 'src/editor/browser/controller/wheel_zoom.dart';
export 'src/editor/browser/key_binding.dart' show PendingKeys, findKeyBinding;
export 'src/editor/browser/view/view_controller.dart';
export 'src/editor/browser/view/view_layer.dart';
export 'src/editor/browser/view/view_user_input_events.dart';
export 'src/editor/browser/view_parts/block_decorations/block_decorations.dart';
export 'src/editor/browser/view_parts/content_widgets/content_widgets.dart'
    show ContentWidgetInView, WidgetPlace, WidgetRoom;
export 'src/editor/browser/view_parts/glyph_margin/glyph_margin.dart';
export 'src/editor/browser/view_parts/indent_guides/indent_guides.dart';
export 'src/editor/browser/view_parts/margin_decorations/margin_classes.dart';
export 'src/editor/browser/view_parts/overview_ruler/decorations_overview_ruler.dart';
export 'src/editor/browser/view_parts/view_lines/reveal.dart';
export 'src/editor/browser/view_parts/whitespace/whitespace.dart';
export 'src/editor/common/editor_theme.dart';
export 'src/editor/common/model/text_model_search.dart' show SearchParams;
export 'src/editor/common/text_model_guides.dart'
    show ActiveIndentGuideInfo, IndentGuide, IndentGuideHorizontalLine;
export 'src/editor/common/tokens/line_tokens.dart' show IViewLineTokens;
export 'src/editor/common/view_event_handler.dart';
export 'src/editor/common/view_events.dart' hide VerticalRevealType;
export 'src/editor/common/view_layout/line_decorations.dart';
export 'src/editor/common/view_layout/lines_layout.dart' hide WhitespaceId;
export 'src/editor/common/view_layout/view_layout.dart';
export 'src/editor/common/view_layout/view_line_renderer.dart';
export 'src/editor/common/view_layout/view_lines_viewport_data.dart';
export 'src/editor/common/view_model.dart';
export 'src/editor/common/view_model/overview_zone_manager.dart';
export 'src/editor/common/view_model/view_context.dart';
export 'src/editor/common/view_model/view_model_impl.dart' hide ViewState;
