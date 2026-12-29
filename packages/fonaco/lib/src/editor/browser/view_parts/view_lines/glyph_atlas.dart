import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:donaco/donaco.dart' show FontInfo;
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter/scheduler.dart';

/// How one of the characters in a [GlyphAtlas] looks. The color belongs to it: the
/// engine makes light letters thicker than dark ones, so that the letters of one
/// color cannot be tinted into those of another one.
typedef GlyphStyle = ({Color? color, bool isBold, bool isItalic});

/// Images with the characters of one font, from which those of a page are drawn with
/// a few commands. The engine needs one for each run of a paragraph, which is most of
/// the work for a picture with many colors.
///
/// It is a cache beside the paragraphs and never needed: what is not in it is drawn as
/// a paragraph, with the same pixels. So nothing waits for it. It gets characters
/// between two frames, a few at a time, and only for a font that has been there for a
/// moment and a text that was painted twice, so that a step of the zoom or a file that
/// is only looked at makes none.
class GlyphAtlas._(
  final FontInfo _font, {
  required final double _cell,
  required final double _ascent,
  required final double _descent,

  /// Where the engine says that the baseline of its paragraphs is.
  required final double _reported,

  /// Lays out one character.
  required final Paragraph Function(String character, GlyphStyle style) _layout,
}) {
  /// Turns it on. Only for the trial.
  static bool isEnabled = const bool.fromEnvironment('ATLAS');

  /// How many characters it gets at once, and what all may take.
  static int fillCount = 64;
  static int maxByteCount = 4 << 20;

  /// Where the picture that is painted now lies behind a whole pixel of the screen, in
  /// pixels, and how many of them a point has there. Null where the letters cannot
  /// come from an atlas.
  static ({Offset offset, double scale})? place;

  /// Where it lay when a picture was last drawn from here, if the picture is on the
  /// screen. When something around it begins to change the letters of that place may
  /// be drawn, a little soft, for the few pictures until the paragraphs are made. Null
  /// for a picture that has to be exact.
  static ({Offset offset, double scale})? draftPlace;

  /// How long a picture may make paragraphs while the letters of [draftPlace] are shown.
  /// With more the letters are sharp sooner, but the first pictures take longer.
  static Duration draftTime = const Duration(milliseconds: 1);

  /// Whether such a picture was drawn, and the next one goes on with the paragraphs.
  static bool isDraft = false;

  /// Whether the scale of [place] is only most likely right. If it is, the picture is the
  /// same, and if not, a little soft.
  static bool isLikely = false;

  static final Map<FontInfo, GlyphAtlas> _shared = {};
  static bool _isListening = false;

  /// The one of [font] for all editors. Each [release]s it again.
  static GlyphAtlas acquire(
    FontInfo font, {
    required double cell,
    required double ascent,
    required double descent,
    required double reported,
    required Paragraph Function(String character, GlyphStyle style) layout,
  }) {
    if (!_isListening) {
      _isListening = true;
      // The same font can look different from now on. Those who have an atlas let go
      // of it for the same reason.
      PaintingBinding.instance.systemFonts.addListener(_shared.clear);
    }
    final atlas = _shared[font] ??= GlyphAtlas._(
      font,
      cell: cell,
      ascent: ascent,
      descent: descent,
      reported: reported,
      layout: layout,
    );
    atlas._userCount++;
    return atlas;
  }

  int _userCount = 0;

  void release() {
    if (--_userCount == 0) {
      if (_shared[_font] == this) {
        _shared.remove(_font);
      }
      _isDisposed = true;
      _drop(_sheets);
      _wanted.clear();
    }
  }

  bool _isDisposed = false;

  /// Whether it gets what was missing after a picture. A test with a clock of its own
  /// calls [fill], since no image arrives in it.
  static bool fillsAlone = true;

  /// For tests and measurements.
  static Iterable<GlyphAtlas> get all => _shared.values;
  static int pieceCount = 0;
  static int paragraphCount = 0;
  static int sheetsMade = 0;
  int get byteCount => _sheets.fold(0, (sum, sheet) => sum + sheet.byteCount);
  int get slotCount => _sheets.fold(0, (sum, sheet) => sum + sheet.keys.length);
  int get sheetCount => _sheets.length;

  /// Whether the engine draws as this class believes, or null while nobody knows.
  bool? get isTrusted => _isTrusted;
  bool? _isTrusted;

  double get _ratio => _font.pixelRatio;

  // Whether a character is all there is looked at when it was drawn.
  late final int _left = (_font.fontSize * 0.1 * _ratio).ceil() + 2;
  late final _Room _low = _roomWith(above: 0, right: 0.1);

  /// For letters with marks, and for those that lean to the right.
  late final _Room _high = _roomWith(above: 0.4, right: 0.35);
  _Room _roomWith({required double above, required double right}) {
    int pixels(double points) => (points * _ratio).ceil() + 1;
    final baseline = pixels(_ascent + above * _font.fontSize);
    return (
      width: _left + pixels(_cell + right * _font.fontSize) + 1,
      baseline: baseline,
      height: baseline + pixels(_descent + above / 3 * _font.fontSize),
    );
  }

  /// Which need the [_high] room although they are ASCII, and which do not even have
  /// enough of that.
  final Set<_Key> _tall = {};

  /// What stays a paragraph, also because its look depends on more than its key.
  final Set<_Key> _tooLarge = {};
  _Room _roomOf(_Key key) =>
      key.charCode < 0x7F && !key.style.isItalic && !_tall.contains(key)
      ? _low
      : _high;
  static const _columns = 16;

  final List<_Sheet> _sheets = [];
  final Map<GlyphStyle, _Slots> _slots = {};

  /// What was missing in the last picture.
  final Set<_Key> _wanted = {};

  /// Another number when a character has another place or a new one is there.
  int _generation = 0;

  /// The engine keeps megabytes for a while for each image it makes. A size that the
  /// zoom only goes through is not worth them, also if something is typed there.
  static Duration fillDelay = const Duration(milliseconds: 500);
  final Stopwatch _age = Stopwatch()..start();
  int _paintCount = 0;
  Future<void>? _filling;

  static int _codeOf(int charCode, int quarter) => charCode * 4 + quarter;
  bool _has(_Key key) =>
      _slots[key.style]?[_codeOf(key.charCode, key.quarter)] != null;

  double _dx = 0;
  double _dy = 0;

  /// Whether letters at [place] look as those in here.
  bool canDrawAt(({Offset offset, double scale})? place) =>
      place != null && place.scale == _ratio && _isTrusted != false;

  /// Begins a picture. Returns whether characters can come from here at all.
  bool begin(Canvas canvas) {
    final place = isDraft ? draftPlace : GlyphAtlas.place;
    if (!canDrawAt(place)) {
      return false;
    }
    final transform = canvas.getTransform();
    _dx = transform[12] / transform[0] + place!.offset.dx / _ratio;
    _dy = transform[13] / transform[5] + place.offset.dy / _ratio;
    _paintCount++;
    _wanted.clear();
    _canvas = canvas;
    _forgetRows();
    // Until then nothing is looked for either.
    return _sheets.isNotEmpty || !fillsAlone || _age.elapsed >= fillDelay;
  }

  /// Where to draw a line whose characters stand at [y]. If that is nearly between two
  /// pixels it is a 64th of one further to its side. The engine has smaller numbers, and
  /// with their errors it could decide for each line in another way.
  double settle(double y) {
    final row = _rowOf(y, _reported);
    final rest = row - row.roundToDouble();
    if (rest.abs() >= _kTie) {
      return y;
    }
    final side = rest.abs() < 1e-6 ? _tieSide : rest.sign;
    return y + side / 64 / _ratio;
  }

  /// Where a baseline goes that is just between two pixels: 1 is down and -1 up, as Skia
  /// and Impeller do. 0 while nobody knows, then such a line stays a paragraph.
  int _tieSide = 0;

  /// The row of pixels of a baseline at [y], with what rounds it. The paragraph is put
  /// where the baseline is that the engine tells, and that is [reported]. It draws the
  /// text at a whole point beside it.
  double _rowOf(double y, double reported) =>
      (_dy + y - reported + reported.roundToDouble()) * _ratio + 0.5;

  late Canvas _canvas;

  /// The row of the baseline of what was added last, and how far down the characters
  /// that wait to be drawn reach: those of that line, and those of the lines above it.
  int _row = _kNowhere;
  int _bottom = _kNowhere;
  int _bottomAbove = _kNowhere;
  static const _kNowhere = -1000000000;

  void _forgetRows() => _row = _bottom = _bottomAbove = _kNowhere;

  /// Draws what was added until now, so that what is drawn next covers it as it does
  /// without an atlas.
  void drawAdded() {
    if (_row != _kNowhere) {
      _drawAdded();
    }
  }

  /// Adds the characters of [glyphs], the first at [origin] on the baseline. Returns
  /// false if they have to be drawn as a paragraph.
  bool add(GridGlyphs glyphs, Offset origin) {
    if (!glyphs._prepare(this, (_dx + origin.dx) * _ratio)) {
      paragraphCount++;
      return false;
    }
    final y = _rowOf(origin.dy, glyphs._baseline);
    final row = y.floor();
    if (y - row < _kTie || y - row > 1 - _kTie) {
      paragraphCount++;
      return false;
    }
    pieceCount++;
    if (row != _row) {
      _bottomAbove = math.max(_bottomAbove, _bottom);
      _bottom = _kNowhere;
    }
    // Such as an accent above a capital letter that reaches into the line above
    if (row + glyphs._inkTop < _bottomAbove) {
      _drawAdded();
    }
    _row = row;
    _bottom = math.max(_bottom, row + glyphs._inkBottom);
    final GridGlyphs(_slots: slots, _places: places, _passes: passes) = glyphs;
    final scale = 1 / _ratio;
    for (var i = 0; i < places.length; i++) {
      final _Slot(:sheet, :left, :top, :right, :bottom, :baseline) = slots[i]!;
      final batch = sheet.batchOf(passes[i]);
      final to = batch.reserve();
      batch.rects
        ..[to] = left
        ..[to + 1] = top
        ..[to + 2] = right
        ..[to + 3] = bottom;
      batch.transforms
        ..[to] = scale
        ..[to + 1] = 0
        ..[to + 2] = places[i] * scale - _dx
        ..[to + 3] = (row - baseline) * scale - _dy;
    }
    return true;
  }

  /// How near to the place between two pixels nobody can tell which one it will be.
  static const _kTie = 1e-3;

  /// Draws what was added, and gets what was missing.
  void end() {
    drawAdded();
    if (_wanted.isNotEmpty && _paintCount > 1 && !isDraft) {
      _fillLater();
    }
  }

  void _drawAdded() {
    _forgetRows();
    for (var pass = 0, isLast = false; !isLast; pass++) {
      isLast = true;
      for (final sheet in _sheets) {
        if (sheet.drawTo(_canvas, pass, isSoft: isDraft || isLikely)) {
          sheet.lastPaint = _paintCount;
        }
        isLast = isLast && sheet.passCount <= pass + 1;
      }
    }
  }

  void _fillLater() {
    if (_filling != null || _isDisposed || !fillsAlone) {
      return;
    }
    if (SchedulerBinding.instance.schedulerPhase == .idle) {
      unawaited(fill());
    } else {
      SchedulerBinding.instance.addPostFrameCallback((_) => unawaited(fill()));
    }
  }

  /// Gets all that was missing in the last picture. It is called without waiting for it,
  /// but for tests.
  Future<void> fill() =>
      _filling ??= _fill().whenComplete(() => _filling = null);

  Future<void> _fill() async {
    try {
      while (!_isDisposed && _isTrusted != false && await _addSheet()) {}
    } on Exception {
      // Such as no graphics while the application is in the background. The
      // paragraphs stay, and the next picture asks again.
    }
  }

  Future<bool> _addSheet() async {
    // Each round makes this shorter: a key gets a slot, or once the higher room, or is
    // too large for good.
    final missing = [
      for (final key in _wanted)
        if (!_has(key) && !_tooLarge.contains(key)) key,
    ];
    if (missing.isEmpty) {
      return false;
    }
    final room = _roomOf(missing.first);
    final keys = [
      for (final key in missing)
        if (_roomOf(key) == room) key,
    ];
    if (keys.length > fillCount) {
      keys.length = fillCount;
    }
    // While someone types there is one more now and then, at each of its four places.
    if (keys.length < fillCount ~/ 8) {
      for (final (:charCode, :style, quarter: _) in [...keys]) {
        for (var quarter = 0; quarter < 4; quarter++) {
          final key = (charCode: charCode, quarter: quarter, style: style);
          if (_roomOf(key) == room &&
              !_has(key) &&
              !_tooLarge.contains(key) &&
              !keys.contains(key)) {
            keys.add(key);
          }
        }
      }
    }
    // So that they do not become many commands, the small ones become one.
    final small = [
      for (final sheet in _sheets)
        if (sheet.room == room && sheet.keys.length <= fillCount ~/ 2) sheet,
    ];
    final joined = small.length < _kMaxSmall ? const <_Sheet>[] : small;
    for (final sheet in joined) {
      keys.addAll(sheet.keys);
    }
    if (!_makeRoom(_byteCountOf(_sizeOf(keys.length, room)), except: joined)) {
      return false;
    }
    final sheet = await _makeSheet(keys, room);
    if (_isDisposed) {
      sheet.dispose();
      return false;
    }
    if (_isTrusted == null) {
      final isTrusted = await _check(sheet);
      if (!isTrusted || _isDisposed) {
        sheet.dispose();
        _isTrusted = isTrusted;
        return false;
      }
      _isTrusted = true;
    }
    _drop(joined);
    // As new as the last picture, or the next one would take its place for what that
    // picture needs too, without an end.
    _sheets.add(sheet..lastPaint = _paintCount);
    for (final (i, key) in sheet.keys.indexed) {
      if (sheet.uncertain.contains(i)) {
        _tooLarge.add(key);
        continue;
      }
      final ink = sheet.ink[i];
      if (ink == null) {
        (room == _low ? _tall : _tooLarge).add(key);
        continue;
      }
      final (:charCode, :quarter, :style) = key;
      final left = (i % _columns * room.width).toDouble();
      final top = (i ~/ _columns * room.height).toDouble();
      (_slots[style] ??= _Slots())[_codeOf(charCode, quarter)] = _Slot(
        sheet,
        left: left,
        top: top,
        right: left + room.width,
        bottom: top + room.height,
        baseline: room.baseline,
        reported: sheet.baselines[i],
        ink: ink,
      );
    }
    _generation++;
    return true;
  }

  static const _kMaxSmall = 6;

  /// Whether so much more is allowed, if necessary without what was not needed for the
  /// longest time. What the last picture needed stays.
  bool _makeRoom(int byteCount, {required List<_Sheet> except}) {
    final old = [
      for (final sheet in _sheets)
        if (sheet.lastPaint < _paintCount && !except.contains(sheet)) sheet,
    ]..sort((a, b) => a.lastPaint.compareTo(b.lastPaint));
    var missing = this.byteCount + byteCount - maxByteCount;
    for (final sheet in except) {
      missing -= sheet.byteCount;
    }
    var count = 0;
    while (missing > 0 && count < old.length) {
      missing -= old[count++].byteCount;
    }
    if (missing > 0) {
      return false;
    }
    _drop(old.sublist(0, count));
    return true;
  }

  void _drop(List<_Sheet> sheets) {
    if (sheets.isEmpty) {
      return;
    }
    _generation++;
    for (final sheet in [...sheets]) {
      for (final (:charCode, :quarter, :style) in sheet.keys) {
        _slots[style]?[_codeOf(charCode, quarter)] = null;
      }
      sheet.dispose();
      _sheets.remove(sheet);
    }
    _slots.removeWhere((_, slots) => slots.isEmpty);
  }

  static (int width, int height) _sizeOf(int count, _Room room) => (
    math.min(count, _columns) * room.width,
    (count / _columns).ceil() * room.height,
  );
  static int _byteCountOf((int, int) size) => size.$1 * size.$2 * 4;

  /// Draws [keys] into the slots of a sheet, all of them [dx] and [dy] pixels beside
  /// their places. [baselines] gets where the engine says that the baseline of each is.
  Future<(Image, ByteData)> _drawSlots(
    List<_Key> keys,
    _Room room, {
    double dx = 0,
    double dy = 0,
    List<double>? baselines,
  }) async {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    final paragraphs = <(int, GlyphStyle), Paragraph>{};
    for (final (i, (:charCode, :quarter, :style)) in keys.indexed) {
      final paragraph = paragraphs[(charCode, style)] ??= _layout(
        String.fromCharCode(charCode),
        style,
      );
      final baseline = paragraph.alphabeticBaseline;
      baselines?.add(baseline);
      final left = (i % _columns * room.width).toDouble();
      final top = (i ~/ _columns * room.height).toDouble();
      canvas
        ..save()
        // One without enough room would look as if its neighbor had none either.
        ..clipRect(
          .fromLTWH(left, top, room.width.toDouble(), room.height.toDouble()),
          doAntiAlias: false,
        )
        ..scale(_ratio)
        ..drawParagraph(
          paragraph,
          Offset(
            (left + _left + quarter / 4 + dx) / _ratio,
            (top + room.baseline + dy) / _ratio - baseline.roundToDouble(),
          ),
        )
        ..restore();
    }
    final (width, height) = _sizeOf(keys.length, room);
    final picture = recorder.endRecording();
    try {
      // Not `toImageSync`, which does not tell when there is no image.
      final image = await picture.toImage(width, height);
      return (image, (await image.toByteData())!);
    } finally {
      picture.dispose();
      for (final paragraph in paragraphs.values) {
        paragraph.dispose();
      }
    }
  }

  Future<_Sheet> _makeSheet(List<_Key> keys, _Room room) async {
    sheetsMade++;
    final baselines = <double>[];
    final (image, pixels) = await _drawSlots(keys, room, baselines: baselines);
    final (width, height) = _sizeOf(keys.length, room);
    return _Sheet(
      keys,
      baselines,
      image,
      room: room,
      byteCount: _byteCountOf((width, height)),
      ink: [
        for (var i = 0; i < keys.length; i++) _inkOf(pixels, width, i, room),
      ],
      uncertain: await _findUncertain(keys, room, pixels),
    );
  }

  /// Which of [keys] do not look the same at all places that share a slot.
  ///
  /// A font can draw a letter such as ế as two glyphs, `Menlo` does. The engine
  /// rounds the place of each by itself, so that the mark moves by a pixel against its
  /// letter somewhere between two whole ones.
  Future<Set<int>> _findUncertain(
    List<_Key> keys,
    _Room room,
    ByteData pixels,
  ) async {
    final result = <int>{};
    final asked = [
      for (final (i, key) in keys.indexed)
        if (key.charCode >= 0x80) i,
    ];
    if (asked.isEmpty) {
      return result;
    }
    final (:width, :height, baseline: _) = room;
    int start(int i, int rowLength) =>
        (i ~/ _columns * height * rowLength + i % _columns * width) * 4;
    final rowLength = _sizeOf(keys.length, room).$1;
    final ofAsked = _sizeOf(asked.length, room).$1;
    // Both ends of what goes to the same quarter and the same row
    for (final side in const [-1, 1]) {
      final (image, others) = await _drawSlots(
        [for (final i in asked) keys[i]],
        room,
        dx: side * 0.12,
        dy: side * 0.49,
      );
      image.dispose();
      for (final (j, i) in asked.indexed) {
        final (from, other) = (start(i, rowLength), start(j, ofAsked));
        for (var y = 0; y < height && !result.contains(i); y++) {
          for (var x = 0; x < width * 4; x++) {
            final difference =
                pixels.getUint8(from + y * rowLength * 4 + x) -
                others.getUint8(other + y * ofAsked * 4 + x);
            if (difference.abs() > 2) {
              result.add(i);
              break;
            }
          }
        }
      }
    }
    return result;
  }

  /// Where the character of slot [index] begins and ends, or null if it may reach out
  /// of it.
  static _Ink? _inkOf(ByteData pixels, int rowLength, int index, _Room room) {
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

  /// Whether the first characters of [sheet] look as those of the engine beside a whole
  /// pixel, on something dark and something light. If a later engine rounds in
  /// another way or mixes colors in another way, nothing is drawn from here.
  Future<bool> _check(_Sheet sheet) async {
    const x = 3.3;
    final (width: slotWidth, :baseline, :height) = sheet.room;
    final count = math.min(sheet.keys.length, _columns);
    final width = count * (slotWidth + 1) + 8;
    Future<ByteData> draw(void Function(Canvas canvas, int i) paint) async {
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder)
        ..drawColor(const Color(0xFF1E1E1E), .src)
        ..drawRect(
          .fromLTWH(0, 0, width / 2, height + 2),
          Paint()..color = const Color(0xFFFAFAFA),
        );
      for (var i = 0; i < count; i++) {
        paint(canvas, i);
      }
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, height + 2);
      picture.dispose();
      final data = await image.toByteData();
      image.dispose();
      return data!;
    }

    Future<ByteData> paragraphsAt(double y) => draw((canvas, i) {
      final (:charCode, :quarter, :style) = sheet.keys[i];
      final paragraph = _layout(String.fromCharCode(charCode), style);
      canvas
        ..save()
        ..translate(0, baseline + y)
        ..scale(_ratio)
        ..drawParagraph(
          paragraph,
          Offset(
            // The place that belongs to this quarter
            (_checkedPlace(i * (slotWidth + 1), x, quarter) + _left) / _ratio,
            -paragraph.alphabeticBaseline.roundToDouble(),
          ),
        )
        ..restore();
      paragraph.dispose();
    });
    Future<ByteData> imagesAt(int row) => draw((canvas, i) {
      final (:quarter, charCode: _, style: _) = sheet.keys[i];
      final batch = sheet.batchOf(0)..reserve();
      batch.rects.setAll(0, [
        (i * slotWidth).toDouble(),
        0,
        ((i + 1) * slotWidth).toDouble(),
        height.toDouble(),
      ]);
      batch.transforms.setAll(0, [
        1,
        0,
        (_checkedPlace(i * (slotWidth + 1), x, quarter) + 0.125)
            .floorToDouble(),
        row.toDouble(),
      ]);
      sheet.drawTo(canvas, 0);
    });
    final [upper, lower, before, between, after] = await Future.wait([
      imagesAt(0),
      imagesAt(1),
      paragraphsAt(0.4),
      paragraphsAt(0.5),
      paragraphsAt(0.6),
    ]);
    if (!_isSame(before, upper) || !_isSame(after, lower)) {
      return false;
    }
    _tieSide = _isSame(between, lower)
        ? 1
        : _isSame(between, upper)
        ? -1
        : 0;
    return true;
  }

  /// Whether two pictures look the same and have something in them.
  static bool _isSame(ByteData some, ByteData other) {
    var lit = 0;
    for (var i = 0; i < some.lengthInBytes; i++) {
      final a = some.getUint8(i);
      if ((a - other.getUint8(i)).abs() > _kMaxDifference) {
        return false;
      }
      if (i & 3 == 0 && a != 0x1E && a != 0xFA) {
        lit++;
      }
    }
    return lit > 0;
  }

  /// A pixel can be rounded once more. Nobody sees that.
  static const _kMaxDifference = 2;

  static double _checkedPlace(int left, double x, int quarter) =>
      x.floorToDouble() + left + quarter / 4 + 0.05;
}

