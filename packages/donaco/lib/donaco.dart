/// A pure Dart port of the platform-independent core of the VS Code editor.
///
/// This package must stay free of Flutter, `dart:io`, `dart:ui` and web
/// libraries, so that both Flutter and Jaspr views can be built on it.
library;

export 'src/base/common/errors.dart';
export 'src/editor/common/core/character_classifier.dart';
export 'src/editor/common/core/edit_operation.dart';
export 'src/editor/common/core/misc/eol_counter.dart';
export 'src/editor/common/core/misc/rgba.dart';
export 'src/editor/common/core/misc/text_model_defaults.dart';
export 'src/editor/common/core/position.dart';
export 'src/editor/common/core/range.dart';
export 'src/editor/common/core/ranges/column_range.dart';
export 'src/editor/common/core/ranges/line_range.dart';
export 'src/editor/common/core/ranges/offset_range.dart';
export 'src/editor/common/core/ranges/range_single_line.dart';
export 'src/editor/common/core/selection.dart';
export 'src/editor/common/core/text/text_length.dart';

/// The VS Code release this package follows.
const String kUpstreamVersion = '1.151.0';
