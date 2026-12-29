import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// How one of the characters in a [GlyphAtlas] looks. The color belongs to it:
/// the engine makes light letters thicker than dark ones, so that the letters
/// of one color cannot be tinted into those of another one.
typedef GlyphStyle = ({Color? color, bool isBold, bool isItalic});

typedef GlyphKey = ({int charCode, int quarter, GlyphStyle style});

/// The size of the slots of a sheet, and where the baseline is in them.
typedef SlotRoom = ({int width, int height, int baseline});

/// The pixels of a slot in which a character has something: columns from its
/// left side, and rows from the baseline.
typedef GlyphInk = ({int from, int to, int top, int bottom});

/// Draws the characters of one font into images, and looks at them.
class const GlyphPrinter({
  /// How many pixels of the screen a point has
  required final double ratio,

  /// How many pixels a slot has left of its character
  required final int left,

  /// Lays out one character.
  required final Paragraph Function(String character, GlyphStyle style) layout,
}) {
  static const _columns = 16;

  /// What the slot at [index] of a sheet covers.
  static Rect slotAt(int index, SlotRoom room) => .fromLTWH(
    (index % _columns * room.width).toDouble(),
    (index ~/ _columns * room.height).toDouble(),
    room.width.toDouble(),
    room.height.toDouble(),
  );

  static ({int width, int height}) sizeOf(int count, SlotRoom room) => (
    width: math.min(count, _columns) * room.width,
    height: (count / _columns).ceil() * room.height,
  );
  static int byteCountOf(({int width, int height}) size) =>
      size.width * size.height * 4;

  /// Draws each of [keys] into its slot, all of them [dx] and [dy] pixels beside their
  /// places. [baselines] gets where the engine says that the baseline of each is.
  void _drawSlots(
    Canvas canvas,
    Iterable<(int slot, GlyphKey key)> keys,
    SlotRoom room, {
    double dx = 0,
    double dy = 0,
    List<double>? baselines,
  }) {
    final paragraphs = <(int, GlyphStyle), Paragraph>{};
    try {
      for (final (i, (:charCode, :quarter, :style)) in keys) {
        final paragraph = paragraphs[(charCode, style)] ??= layout(
          String.fromCharCode(charCode),
          style,
        );
        final baseline = paragraph.alphabeticBaseline;
        baselines?.add(baseline);
        final slot = slotAt(i, room);
        canvas
          ..save()
          // One without enough room would look as if its neighbor had none
          // either.
          ..clipRect(slot, doAntiAlias: false)
          ..scale(ratio)
          ..drawParagraph(
            paragraph,
            Offset(
              (slot.left + left + quarter / 4 + dx) / ratio,
              (slot.top + room.baseline + dy) / ratio -
                  baseline.roundToDouble(),
            ),
          )
          ..restore();
      }
    } finally {
      // What was drawn keeps what it needs.
      for (final paragraph in paragraphs.values) {
        paragraph.dispose();
      }
    }
  }

  /// The image that [paint] draws. Fails if there are no graphics.
  static Future<Image> imageOf(
    void Function(Canvas canvas) paint,
    ({int width, int height}) size,
  ) async {
    final recorder = PictureRecorder();
    paint(Canvas(recorder));
    final picture = recorder.endRecording();
    try {
      // Not `toImageSync`, which does not tell when there is no image.
      return await picture.toImage(size.width, size.height);
    } finally {
      picture.dispose();
    }
  }

  /// What an image looks like that [paint] draws.
  static Future<ByteData> pixelsOf(
    void Function(Canvas canvas) paint,
    ({int width, int height}) size,
  ) async {
    final image = await imageOf(paint, size);
    try {
      return await bytesOf(image);
    } finally {
      image.dispose();
    }
  }

  /// What [image] looks like. Fails if there are no graphics.
  static Future<ByteData> bytesOf(Image image) async =>
      await image.toByteData() ?? (throw Exception('no graphics'));

  /// Draws the characters of [keys] into an image with slots of the size of
  /// [room]. Fails if there are no graphics, such as while the application is
  /// in the background.
  Future<GlyphSheet> draw(List<GlyphKey> keys, SlotRoom room) async {
    final baselines = <double>[];
    final size = sizeOf(keys.length, room);
    final image = await imageOf(
      (canvas) => _drawSlots(canvas, keys.indexed, room, baselines: baselines),
      size,
    );
    try {
      final pixels = await bytesOf(image);
      return GlyphSheet(
        keys,
        baselines,
        image,
        room: room,
        byteCount: byteCountOf(size),
        ink: [
          for (var i = 0; i < keys.length; i++)
            _inkOf(pixels, size.width, i, room),
        ],
        uncertain: await _findUncertain(keys, room, size, pixels),
      );
    } on Object {
      image.dispose();
      rethrow;
    }
  }

  /// Which of [keys] do not look the same at all places that share a slot.
  ///
  /// A font can draw a letter such as ế as two glyphs, `Menlo` does. The engine
  /// rounds the place of each by itself, so that the mark moves by a pixel
  /// against its letter somewhere between two whole ones.
  Future<Set<int>> _findUncertain(
    List<GlyphKey> keys,
    SlotRoom room,
    ({int width, int height}) size,
    ByteData pixels,
  ) async {
    final asked = [
      for (final (i, key) in keys.indexed)
        if (key.charCode > 0x7F) (i, key),
    ];
    final result = <int>{};
    if (asked.isEmpty) {
      return result;
    }
    // Both ends of what goes to the same quarter and the same row
    for (final side in const [-1, 1]) {
      final others = await pixelsOf(
        (canvas) =>
            _drawSlots(canvas, asked, room, dx: side * 0.12, dy: side * 0.49),
        size,
      );
      for (final (i, _) in asked) {
        if (!_isSameSlot(pixels, others, size.width, i, room)) {
          result.add(i);
        }
      }
    }
    return result;
  }

  static bool _isSameSlot(
    ByteData some,
    ByteData other,
    int rowLength,
    int index,
    SlotRoom room,
  ) {
    final (:width, :height, baseline: _) = room;
    final first =
        index ~/ _columns * height * rowLength + index % _columns * width;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final alpha = (first + y * rowLength + x) * 4 + 3;
        if ((some.getUint8(alpha) - other.getUint8(alpha)).abs() >
            _maxDifference) {
          return false;
        }
      }
    }
    return true;
  }

  /// Where the character of slot [index] begins and ends, or null if it may
  /// reach out of it.
  static GlyphInk? _inkOf(
    ByteData pixels,
    int rowLength,
    int index,
    SlotRoom room,
  ) {
    final (:width, :height, :baseline) = room;
    final first =
        (index ~/ _columns * height * rowLength + index % _columns * width) *
            4 +
        3;
    var from = width, to = 0, inkTop = height, inkBottom = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (pixels.getUint8(first + (y * rowLength + x) * 4) != 0) {
          if (y == 0 || y == height - 1) {
            return null;
          }
          from = math.min(from, x);
          to = math.max(to, x + 1);
          inkTop = math.min(inkTop, y);
          inkBottom = y + 1;
        }
      }
    }
    return from == 0 || to == width
        ? null
        : (
            from: from,
            to: to,
            top: inkTop - baseline,
            bottom: inkBottom - baseline,
          );
  }

  /// As [check], for some usual characters in slots of this [room].
  Future<int?> checkIn(SlotRoom room) async {
    const text = 'HagbcxW@0y#%&|{;';
    const color = Color(0xFF3C8CDC);
    const looks = <GlyphStyle>[
      (color: color, isBold: false, isItalic: false),
      (color: color, isBold: true, isItalic: false),
      (color: color, isBold: false, isItalic: true),
      // Mixed with what is behind it
      (color: Color(0x80E05030), isBold: false, isItalic: false),
    ];
    final sheet = await draw([
      for (final (i, charCode) in text.codeUnits.indexed)
        (charCode: charCode, quarter: i % 4, style: looks[i ~/ 4]),
    ], room);
    try {
      return await check(sheet);
    } finally {
      sheet.dispose();
    }
  }

  /// Whether the first characters of [sheet] look as those of the engine beside
  /// a whole pixel, on something dark and something light. If a later engine
  /// rounds in another way or mixes colors in another way, nothing may be drawn
  /// from it. Those larger than a slot do not count.
  ///
  /// Returns null then, and else where the engine puts a baseline that is just
  /// between two pixels: 1 is down, as all of them do, and 0 is anything else.
  Future<int?> check(GlyphSheet sheet) async {
    final (width: slotWidth, :baseline, :height) = sheet.room;
    final asked = [
      for (var i = 0; i < math.min(sheet.keys.length, _columns); i++)
        if (sheet.ink[i] != null) i,
    ];
    final width = _columns * (slotWidth + 1);
    final stripHeight = height + 2;
    int placeOf(int i) => i * (slotWidth + 1) + 3;

    void drawParagraphs(Canvas canvas, double y) {
      for (final i in asked) {
        final (:charCode, :quarter, :style) = sheet.keys[i];
        final paragraph = layout(String.fromCharCode(charCode), style);
        canvas
          ..save()
          ..translate(0, baseline + y)
          ..scale(ratio)
          ..drawParagraph(
            paragraph,
            Offset(
              // A little behind the place that belongs to this quarter
              (placeOf(i) + quarter / 4 + 0.05 + left) / ratio,
              -paragraph.alphabeticBaseline.roundToDouble(),
            ),
          )
          ..restore();
        paragraph.dispose();
      }
    }

    void drawImages(Canvas canvas, double y) {
      final batch = sheet.batchOf(0);
      for (final i in asked) {
        final to = batch.reserve();
        batch.rects.setAll(to, [
          (i * slotWidth).toDouble(),
          0,
          ((i + 1) * slotWidth).toDouble(),
          height.toDouble(),
        ]);
        batch.transforms.setAll(to, [1, 0, placeOf(i).toDouble(), y]);
      }
      sheet.drawTo(canvas, 0);
    }

    // All in one image: the engine keeps the memory of each for a while.
    final strips = [
      (drawImages, 0.0),
      (drawImages, 1.0),
      (drawParagraphs, 0.4),
      (drawParagraphs, 0.5),
      (drawParagraphs, 0.6),
    ];
    final pixels = await pixelsOf((canvas) {
      for (final (i, (draw, y)) in strips.indexed) {
        final top = (i * stripHeight).toDouble();
        canvas
          ..save()
          ..translate(0, top)
          ..clipRect(
            Offset.zero & Size(width.toDouble(), stripHeight.toDouble()),
            doAntiAlias: false,
          )
          ..drawColor(const Color(0xFF1E1E1E), .src)
          ..drawRect(
            // At a whole pixel: a mixed one would look like a part of a character.
            Offset.zero & Size((width ~/ 2).toDouble(), stripHeight.toDouble()),
            Paint()..color = const Color(0xFFFAFAFA),
          );
        draw(canvas, y);
        canvas.restore();
      }
    }, (width: width, height: strips.length * stripHeight));
    final [upper, lower, before, between, after] = [
      for (var i = 0; i < strips.length; i++)
        Uint8List.sublistView(
          pixels,
          i * stripHeight * width * 4,
          (i + 1) * stripHeight * width * 4,
        ),
    ];
    if (!_isSame(before, upper) || !_isSame(after, lower)) {
      return null;
    }
    return _isSame(between, lower) ? 1 : 0;
  }

  /// Whether two pictures look the same and have something in them.
  static bool _isSame(Uint8List some, Uint8List other) {
    var isLit = false;
    for (var i = 0; i < some.length; i++) {
      final it = some[i];
      if ((it - other[i]).abs() > _maxDifference) {
        return false;
      }
      isLit = isLit || i & 3 == 0 && it != 0x1E && it != 0xFA;
    }
    return isLit;
  }

  /// A pixel can be rounded once more. Nobody sees that.
  static const _maxDifference = 2;
}

