import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart';

/// How many lines a screen reader gets at once with [options], or null if it gets
/// what an input method gets: the lines of the selection. Nobody listens then, or
/// the engine cannot do more.
///
/// The engine for Windows makes one line of a whole text, and the one for Linux
/// tells the reader all of it again with each letter. What the application has set
/// is taken there too.
int? screenReaderPageSizeOf(
  ComputedEditorOptions options, {
  bool isWeb = kIsWeb,
}) {
  final EditorOption<int> option = .accessibilityPageSize;
  final size = options.get(option);
  return options.get(.accessibilitySupport) == .enabled &&
          (isWeb ||
              operatingSystem == .macintosh ||
              size != option.defaultValue)
      ? size
      : null;
}