typedef _Key = ({int charCode, int quarter, GlyphStyle style});

/// The size of the slots of a sheet, and where the baseline is in them.
typedef _Room = ({int width, int height, int baseline});

/// Where a character is in its image.
class const _Slot(
  final _Sheet sheet, {
  required final double left,
  required final double top,
  required final double right,
  required final double bottom,
  required final int baseline,

  /// Where the engine says that its baseline is.
  required final double reported,
  required final _Ink ink,
});

/// The characters of one style. While a text moves sideways each one is looked up for
/// each picture, so that the usual ones have a table.
class _Slots {
  final List<_Slot?> _usual = List.filled(4 * 0x80, null);
  final Map<int, _Slot> _others = {};
  int _count = 0;
  bool get isEmpty => _count == 0;

  _Slot? operator [](int code) =>
      code < 4 * 0x80 ? _usual[code] : _others[code];

  void operator []=(int code, _Slot? slot) {
    _count += (slot == null ? 0 : 1) - (this[code] == null ? 0 : 1);
    if (code < 4 * 0x80) {
      _usual[code] = slot;
    } else if (slot == null) {
      _others.remove(code);
    } else {
      _others[code] = slot;
    }
  }
}

/// The columns of pixels of a slot in which a character has something.
typedef _Ink = ({int from, int to, int top, int bottom});

