import 'uri.dart';

/// A text in Markdown, and what may be done with it.
final class const MarkdownString(
  final String value, {

  /// Whether links may run commands.
  final bool isTrusted = false,

  /// The only commands that the links of a trusted text may run. Null means
  /// all.
  final List<String>? enabledCommands,
  final bool supportThemeIcons = false,
  final bool supportHtml = false,
  final bool supportAlertSyntax = false,

  /// Links and images with a relative path are resolved against this one.
  final ResourceUri? baseUri,

  /// What to open instead of a link, by the text of the link.
  final Map<String, ResourceUri>? uris,
}) {
  this : assert(isTrusted || enabledCommands == null);
}
