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
  static bool isEnabled = false;

  /// The one that was drawn last. Only for the trial.
  static GlyphAtlas? last;

  /// How much comes with a missing character: 0 only that, 1 it at all four places,
  /// 2 with the first of a style all of ASCII.
  static int fill = 0;
  static double roundX = 0.125;
  static double roundY = 0.5;

  static const _columns = 64;
  static const _maxSlots = 4096;

  // A letter can reach beside its cell, one with two marks above the ascent.
  late final int _left = (_fontSize * 0.15 * pixelRatio).ceil() + 1;
  late final int _width = (_cell * pixelRatio).ceil() + 2 * _left;
  late final int _baseline = ((_ascent + _fontSize * 0.3) * pixelRatio).ceil();
  late final int _height =
      _baseline + ((_descent + _fontSize * 0.15) * pixelRatio).ceil();

  final Map<GlyphStyle, Map<int, int>> _slots = {};
  final List<(int slot, int charCode, GlyphStyle style)> _missing = [];
  int _slotCount = 0;
  int _rows = 0;
  Image? _image;

  /// Another number when the characters have other places.
  int _generation = 0;

  // What is drawn with the next [flush].
  int _count = 0;
  Float32List _transforms = Float32List(4 * 1024);
  Float32List _rects = Float32List(4 * 1024);
  double _dx = 0;
  double _dy = 0;

  /// For tests and measurements.
  int get byteCount => switch (_image) {
    null => 0,
    final image => image.width * image.height * 4,
  };
  int get slotCount => _slotCount;
  int renewals = 0;

  void begin(Canvas canvas) {
    last = this;
    final transform = canvas.getTransform();
    _dx = transform[12];
    _dy = transform[13];
    _count = 0;
    if (_slotCount > _maxSlots) {
      clear();
    }
  }

  void clear() {
    _image?.dispose();
    _image = null;
    _slots.clear();
    _missing.clear();
    _slotCount = _rows = 0;
    _generation++;
  }

  /// Adds the characters of [glyphs], the first at [origin] on the baseline.
  void add(GridGlyphs glyphs, Offset origin) {
    final x = (_dx + origin.dx) * pixelRatio + roundX;
    final whole = x.floor();
    final y = ((_dy + origin.dy) * pixelRatio + roundY).floor() - _baseline;
    glyphs._prepare(this, x - whole);
    final count = glyphs._places.length;
    final needed = 4 * (_count + count);
    if (needed > _rects.length) {
      _rects = Float32List(2 * needed)..setRange(0, 4 * _count, _rects);
      _transforms = Float32List(2 * needed)
        ..setRange(0, 4 * _count, _transforms);
    }
    _rects.setRange(4 * _count, needed, glyphs._rects);
    final scale = 1 / pixelRatio;
    final top = y * scale - _dy;
    final transforms = _transforms;
    final places = glyphs._places;
    for (var i = 0, to = 4 * _count; i < count; i++, to += 4) {
      transforms[to] = scale;
      transforms[to + 1] = 0;
      transforms[to + 2] = (whole + places[i]) * scale - _dx;
      transforms[to + 3] = top;
    }
    _count += count;
  }

  /// Draws what was added.
  void flush(Canvas canvas) {
    if (_count == 0) {
      return;
    }
    if (_missing.isNotEmpty) {
      _renew();
    }
    canvas.drawRawAtlas(
      _image!,
      .sublistView(_transforms, 0, 4 * _count),
      .sublistView(_rects, 0, 4 * _count),
      null,
      null,
      null,
      // A pixel of the image is one of the screen.
      Paint()..filterQuality = .none,
    );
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
      _missing.add((_slotCount, key, style));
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
  void _renew() {
    renewals++;
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    final old = _image;
    if (old != null) {
      canvas.drawImage(old, .zero, Paint()..filterQuality = .none);
    }
    canvas.scale(pixelRatio);
    final paragraphs = <(int, GlyphStyle), Paragraph>{};
    for (final (slot, key, style) in _missing) {
      final paragraph = paragraphs[(key >> 2, style)] ??= _layout(
        String.fromCharCode(key >> 2),
        style,
      );
      canvas.drawParagraph(
        paragraph,
        Offset(
          (slot % _columns * _width + _left + (key & 3) / 4) / pixelRatio,
          (slot ~/ _columns * _height + _baseline) / pixelRatio -
              paragraph.alphabeticBaseline,
        ),
      );
    }
    _missing.clear();
    final rows = (_slotCount + _columns - 1) ~/ _columns;
    if (rows > _rows) {
      _rows = rows + rows ~/ 2;
    }
    final picture = recorder.endRecording();
    _image = picture.toImageSync(_columns * _width, _rows * _height);
    picture.dispose();
    old?.dispose();
    for (final paragraph in paragraphs.values) {
      paragraph.dispose();
    }
  }
}

/// Characters of one advance beside each other, with their places in the atlas.
class GridGlyphs(final List<(String text, GlyphStyle style)> _runs) {
  Int32List _places = Int32List(0);
  Float32List _rects = Float32List(0);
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
    final rects = _rects = Float32List(4 * count);
    final GlyphAtlas(:_width, :_height, :_left) = atlas;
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
        final slot = atlas._slotOf(
          slots,
          style,
          charCode,
          ((x - whole) * 4).floor(),
        );
        places[n] = whole - _left;
        final left = (slot % GlyphAtlas._columns * _width).toDouble();
        final top = (slot ~/ GlyphAtlas._columns * _height).toDouble();
        final to = 4 * n++;
        rects[to] = left;
        rects[to + 1] = top;
        rects[to + 2] = left + _width;
        rects[to + 3] = top + _height;
      }
    }
  }

  static bool _isSpace(int charCode) => charCode == 0x20 || charCode == 0xA0;
}