/// One of the images, with what is drawn from it next.
class _Sheet(
  final List<_Key> keys,

  /// Where the engine says that the baseline of each is.
  final List<double> baselines,
  final Image _image, {
  required final _Room room,
  required final int byteCount,

  /// Null for those that do not have enough room
  required final List<_Ink?> ink,

  /// Those whose look depends on more than their key
  required final Set<int> uncertain,
}) {
  /// The later ones are drawn above the earlier ones.
  final int order = GlyphAtlas.sheetsMade;

  int lastPaint = 0;
  final List<_Batch> _batches = [];
  int get passCount => _batches.length;

  _Batch batchOf(int pass) {
    while (_batches.length <= pass) {
      _batches.add(_Batch());
    }
    return _batches[pass];
  }

  /// Draws what there is for [pass]. Returns whether there was something.
  bool drawTo(Canvas canvas, int pass, {bool isSoft = false}) {
    if (pass >= _batches.length || _batches[pass].count == 0) {
      return false;
    }
    final _Batch(:count, :transforms, :rects) = _batches[pass];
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

  /// A picture that was drawn from it keeps the image for itself.
  void dispose() => _image.dispose();
}

/// What is drawn from one image with one command.
class _Batch {
  int count = 0;
  Float32List transforms = Float32List(4 * 64);
  Float32List rects = Float32List(4 * 64);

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
class GridGlyphs._(
  final List<GlyphStyle> _styles,

  /// Of each character that is no space: its code, its column and its style.
  final Int32List _charCodes,
  final Int32List _columns,
  final Int32List _styleOf,
) {
  factory GridGlyphs(List<(String text, GlyphStyle style)> runs) {
    final charCodes = <int>[], columns = <int>[], styleOf = <int>[];
    var column = 0;
    for (final (i, (text, _)) in runs.indexed) {
      for (var j = 0; j < text.length; j++, column++) {
        final charCode = text.codeUnitAt(j);
        if (charCode != 0x20 && charCode != 0xA0) {
          charCodes.add(charCode);
          columns.add(column);
          styleOf.add(i);
        }
      }
    }
    return GridGlyphs._(
      [for (final (_, style) in runs) style],
      .fromList(charCodes),
      .fromList(columns),
      .fromList(styleOf),
    );
  }

  late final Int32List _places = Int32List(_charCodes.length);

  /// Usually 0. The images are drawn one after another, so that a character of a later
  /// one covers its neighbor. Where they touch and it is the first one in the text, the
  /// neighbor is drawn in the next pass.
  late final Int32List _passes = Int32List(_charCodes.length);
  late final List<_Slot?> _slots = List.filled(_charCodes.length, null);

  /// Where the engine would say that the baseline of them as a paragraph is.
  double _baseline = 0;

  /// How far up and down from the baseline they reach
  int _inkTop = 0;
  int _inkBottom = 0;

  GlyphAtlas? _atlas;
  List<_Slots?> _slotsOfStyles = const [];
  int _generation = -1;
  double _start = -1;
  bool _isReady = false;

  /// Whether one is larger than a slot.
  bool _isTooLarge = false;

  /// Finds the characters of a text that begins at [start], in pixels. Returns
  /// whether all are there. The missing ones are asked for.
  bool _prepare(GlyphAtlas atlas, double start) {
    if (_atlas != atlas || _generation != atlas._generation) {
      _isTooLarge = _isTooLarge && _atlas == atlas;
      _atlas = atlas;
      _generation = atlas._generation;
      _isReady = false;
      _slotsOfStyles = [for (final style in _styles) atlas._slots[style]];
    }
    if (_isTooLarge) {
      return false;
    }
    if (_isReady && _start == start) {
      return true;
    }
    _start = start;
    _isReady = false;
    final advance = atlas._cell * atlas._ratio;
    final left = atlas._left;
    var baseline = 0.0;
    _inkTop = _inkBottom = 0;
    var isComplete = true;
    _Slot? last;
    var lastPlace = 0;
    var pass = 0;
    for (var i = 0; i < _charCodes.length; i++) {
      // As the engine finds the quarter of a pixel. Where that is nearly the next one,
      // the errors of its smaller numbers can say the other. Then the letter stands a
      // quarter of a pixel beside, which nobody sees.
      final x = start + _columns[i] * advance + 0.125 + 1e-6;
      final whole = x.floor();
      final quarter = ((x - whole) * 4).toInt();
      final slot =
          _slotsOfStyles[_styleOf[i]]?[GlyphAtlas._codeOf(
            _charCodes[i],
            quarter,
          )];
      if (slot == null) {
        final key = (
          charCode: _charCodes[i],
          quarter: quarter,
          style: _styles[_styleOf[i]],
        );
        if (atlas._tooLarge.contains(key)) {
          _isTooLarge = true;
          return false;
        }
        atlas._wanted.add(key);
        isComplete = false;
        continue;
      }
      if (slot.reported > baseline) {
        baseline = slot.reported;
      }
      if (slot.ink.top < _inkTop) {
        _inkTop = slot.ink.top;
      }
      if (slot.ink.bottom > _inkBottom) {
        _inkBottom = slot.ink.bottom;
      }
      final place = whole - left;
      if (last == null || lastPlace + last.ink.to <= place + slot.ink.from) {
        pass = 0;
      } else if (last.sheet.order > slot.sheet.order) {
        pass++;
      }
      _slots[i] = last = slot;
      _places[i] = lastPlace = place;
      _passes[i] = pass;
    }
    _baseline = baseline;
    return _isReady = isComplete;
  }
}
