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
export 'src/editor/browser/services/editor_services.dart';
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
export 'src/editor/common/diff/lines_diff_computer.dart';
export 'src/editor/common/diff/range_mapping.dart';
export 'src/nls.dart' show MessageLookup, messageLookup;
export 'src/platform/accessibility/common/accessibility.dart';
export 'src/platform/dialogs/common/dialogs.dart';
export 'src/platform/notification/common/notification.dart';
export 'src/platform/notification/common/notification_message.dart';
export 'src/platform/theme/common/color_registry.dart';
export 'src/platform/theme/common/theme.dart';
export 'src/platform/theme/common/theme_service.dart';
export 'src/platform/undo_redo/common/undo_redo.dart';
export 'src/platform/undo_redo/common/undo_redo_service.dart';

/// The VS Code release this package follows.
const String kUpstreamVersion = '1.151.0';
