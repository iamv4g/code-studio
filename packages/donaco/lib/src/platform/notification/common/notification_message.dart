/// A piece of a [NotificationText]. With [link] it opens a page.
typedef NotificationTextPart = ({String text, String? link});

/// A message for the user, with links that its author has put there. Nothing in
/// it is read as markup.
class const NotificationText(final List<NotificationTextPart> parts) {
  /// [template] with a part of [args] for each `{0}`, `{1}` and so on.
  factory format(String template, List<NotificationTextPart> args) {
    final parts = <NotificationTextPart>[];
    void add(String text) {
      if (text.isNotEmpty) {
        parts.add((text: text, link: null));
      }
    }

    template.splitMapJoin(
      RegExp(r'\{(\d+)\}'),
      onMatch: (match) {
        final index = int.parse(match[1]!);
        if (index < args.length) {
          parts.add(args[index]);
        } else {
          add(match[0]!);
        }
        return '';
      },
      onNonMatch: (text) {
        add(text);
        return '';
      },
    );
    return NotificationText(parts);
  }

  @override
  String toString() => parts.map((part) => part.text).join();
}
