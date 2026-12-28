import 'dart:typed_data';
import 'dart:ui';

/// How one of the characters in a [GlyphAtlas] looks. The color belongs to it: the
/// engine makes light letters thicker than dark ones, so that the letters of one
/// color cannot be tinted into those of another one.
typedef GlyphStyle = ({Color? color, bool isBold, bool isItalic});

/// An image with the characters of one font, from which all of a page are drawn with
/// one command.
///
/// The engine needs a command for each run of a paragraph, which is most of the work
/// for a picture with many colors. Characters stand at whole pixels, or a quarter, a
/// half or three quarters behind one, as the engine places those of a paragraph.
class GlyphAtlas({
  /// The pixels of the screen for each point.
  required final double pixelRatio,

  /// The advance of each character, and how far it reaches from its baseline.
  required final double _cell,
  required final double _ascent,
  required final double _descent,
  required final double _fontSize,

  /// Lays out one character.
  required final Paragraph Function(String character, GlyphStyle style) _layout,
}) {
  /// Turns it on. Only for the trial.
  static bool isEnabled = const bool.fromEnvironment('ATLAS');

  /// The one that was drawn last. Only for the trial.
  static GlyphAtlas? last;

  /// How much comes with a missing character: 0 only that, 1 it at all four places,
  /// 2 with the first of a style all of ASCII.
  static int fill = 0;

  /// Moves all text by a 64th of a pixel, drawn from here or not, so that no baseline
  /// lies just between two pixels.
  static bool snaps = false;

  /// Where the engine draws the baseline of [paragraph]: at a whole point, although it
  /// tells one between two.
  static double baselineOf(Paragraph paragraph) => snaps
      ? paragraph.alphabeticBaseline.roundToDouble()
      : paragraph.alphabeticBaseline;

  /// Where the picture that is painted now lies in the window, in pixels of the screen,
  /// and how many of them a point has there. Null if letters of an atlas cannot stand
  /// for those of the engine there.
  static ({Offset offset, double scale})? place = _unknown;
  static const _unknown = (offset: Offset.zero, scale: 0.0);
  static double roundX = 0.125;
  static double roundY = 0.5;

  /// The tiles are small because the engine makes each with four samples for a pixel
  /// and room for depth, and only the one that gets more characters is made again.
  static const _columns = 16;
  static const _tileSize = 256;
  static const _maxSlots = 4096;

  // A letter can reach beside its cell, one with two marks above the ascent.
  late final int _left = (_fontSize * 0.15 * pixelRatio).ceil() + 1;
  late final int _width = (_cell * pixelRatio).ceil() + 2 * _left;
  late final int _baseline = ((_ascent + _fontSize * 0.3) * pixelRatio).ceil();
  late final int _height =
      _baseline + ((_descent + _fontSize * 0.15) * pixelRatio).ceil();

  final Map<GlyphStyle, Map<int, int>> _slots = {};
  final List<_Tile> _tiles = [];
  int _slotCount = 0;

  /// Another number when the characters have other places.
  int _generation = 0;

  double _dx = 0;
  double _dy = 0;

  /// For tests and measurements.
  int get byteCount => _tiles.length * _columns * _width * _rows * _height * 4;
  static const _rows = _tileSize ~/ _columns;
  int get slotCount => _slotCount;
  int renewals = 0;

  /// How often one was used.
  static int uses = 0;

  void begin(Canvas canvas) {
    uses++;
    last = this;
    final transform = canvas.getTransform();
    final offset = place!.offset / pixelRatio;
    _dx = transform[12] / transform[0] + offset.dx;
    _dy = transform[13] / transform[5] + offset.dy;
    if (_slotCount > _maxSlots) {
      clear();
    }
  }

  /// Whether it can be used at [place].
  bool get fits => switch (place) {
    null => false,
    // A test that paints without a window
    (:final scale, offset: _) => scale == 0 || scale == pixelRatio,
  };

  void clear() {
    for (final tile in _tiles) {
      tile.image?.dispose();
    }
    _tiles.clear();
    _slots.clear();
    _slotCount = 0;
    _generation++;
  }

  /// Adds the characters of [glyphs], the first at [origin] on the baseline.
  void add(GridGlyphs glyphs, Offset origin) {
    final x = (_dx + origin.dx) * pixelRatio + roundX;
    final whole = x.floor();
    final y = ((_dy + origin.dy) * pixelRatio + roundY).floor() - _baseline;
    glyphs._prepare(this, x - whole);
    final scale = 1 / pixelRatio;
    final top = y * scale - _dy;
    final GridGlyphs(:_places, :_slots) = glyphs;
    final width = _width.toDouble();
    final height = _height.toDouble();
    for (var i = 0; i < _places.length; i++) {
      final slot = _slots[i];
      final tile = _tiles[slot >> 8];
      final to = tile.reserve();
      final left = (slot & 15) * width;
      final upper = (slot >> 4 & 15) * height;
      tile.rects
        ..[to] = left
        ..[to + 1] = upper
        ..[to + 2] = left + width
        ..[to + 3] = upper + height;
      tile.transforms
        ..[to] = scale
        ..[to + 1] = 0
        ..[to + 2] = (whole + _places[i]) * scale - _dx
        ..[to + 3] = top;
    }
  }

  /// Draws what was added.
  void flush(Canvas canvas) {
    for (final tile in _tiles) {
      if (tile.count == 0) {
        continue;
      }
      if (tile.missing.isNotEmpty) {
        _renew(tile);
      }
      canvas.drawRawAtlas(
        tile.image!,
        .sublistView(tile.transforms, 0, 4 * tile.count),
        .sublistView(tile.rects, 0, 4 * tile.count),
        null,
        null,
        null,
        // A pixel of the image is one of the screen.
        Paint()..filterQuality = .none,
      );
      tile.count = 0;
    }
  }

  /// The place of a character that begins [quarter] quarters behind a whole pixel.
  int _slotOf(
    Map<int, int> slots,
    GlyphStyle style,
    int charCode,
    int quarter,
  ) {
    final key = charCode * 4 + quarter;
    if (slots[key] case final slot?) {
      return slot;
    }
    void add(int key) => slots[key] ??= () {
      if (_slotCount % _tileSize == 0) {
        _tiles.add(_Tile());
      }
      _tiles.last.missing.add((_slotCount, key, style));
      return _slotCount++;
    }();
    if (fill == 2 && slots.isEmpty) {
      for (var key = 0x21 * 4; key < 0x7F * 4; key++) {
        add(key);
      }
    }
    if (fill > 0) {
      for (var i = 0; i < 4; i++) {
        add(charCode * 4 + i);
      }
    }
    add(key);
    return slots[key]!;
  }

  /// Makes the image again with what is missing in it.
  void _renew(_Tile tile) {
    renewals++;
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    final old = tile.image;
    if (old != null) {
      canvas.drawImage(old, .zero, Paint()..filterQuality = .none);
    }
    canvas.scale(pixelRatio);
    final paragraphs = <(int, GlyphStyle), Paragraph>{};
    for (final (slot, key, style) in tile.missing) {
      final paragraph = paragraphs[(key >> 2, style)] ??= _layout(
        String.fromCharCode(key >> 2),
        style,
      );
      canvas.drawParagraph(
        paragraph,
        Offset(
          ((slot & 15) * _width + _left + (key & 3) / 4) / pixelRatio,
          ((slot >> 4 & 15) * _height + _baseline) / pixelRatio -
              baselineOf(paragraph),
        ),
      );
    }
    tile.missing.clear();
    final picture = recorder.endRecording();
    tile.image = picture.toImageSync(_columns * _width, _rows * _height);
    picture.dispose();
    old?.dispose();
    for (final paragraph in paragraphs.values) {
      paragraph.dispose();
    }
  }
}