/// One of the images, with what is drawn from it next.
class GlyphSheet(
  final List<GlyphKey> keys,

  /// Where the engine says that the baseline of each is.
  final List<double> baselines,
  final Image _image, {
  required final SlotRoom room,
  required final int byteCount,

  /// Null for those that do not have enough room
  required final List<GlyphInk?> ink,

  /// Those whose look depends on more than their key
  required final Set<int> uncertain,
}) {
  /// The later ones are drawn above the earlier ones.
  final int order = count++;

  /// How many were made. A test sets it back.
  static int count = 0;

  /// The number of the last frame that needed it
  int lastPaint = 0;

  /// When that was, on the clock of the atlas
  Duration lastUse = .zero;
  final List<GlyphBatch> _batches = [];
  int get passCount => _batches.length;

  GlyphBatch batchOf(int pass) {
    while (_batches.length <= pass) {
      _batches.add(GlyphBatch());
    }
    return _batches[pass];
  }

  /// Draws what there is for [pass]. Returns whether there was something.
  bool drawTo(Canvas canvas, int pass, {bool isSoft = false}) {
    if (pass >= _batches.length || _batches[pass].count == 0) {
      return false;
    }
    final GlyphBatch(:count, :transforms, :rects) = _batches[pass];
    canvas.drawRawAtlas(
      _image,
      .sublistView(transforms, 0, 4 * count),
      .sublistView(rects, 0, 4 * count),
      null,
      null,
      null,
      // A pixel of the image is one of the screen.
      Paint()..filterQuality = isSoft ? .low : .none,
    );
    _batches[pass].count = 0;
    return true;
  }

  /// Forgets what was not drawn.
  void clear() {
    for (final batch in _batches) {
      batch.count = 0;
    }
  }

  /// A picture that was drawn from it keeps the image for itself.
  void dispose() => _image.dispose();
}

/// What is drawn from one image with one command.
class GlyphBatch {
  int count = 0;
  Float32List transforms = Float32List(4 * 64);
  Float32List rects = Float32List(4 * 64);

  /// Makes room for one more and returns where it begins.
  int reserve() {
    final to = 4 * count++;
    if (to == rects.length) {
      rects = Float32List(2 * to)..setRange(0, to, rects);
      transforms = Float32List(rects.length)..setRange(0, to, transforms);
    }
    return to;
  }
}
