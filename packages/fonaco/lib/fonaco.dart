/// The Flutter view of the VS Code editor, built on `donaco`.
library;

export 'src/editor/browser/config/char_width_reader.dart';
export 'src/editor/browser/config/system_font_measurements.dart';
export 'src/editor/browser/controller/edit_context/editor_clipboard.dart'
    show EditorClipboard;
export 'src/editor/browser/view_parts/decorations/decoration_style.dart';
export 'src/editor/browser/view_parts/view_lines/line_text.dart' show PartStyle;
export 'src/editor/browser/view_parts/view_zones/zone_widgets.dart'
    show ZoneWidgetBuilder;
export 'src/editor/browser/widget/code_editor/code_editor_view.dart';
export 'src/platform/frames.dart';
export 'src/platform/platform.dart';
