/// The Flutter view of the VS Code editor, built on `donaco`.
library;

export 'src/editor/browser/config/char_width_reader.dart';
export 'src/editor/browser/config/system_font_measurements.dart';
export 'src/editor/browser/controller/edit_context/system_clipboard.dart';
export 'src/editor/browser/view_parts/content_widgets/content_widget_layer.dart'
    show ContentWidgetBuilder;
export 'src/editor/browser/view_parts/decorations/decoration_style.dart';
export 'src/editor/browser/view_parts/glyph_margin/glyph_margin_widget_layer.dart'
    show GlyphMarginWidgetBuilder;
export 'src/editor/browser/view_parts/overlay_widgets/overlay_widget_layer.dart'
    show OverlayWidgetBuilder;
export 'src/editor/browser/view_parts/view_lines/line_text.dart' show PartStyle;
export 'src/editor/browser/view_parts/view_zones/zone_widgets.dart'
    show ZoneWidgetBuilder;
export 'src/editor/browser/widget/code_editor/code_editor_view.dart';
export 'src/editor/contrib/find/browser/find_box_button.dart'
    show FindBoxIconBuilder;
export 'src/editor/contrib/find/browser/find_box_view.dart'
    show FindBoxView, FindOptionsHintView;
export 'src/platform/announce.dart';
export 'src/platform/expression_searcher.dart'
    if (dart.library.js_interop) 'src/platform/expression_searcher_web.dart'
    show expressionSearcherInBackground;
export 'src/platform/frames.dart';
export 'src/platform/immediate_frames.dart' show ImmediateFrames;
export 'src/platform/platform.dart';
export 'src/platform/system_screen_reader.dart';
