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
/// between two frames, a few at a time, and only after a text was painted twice, so
/// that a step of the zoom or a file that is only looked at makes none.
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

  // A letter can reach beside its cell, one with two marks above the ascent.
  late final int _left = (_font.fontSize * 0.15 * _ratio).ceil() + 1;
  late final int _width = (_cell * _ratio).ceil() + 2 * _left;
  late final int _baseline = ((_ascent + _font.fontSize * 0.3) * _ratio).ceil();
  late final int _height =
      _baseline + ((_descent + _font.fontSize * 0.15) * _ratio).ceil();
  int get _slotByteCount => _width * _height * 4;
  static const _columns = 16;

  final List<_Sheet> _sheets = [];
  final Map<GlyphStyle, Map<int, _Slot>> _slots = {};

  /// What was missing in the last picture.
  final Set<_Key> _wanted = {};

  /// Another number when a character has another place or a new one is there.
  int _generation = 0;
  int _paintCount = 0;
  bool _isFilling = false;

  static int _codeOf(int charCode, int quarter) => charCode * 4 + quarter;
  bool _has(_Key key) =>
      _slots[key.style]?.containsKey(_codeOf(key.charCode, key.quarter)) ??
      false;

  double _dx = 0;
  double _dy = 0;

  /// Begins a picture. Returns whether characters can come from here at all.
  bool begin(Canvas canvas) {
    final place = GlyphAtlas.place;
    if (place == null || place.scale != _ratio || _isTrusted == false) {
      return false;
    }
    final transform = canvas.getTransform();
    _dx = transform[12] / transform[0] + place.offset.dx / _ratio;
    _dy = transform[13] / transform[5] + place.offset.dy / _ratio;
    _paintCount++;
    _wanted.clear();
    return true;
  }

  /// Where to draw a line whose characters stand at [y]. If that is just between two
  /// pixels it is a 64th of one further down: the engine would decide by the errors of
  /// its numbers, and so for each line in another way.
  double settle(double y) {
    final row = _rowOf(y, _reported);
    return (row - row.roundToDouble()).abs() < _kTie ? y - 1 / 64 / _ratio : y;
  }

  /// The row of pixels of a baseline at [y], with what rounds it. The paragraph is put
  /// where the baseline is that the engine tells, and that is [reported]. It draws the
  /// text at a whole point beside it.
  double _rowOf(double y, double reported) =>
      (_dy + y - reported + reported.roundToDouble()) * _ratio + 0.5;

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
    final top = (row - _baseline) / _ratio - _dy;
    final width = _width.toDouble();
    final height = _height.toDouble();
    final GridGlyphs(_slots: slots, _places: places) = glyphs;
    for (var i = 0; i < slots.length; i++) {
      final (:sheet, :index) = slots[i];
      final to = sheet.reserve();
      final left = index % _columns * width;
      final upper = index ~/ _columns * height;
      sheet.rects
        ..[to] = left
        ..[to + 1] = upper
        ..[to + 2] = left + width
        ..[to + 3] = upper + height;
      sheet.transforms
        ..[to] = 1 / _ratio
        ..[to + 1] = 0
        ..[to + 2] = places[i] / _ratio - _dx
        ..[to + 3] = top;
    }
    return true;
  }

  /// How near to the place between two pixels nobody can tell which one it will be.
  static const _kTie = 1e-3;

  /// Draws what was added, and gets what was missing.
  void end(Canvas canvas) {
    for (final sheet in _sheets) {
      if (sheet.count > 0) {
        sheet
          ..lastPaint = _paintCount
          ..drawTo(canvas);
      }
    }
    if (_wanted.isNotEmpty && _paintCount > 1) {
      _fillLater();
    }
  }

  void _fillLater() {
    if (_isFilling || _isDisposed) {
      return;
    }
    _isFilling = true;
    final SchedulerBinding(:schedulerPhase, :addPostFrameCallback) =
        SchedulerBinding.instance;
    if (schedulerPhase == .idle) {
      unawaited(_fill());
    } else {
      addPostFrameCallback((_) => unawaited(_fill()));
    }
  }

  /// Gets all that was missing in the last picture.
  Future<void> _fill() async {
    try {
      while (!_isDisposed && _isTrusted != false && await _addSheet()) {}
    } on Exception {
      // Such as no graphics while the application is in the background. The
      // paragraphs stay, and the next picture asks again.
    } finally {
      _isFilling = false;
    }
  }

  /// For a test, which cannot wait for it.
  Future<void> fill() => _fill();

  Future<bool> _addSheet() async {
    final keys = [
      for (final key in _wanted)
        if (!_has(key)) key,
    ];
    if (keys.length > fillCount) {
      keys.length = fillCount;
    }
    if (keys.isEmpty) {
      return false;
    }
    // While someone types there is one more now and then, at each of its four places.
    if (keys.length < fillCount ~/ 8) {
      for (final (:charCode, :style, quarter: _) in [...keys]) {
        for (var quarter = 0; quarter < 4; quarter++) {
          final key = (charCode: charCode, quarter: quarter, style: style);
          if (!_has(key) && !keys.contains(key)) {
            keys.add(key);
          }
        }
      }
    }
    // So that they do not become many commands, the small ones become one.
    final small = [
      for (final sheet in _sheets)
        if (sheet.keys.length <= fillCount ~/ 2) sheet,
    ];
    final joined = small.length < _kMaxSmall ? const <_Sheet>[] : small;
    for (final sheet in joined) {
      keys.addAll(sheet.keys);
    }
    if (!_makeRoom(keys.length * _slotByteCount, except: joined)) {
      return false;
    }
    final sheet = await _makeSheet(keys);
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
    _sheets.add(sheet);
    for (final (i, (:charCode, :quarter, :style)) in sheet.keys.indexed) {
      (_slots[style] ??= {})[_codeOf(charCode, quarter)] = (
        sheet: sheet,
        index: i,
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
        _slots[style]?.remove(_codeOf(charCode, quarter));
      }
      sheet.dispose();
      _sheets.remove(sheet);
    }
  }

  Future<_Sheet> _makeSheet(List<_Key> keys) async {
    sheetsMade++;
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)..scale(_ratio);
    final baselines = <double>[];
    final paragraphs = <(int, GlyphStyle), Paragraph>{};
    for (final (i, (:charCode, :quarter, :style)) in keys.indexed) {
      final paragraph = paragraphs[(charCode, style)] ??= _layout(
        String.fromCharCode(charCode),
        style,
      );
      final baseline = paragraph.alphabeticBaseline;
      baselines.add(baseline);
      canvas.drawParagraph(
        paragraph,
        Offset(
          (i % _columns * _width + _left + quarter / 4) / _ratio,
          (i ~/ _columns * _height + _baseline) / _ratio -
              baseline.roundToDouble(),
        ),
      );
    }
    final width = math.min(keys.length, _columns) * _width;
    final height = (keys.length / _columns).ceil() * _height;
    final picture = recorder.endRecording();
    try {
      // Not `toImageSync`, which does not tell when there is no image.
      final image = await picture.toImage(width, height);
      return _Sheet(keys, baselines, image, byteCount: width * height * 4);
    } finally {
      picture.dispose();
      for (final paragraph in paragraphs.values) {
        paragraph.dispose();
      }
    }
  }

  /// Whether the first characters of [sheet] look as those of the engine beside a whole
  /// pixel, on something dark and something light. If a later engine rounds in
  /// another way or mixes colors in another way, nothing is drawn from here.
  Future<bool> _check(_Sheet sheet) async {
    const x = 3.3, y = 0.4;
    final count = math.min(sheet.keys.length, _columns);
    final width = count * (_width + 1) + 8;
    Future<ByteData> draw(void Function(Canvas canvas, int i) paint) async {
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder)
        ..drawColor(const Color(0xFF1E1E1E), .src)
        ..drawRect(
          .fromLTWH(0, 0, width / 2, _height + 2),
          Paint()..color = const Color(0xFFFAFAFA),
        );
      for (var i = 0; i < count; i++) {
        paint(canvas, i);
      }
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, _height + 2);
      picture.dispose();
      final data = await image.toByteData();
      image.dispose();
      return data!;
    }

    final paragraphs = await draw((canvas, i) {
      final (:charCode, :quarter, :style) = sheet.keys[i];
      final paragraph = _layout(String.fromCharCode(charCode), style);
      canvas
        ..save()
        ..scale(_ratio)
        ..drawParagraph(
          paragraph,
          Offset(
            // The place that belongs to this quarter
            (_checkedPlace(i, x, quarter) + _left) / _ratio,
            (y + _baseline) / _ratio - paragraph.alphabeticBaseline.round(),
          ),
        )
        ..restore();
      paragraph.dispose();
    });
    final images = await draw((canvas, i) {
      final (:quarter, charCode: _, style: _) = sheet.keys[i];
      sheet.reserve();
      sheet.rects.setAll(0, [
        (i * _width).toDouble(),
        0,
        ((i + 1) * _width).toDouble(),
        _height.toDouble(),
      ]);
      sheet.transforms.setAll(0, [
        1,
        0,
        (_checkedPlace(i, x, quarter) + 0.125).floorToDouble(),
        (y + 0.5).floorToDouble(),
      ]);
      sheet.drawTo(canvas);
    });
    var lit = 0;
    for (var i = 0; i < paragraphs.lengthInBytes; i++) {
      final a = paragraphs.getUint8(i), b = images.getUint8(i);
      if ((a - b).abs() > _kMaxDifference) {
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

  double _checkedPlace(int i, double x, int quarter) =>
      x.floorToDouble() + i * (_width + 1) + quarter / 4 + 0.05;
}

typedef _Key = ({int charCode, int quarter, GlyphStyle style});
typedef _Slot = ({_Sheet sheet, int index});

/// One of the images, with what is drawn from it next.
class _Sheet(
  final List<_Key> keys,

  /// Where the engine says that the baseline of each is.
  final List<double> baselines,
  final Image _image, {
  required final int byteCount,
}) {
  int lastPaint = 0;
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

  void drawTo(Canvas canvas) {
    canvas.drawRawAtlas(
      _image,
      .sublistView(transforms, 0, 4 * count),
      .sublistView(rects, 0, 4 * count),
      null,
      null,
      null,
      // A pixel of the image is one of the screen.
      Paint()..filterQuality = .none,
    );
    count = 0;
  }

  /// A picture that was drawn from it keeps the image for itself.
  void dispose() => _image.dispose();
}

/// Characters of one advance beside each other, with their places in the atlas.
class GridGlyphs(final List<(String text, GlyphStyle style)> _runs) {
  Int32List _places = Int32List(0);
  List<_Slot> _slots = const [];

  /// Where the engine would say that the baseline of them as a paragraph is.
  double _baseline = 0;

  GlyphAtlas? _atlas;
  int _generation = -1;
  double _start = -1;
  bool _isReady = false;

  /// Whether one begins just between two quarters of a pixel at this [_start].
  bool _isUncertain = false;

  /// Finds the characters of a text that begins at [start], in pixels. Returns
  /// whether all are there. The missing ones are asked for.
  bool _prepare(GlyphAtlas atlas, double start) {
    if (_atlas == atlas && _start == start) {
      if (_isUncertain) {
        return false;
      }
      if (_isReady && _generation == atlas._generation) {
        return true;
      }
    }
    _atlas = atlas;
    _generation = atlas._generation;
    _start = start;
    _isReady = _isUncertain = false;
    var count = 0;
    for (final (text, _) in _runs) {
      for (var i = 0; i < text.length; i++) {
        if (!_isSpace(text.codeUnitAt(i))) {
          count++;
        }
      }
    }
    final places = Int32List(count);
    final slots = <_Slot>[];
    final GlyphAtlas(:_left, _slots: all, :_wanted) = atlas;
    final advance = atlas._cell * atlas._ratio;
    var baseline = 0.0;
    var column = 0;
    for (final (text, style) in _runs) {
      final ofStyle = all[style];
      for (var i = 0; i < text.length; i++, column++) {
        final charCode = text.codeUnitAt(i);
        if (_isSpace(charCode)) {
          continue;
        }
        // As the engine finds the quarter of a pixel.
        final x = start + column * advance + 0.125;
        final whole = x.floor();
        final quarters = (x - whole) * 4;
        final quarter = quarters.floor();
        final rest = quarters - quarter;
        if (rest < GlyphAtlas._kTie || rest > 1 - GlyphAtlas._kTie) {
          _isUncertain = true;
          return false;
        }
        if (ofStyle?[GlyphAtlas._codeOf(charCode, quarter)] case final slot?) {
          baseline = math.max(baseline, slot.sheet.baselines[slot.index]);
          if (slots.length < count) {
            places[slots.length] = whole - _left;
            slots.add(slot);
          }
        } else {
          _wanted.add((charCode: charCode, quarter: quarter, style: style));
        }
      }
    }
    if (slots.length < count) {
      return false;
    }
    _places = places;
    _slots = slots;
    _baseline = baseline;
    return _isReady = true;
  }

  static bool _isSpace(int charCode) => charCode == 0x20 || charCode == 0xA0;
}
