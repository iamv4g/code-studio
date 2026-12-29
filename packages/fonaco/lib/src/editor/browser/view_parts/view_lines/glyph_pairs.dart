import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:donaco/donaco.dart' show FontInfo;

import 'glyph_sheet.dart';

/// Which characters look the same beside each other as alone, in one face of a font.
///
/// A font can draw a character in another way behind a certain other one, also with its
/// ligatures off: JetBrains Mono lowers a backtick behind a capital letter. The engine
/// does not say what it drew, so that pictures are compared: of each two characters
/// together, and of each by itself at its place. The size does not matter for that, a
/// small one is enough.
class GlyphPairs({
  /// How wide a character is, in points
  required final double _cell,

  /// Lays out a text, which can have several lines.
  required final Paragraph Function(String text, GlyphStyle style) _layout,
  required final bool _isBold,
  required final bool _isItalic,
}) {
  static final Map<(String, String, String, String, bool, bool), GlyphPairs>
  _shared = {};

  /// The one for [font] in all sizes.
  factory of(
    FontInfo font, {
    required bool isBold,
    required bool isItalic,
    required double cell,
    required Paragraph Function(String text, GlyphStyle style) layout,
  }) =>
      _shared[(
        font.fontFamily,
        font.fontWeight,
        font.fontFeatureSettings,
        font.fontVariationSettings,
        isBold,
        isItalic,
      )] ??= GlyphPairs(
        cell: cell,
        layout: layout,
        isBold: isBold,
        isItalic: isItalic,
      );

  /// The same font can look different from now on.
  static void forgetAll() => _shared.clear();

  static const _first = 0x20;
  static const _count = 0x7F - _first;
  static const _unknown = 0;
  static const _same = 1;
  static const _different = 2;

  /// Those of ASCII. Others are looked at when they are needed.
  final Uint8List _ofAscii = Uint8List(_count * _count);
  final Map<(int, int), bool> _others = {};
  final Set<(int, int)> _wanted = {};

  bool get hasWanted => _wanted.isNotEmpty;

  static bool _isAscii(int charCode) =>
      charCode >= _first && charCode < _first + _count;

  /// Whether [second] looks the same behind [first] as alone, and that one in front of it.
  /// Null while nobody knows, then [compare] finds it.
  bool? areSame(int first, int second) {
    final bool? result;
    if (_isAscii(first) && _isAscii(second)) {
      final it = _ofAscii[_indexOf(first, second)];
      result = it == _unknown ? null : it == _same;
    } else {
      result = _others[(first, second)];
    }
    if (result == null) {
      _wanted.add((first, second));
    }
    return result;
  }

  static int _indexOf(int first, int second) =>
      (first - _first) * _count + second - _first;

  /// Compares what was asked for, in parts so that no frame waits. All of ASCII at once
  /// would be 9025 pairs, and most fonts have none that is different.
  Future<void> compare() =>
      _comparing ??= _compare().whenComplete(() => _comparing = null);
  Future<void>? _comparing;

  Future<void> _compare() async {
    final asked = _wanted.toList();
    final ascii = <(int, int)>[], others = <(int, int)>[];
    for (final (first, second) in asked) {
      (_isAscii(first) && _isAscii(second) ? ascii : others).add((
        first,
        second,
      ));
    }
    // Letters reach far up and down, so that a line can stand there for its neighbor.
    final different = {
      ...await _findDifferentOf(
        await _findDifferent(_partsOf(ascii, 95), atOnce: 5),
      ),
      ...await _findDifferentOf(others),
    };
    for (final (first, second) in ascii) {
      _ofAscii[_indexOf(first, second)] = different.contains((first, second))
          ? _different
          : _same;
    }
    for (final it in others) {
      _others[it] = !different.contains(it);
    }
    _wanted.removeAll(asked);
  }

  static List<List<T>> _partsOf<T>(List<T> list, int count) => [
    for (var i = 0; i < list.length; i += count)
      list.sublist(i, math.min(i + count, list.length)),
  ];

  /// Which of [pairs] are different, each looked at by itself. One that comes from another
  /// font could also make its line higher.
  Future<Set<(int, int)>> _findDifferentOf(Iterable<(int, int)> pairs) =>
      _findDifferent([
        for (final pair in pairs) [pair],
      ], atOnce: 256);

  /// Compares [columns], whose pairs stand on one line each, in parts so that no frame
  /// waits. What it returns can also be the pair above or below one that is different.
  Future<Set<(int, int)>> _findDifferent(
    List<List<(int, int)>> columns, {
    required int atOnce,
  }) async => {
    for (final part in _partsOf(columns, atOnce)) ...await _look(part),
  };

  /// In pixels. The width of a character is a whole number of them, so that no error of
  /// the engine puts one a quarter of a pixel beside.
  static const _width = 6;
  static const _margin = 3;
  static const _columnWidth = 2 * (_width + _margin);
  static const _perRow = 32;

  Future<Set<(int, int)>> _look(List<List<(int, int)>> columns) async {
    final scale = _width / _cell;
    final style = (
      color: const Color(0xFFFFFFFF),
      isBold: _isBold,
      isItalic: _isItalic,
    );
    final width = math.min(columns.length, _perRow) * _columnWidth;
    final paragraphs = <Paragraph>[];
    final List<double> heights;
    final int blockHeight, height;
    final Future<ByteData> drawn;
    try {
      Paragraph layOut(Iterable<String> lines) {
        final result = _layout(lines.join('\n'), style);
        paragraphs.add(result);
        return result;
      }

      final texts = [
        for (final column in columns)
          (
            both: layOut([
              for (final (a, b) in column) String.fromCharCodes([a, b]),
            ]),
            first: layOut([
              for (final (a, _) in column) String.fromCharCode(a),
            ]),
            second: layOut([
              for (final (_, b) in column) String.fromCharCode(b),
            ]),
          ),
      ];
      heights = [for (final it in texts) it.both.height * scale];
      blockHeight = heights.reduce(math.max).ceil() + 2 * _margin;
      height = (columns.length / _perRow).ceil() * blockHeight;
      // The pairs, and below them their characters alone
      drawn = GlyphPrinter.pixelsOf((canvas) {
        for (final (i, (:both, :first, :second)) in texts.indexed) {
          final x = i % _perRow * _columnWidth + _margin;
          final y = i ~/ _perRow * blockHeight + _margin;
          void draw(Paragraph paragraph, int x, int y) => canvas
            ..save()
            // Their first baselines are on one line, also if one is higher.
            ..translate(x.toDouble(), (y + _baselineOf(both, scale)).toDouble())
            ..scale(scale)
            ..drawParagraph(
              paragraph,
              Offset(0, -paragraph.alphabeticBaseline.roundToDouble()),
            )
            ..restore();
          draw(both, x, y);
          draw(first, x, y + height);
          draw(second, x + _width, y + height);
        }
      }, (width: width, height: 2 * height));
    } finally {
      for (final paragraph in paragraphs) {
        paragraph.dispose();
      }
    }
    final pixels = await drawn;
    final half = width * height;
    final result = <(int, int)>{};
    var isEmpty = true;
    for (var i = 0; i < half; i++) {
      // Of white letters all four numbers are the same.
      final a = pixels.getUint8(4 * i), b = pixels.getUint8(4 * (i + half));
      isEmpty = isEmpty && a == 0;
      if ((a - b).abs() <= _maxDifference) {
        continue;
      }
      final x = i % width, y = i ~/ width;
      final index = math.min(
        y ~/ blockHeight * _perRow + x ~/ _columnWidth,
        columns.length - 1,
      );
      final column = columns[index];
      final line = (y % blockHeight - _margin) / heights[index] * column.length;
      for (final near in const [-0.25, 0.25]) {
        result.add(column[(line + near).floor().clamp(0, column.length - 1)]);
      }
    }
    if (isEmpty && columns.any((column) => column.any(_isVisible))) {
      throw Exception('no graphics');
    }
    return result;
  }

  /// The row of the baseline of the first line
  static int _baselineOf(Paragraph paragraph, double scale) =>
      (paragraph.alphabeticBaseline.roundToDouble() * scale).round();

  static bool _isVisible((int, int) pair) =>
      pair.$1 != 0x20 && pair.$1 != 0xA0 || pair.$2 != 0x20 && pair.$2 != 0xA0;

  static const _maxDifference = 2;
}