/// A part of the atlas, with what is drawn from it next.
class _Tile() {
  Image? image;
  final List<(int slot, int key, GlyphStyle style)> missing = [];
  int count = 0;
  Float32List transforms = Float32List(4 * 256);
  Float32List rects = Float32List(4 * 256);

  /// Makes room for one more and returns where it begins.
  int reserve() {
    final to = 4 * count++;
    if (to == rects.length) {
      rects = Float32List(2 * to)..setRange(0, to, rects);
      transforms = Float32List(2 * to)..setRange(0, to, transforms);
    }
    return to;
  }
}

/// Characters of one advance beside each other, with their places in the atlas.
class GridGlyphs(final List<(String text, GlyphStyle style)> _runs) {
  Int32List _places = Int32List(0);
  Int32List _slots = Int32List(0);
  GlyphAtlas? _atlas;
  int _generation = -1;
  double _start = -1;

  /// [start] is where the first one begins behind a whole pixel, with what rounds it.
  void _prepare(GlyphAtlas atlas, double start) {
    if (_atlas == atlas &&
        _generation == atlas._generation &&
        (_start - start).abs() < 1e-3) {
      return;
    }
    _atlas = atlas;
    _generation = atlas._generation;
    _start = start;
    var count = 0;
    for (final (text, _) in _runs) {
      for (var i = 0; i < text.length; i++) {
        if (!_isSpace(text.codeUnitAt(i))) {
          count++;
        }
      }
    }
    final places = _places = Int32List(count);
    final all = _slots = Int32List(count);
    final GlyphAtlas(:_left) = atlas;
    final advance = atlas._cell * atlas.pixelRatio;
    var column = 0;
    var n = 0;
    for (final (text, style) in _runs) {
      final slots = atlas._slots[style] ??= {};
      for (var i = 0; i < text.length; i++, column++) {
        final charCode = text.codeUnitAt(i);
        if (_isSpace(charCode)) {
          continue;
        }
        final x = start + column * advance;
        final whole = x.floor();
        all[n] = atlas._slotOf(
          slots,
          style,
          charCode,
          ((x - whole) * 4).floor(),
        );
        places[n++] = whole - _left;
      }
    }
  }

  static bool _isSpace(int charCode) => charCode == 0x20 || charCode == 0xA0;
}
