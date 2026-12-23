import 'package:meta/meta.dart';

import 'uri.dart';

/// Which commands the links of a [MarkdownString] may run.
@immutable
final class const MarkdownTrust._(
  /// Whether a view keeps the links to commands. It drops them otherwise. Also
  /// lets the tag `<span>` through when [MarkdownString.supportHtml] is false.
  ///
  /// Whether a command may run is for [allows] to say. A link that it refuses
  /// is shown and does nothing.
  final bool isTrusted,

  /// Null means all. No getter gives it away, so that nobody adds to it.
  final List<String>? _enabledCommands,
) {
  /// Trusts a text, but lets it run only [enabledCommands]. Also without any,
  /// [isTrusted] is true.
  ///
  /// The list is not copied, so that this can be `const`. It must not change
  /// afterwards.
  const new only(List<String> enabledCommands) : this._(true, enabledCommands);

  static const none = MarkdownTrust._(false, []);
  static const all = MarkdownTrust._(true, null);

  /// Whether a link may run the command with the id [command].
  bool allows(String command) => _enabledCommands?.contains(command) ?? true;
}

/// A text in Markdown, and what may be done with it.
@immutable
final class const MarkdownString(
  final String value, {
  final MarkdownTrust trust = .none,
  final bool supportThemeIcons = false,
  final bool supportHtml = false,
  final bool supportAlertSyntax = false,

  /// Links and images with a relative path are resolved against this one.
  final ResourceUri? baseUri,

  /// What to open instead of the destination of a link, by that destination.
  final Map<String, ResourceUri>? uris,
});
