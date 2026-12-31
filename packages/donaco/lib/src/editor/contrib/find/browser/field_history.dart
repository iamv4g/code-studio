/// The way through what was typed into a field before, with the keys up and down.
class FieldHistory({
  required final List<String> Function() _read,
  required final void Function(List<String> texts) _write,
}) {
  /// So many are kept,
  static const limit = 100;

  /// and none that is longer, so that they take no more than 2 MB.
  static const maxLength = 10000;

  /// The one that the way has come to. Null is behind the last one.
  String? _at;

  bool get isEmpty => _read().isEmpty;

  /// Puts [text] behind all others, or moves it there, unless the way has come to it.
  void add(String text) {
    if (text.isEmpty || text == _at || text.length > maxLength) return;
    _at = null;
    final others = [
      for (final other in _read())
        if (other != text) other,
    ];
    final tooMany = others.length + 1 - limit;
    _write([...others.skip(tooMany < 0 ? 0 : tooMany), text]);
  }

  /// The one before [current], which is in the field now, or else the first one. Null if
  /// there is none.
  String? previous(String current) => _step(current, -1);

  /// The one after [current]. After the last one it is empty.
  String next(String current) => _step(current, 1) ?? '';

  String? _step(String current, int step) {
    // What the user has typed is not lost on the way.
    if (!_read().contains(current)) add(current);
    final texts = _read();
    // Another editor can have changed them.
    final from = switch (_at) {
      final at? when texts.contains(at) => texts.indexOf(at),
      _ => texts.length,
    };
    var to = from + step;
    if (to >= 0 && texts.elementAtOrNull(to) == current) to += step;
    return _at = texts.elementAtOrNull(to < 0 ? 0 : to);
  }
}
