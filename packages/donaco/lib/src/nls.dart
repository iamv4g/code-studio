import 'package:meta/meta.dart';

import 'base/common/js_number.dart';

/// Gives the translation of the text [key] of the upstream file [file], or null
/// if there is none.
typedef MessageLookup = String? Function(String file, String key);

/// The translations of the language of the user. Null means English.
///
/// The application sets it once, before it uses the editor: many texts are kept
/// after they are read for the first time.
MessageLookup? messageLookup;

/// The texts of the upstream file [_file], for example
/// `vs/platform/undoRedo/common/undoRedoService`.
///
/// The same key can be in several files with different texts.
@immutable
final class const Nls(final String _file) {
  /// Returns the translation of the text [key], or [message] if it has none.
  ///
  /// `{0}` stands for the first of [args], `{1}` for the second and so on.
  String localize(
    String key,
    String message, [
    List<Object?> args = const [],
  ]) => _format(messageLookup?.call(_file, key) ?? message, args);
}

final _placeholder = RegExp(r'\{(\d+)\}');

String _format(String message, List<Object?> args) {
  if (args.isEmpty) {
    return message;
  }
  return message.replaceAllMapped(_placeholder, (match) {
    final index = int.tryParse(match[1]!);
    if (index == null || index >= args.length) {
      return 'undefined';
    }
    return switch (args[index]) {
      final String arg => arg,
      final num arg => formatJsNumber(arg.toDouble()),
      final bool? arg => '$arg',
      _ => match[0]!,
    };
  });
}
