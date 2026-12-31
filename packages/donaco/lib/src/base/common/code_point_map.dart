import 'dart:typed_data';

/// A number for each code point, from a function that takes long. It is asked once
/// for each code point that comes up, in pages of 1024: a text needs a few of them,
/// with 2 KB each.
class CodePointMap(
  /// Gives a number from 1 to 65535. A 0 is not kept.
  final int Function(int codePoint) _ask,
) {
  static const _pageSize = 0x400;

  final _pages = List<Uint16List?>.filled(0x440, null);

  int operator [](int codePoint) {
    final page = _pages[codePoint ~/ _pageSize] ??= Uint16List(_pageSize);
    final index = codePoint % _pageSize;
    final known = page[index];
    return known == 0 ? page[index] = _ask(codePoint) : known;
  }
}
