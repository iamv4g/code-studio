import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:donaco/donaco.dart' show FontInfo;
import 'package:flutter/foundation.dart'
    show ErrorDescription, FlutterError, FlutterErrorDetails, visibleForTesting;
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter/scheduler.dart';

import 'glyph_pairs.dart';
import 'glyph_sheet.dart';

export 'glyph_sheet.dart' show GlyphStyle;

/// Where a picture lies behind a whole pixel of the screen, in pixels, and how
/// many of them a point has there. Only so much decides how its letters look.
typedef PixelPlace = ({Offset offset, double scale});

/// A picture with text while it is painted: what its letters may come from, and
/// what they came from.
class TextPicture({
  /// Null where the letters cannot come from an atlas, for example because
  /// something around the editor turns them.
  final PixelPlace? place,

  /// Where it lay when letters last came from an atlas, if the picture is on
  /// the screen. When something around it begins to change, the letters of that
  /// place may be drawn, a little soft, for the few pictures until the
  /// paragraphs are made. Null for a picture that has to be exact.
  final PixelPlace? draftPlace,

  /// Whether the scale of [place] is only most likely right. If it is, the
  /// picture is the same, and if not, a little soft.
  final bool isLikely = false,
}) {
  /// Whether the letters are those of [draftPlace], and the next picture goes
  /// on with the paragraphs.
  bool isDraft = false;

  /// Whether letters came from an atlas.
  bool hasAtlasLetters = false;

  /// The scale at which they can come from one, or null if there is none. A picture
  /// without such letters looks the same at each place, and has to be painted again only
  /// to get them.
  double? atlasScale;
}

/// Images with the characters of one font, from which those of a page are drawn
/// with a few commands. The engine needs one for each run of a paragraph, which
/// is most of the work for a picture with many colors.
///
/// It is a cache beside the paragraphs and never needed: what is not in it is
/// drawn as a paragraph, with the same pixels. So nothing waits for it. It gets
/// characters between two frames, a few at a time, and only for a font that has
/// been there for a moment and a text that was painted twice, so that a step of
/// the zoom or a file that is only looked at makes none.
class GlyphAtlas._(
  final FontInfo _font, {
  required final double _cell,
  required final double _ascent,
  required final double _descent,

  /// Where the engine says that the baseline of its paragraphs is.
  required final double _reported,

  /// Lays out a text, which most times is one character.
  required final Paragraph Function(String text, GlyphStyle style) _layout,
}) {
  /// Whether text is drawn from one where that looks the same. Without it all
  /// text comes from paragraphs.
  static bool isEnabled = const bool.fromEnvironment(
    'fonaco.glyphAtlas',
    defaultValue: true,
  );

  /// How many characters it gets at once. With fewer there are more images, and the
  /// engine keeps memory for each.
  static const _fillCount = 128;

  /// What all images of a font may take.
  @visibleForTesting
  static int maxByteCount = 4 << 20;

  /// How long a picture may make paragraphs while the letters of
  /// [TextPicture.draftPlace] are shown. With more the letters are sharp
  /// sooner, but the first pictures take longer.
  static Duration draftTime = const Duration(milliseconds: 1);

  static final Map<FontInfo, GlyphAtlas> _shared = _createShared();
  static Map<FontInfo, GlyphAtlas> _createShared() {
    final result = <FontInfo, GlyphAtlas>{};
    // The same font can look different from then on. Those who have an atlas
    // let go of it for the same reason.
    PaintingBinding.instance.systemFonts.addListener(() {
      result.clear();
      GlyphPairs.forgetAll();
    });
    return result;
  }

  /// The one of [font] for all editors. Each [release]s it again.
  factory acquire(
    FontInfo font, {
    required double cell,
    required double ascent,
    required double descent,
    required double reported,
    required Paragraph Function(String text, GlyphStyle style) layout,
  }) {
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

  /// The scale at which its letters look right, or null if they never do.
  double? get scale => _isTrusted == false ? null : _ratio;

  /// Whether it gets what was missing after a picture. A test with a clock of
  /// its own calls [fill], since no image arrives in it.
  @visibleForTesting
  static bool fillsAlone = true;

  /// For tests and measurements.
  static Iterable<GlyphAtlas> get all => _shared.values;
  static int pieceCount = 0;
  static int paragraphCount = 0;
  int get byteCount => _sheets.fold(0, (sum, sheet) => sum + sheet.byteCount);
  List<int> get byteCounts => [for (final it in _sheets) it.byteCount];
  int get slotCount => _sheets.fold(0, (sum, sheet) => sum + sheet.keys.length);

  /// Whether the engine draws as this class believes, or null while nobody
  /// knows.
  bool? get isTrusted => _isTrusted;
  bool? _isTrusted;

  double get _ratio => _font.pixelRatio;

  late final GlyphPrinter _printer = GlyphPrinter(
    ratio: _ratio,
    left: _left,
    layout: _layout,
  );

  // Whether a character is all there is looked at when it was drawn.
  late final int _left = (_font.fontSize * 0.1 * _ratio).ceil() + 2;
  late final SlotRoom _low = _roomWith(above: 0, right: 0.1);

  /// For letters with marks, and for those that lean to the right.
  late final SlotRoom _high = _roomWith(above: 0.4, right: 0.35);
  SlotRoom _roomWith({required double above, required double right}) {
    int pixels(double points) => (points * _ratio).ceil() + 1;
    final baseline = pixels(_ascent + above * _font.fontSize);
    return (
      width: _left + pixels(_cell + right * _font.fontSize) + 1,
      baseline: baseline,
      height: baseline + pixels(_descent + above / 3 * _font.fontSize),
    );
  }

  /// Which need the [_high] room although they are ASCII, and which do not even
  /// have enough of that.
  final Set<GlyphKey> _tall = {};

  /// What stays a paragraph, also because its look depends on more than its
  /// key.
  final Set<GlyphKey> _tooLarge = {};
  SlotRoom _roomOf(GlyphKey key) =>
      key.charCode < 0x7F && !key.style.isItalic && !_tall.contains(key)
      ? _low
      : _high;
  final List<GlyphSheet> _sheets = [];
  final Map<GlyphStyle, _Slots> _slots = {};

  /// What was missing in the last frame.
  final Set<GlyphKey> _wanted = {};

  /// Another number when a character has another place or a new one is there.
  int _generation = 0;

  /// The engine keeps megabytes for a while for each image it makes. A size
  /// that the zoom only goes through is not worth them, also if something is
  /// typed there.
  @visibleForTesting
  static Duration fillDelay = const Duration(milliseconds: 500);
  final Stopwatch _age = Stopwatch()..start();

  /// How many frames were painted. Several editors can take part in one.
  int _frameCount = 0;
  Duration? _frame;
  Future<void>? _filling;

  /// What is known of characters beside each other
  final Map<_Face, GlyphPairs> _pairs = {};
  _Face _faceOf(GlyphStyle style) =>
      (isBold: style.isBold && !_isAlwaysBold, isItalic: style.isItalic);

  /// Bold characters have the face of the others then.
  late final bool _isAlwaysBold =
      _font.fontWeight == 'bold' || _font.fontWeight == '700';
  GlyphPairs _pairsOf(_Face face) => _pairs[face] ??= .of(
    _font,
    isBold: face.isBold,
    isItalic: face.isItalic,
    cell: _cell,
    layout: _layout,
  );
  bool get _hasWantedPairs => _pairs.values.any((it) => it.hasWanted);

  /// How many characters beside each other can come from here. The engine adds up their
  /// widths with small errors. Somewhere behind 250 they begin to put some a quarter of a
  /// pixel beside, and after thousands whole ones. A line is divided at the first space
  /// behind 200.
  static const maxLength = 240;

  static int _codeOf(int charCode, int quarter) => charCode * 4 + quarter;
  _Slot? _slotOf(GlyphKey key) =>
      _slots[key.style]?[_codeOf(key.charCode, key.quarter)];
  bool _has(GlyphKey key) => _slotOf(key) != null;

  /// Whether the letters of another place are shown until the paragraphs are
  /// made.
  bool get isDraft => _picture.isDraft;

  late double _dx;
  late double _dy;

  /// Whether letters at [place] look as those in here.
  bool canDrawAt(PixelPlace? place) => place != null && place.scale == scale;

  /// Begins [picture], which is painted to [canvas]. Returns whether characters
  /// can come from here at all.
  bool begin(Canvas canvas, TextPicture picture) {
    final place = picture.isDraft ? picture.draftPlace : picture.place;
    if (!canDrawAt(place)) {
      return false;
    }
    final transform = canvas.getTransform();
    _dx = transform[12] / transform[0] + place!.offset.dx / _ratio;
    _dy = transform[13] / transform[5] + place.offset.dy / _ratio;
    final scheduler = SchedulerBinding.instance;
    final frame = scheduler.schedulerPhase == .idle
        ? null
        : scheduler.currentSystemFrameTimeStamp;
    if (frame == null || frame != _frame) {
      _frame = frame;
      _frameCount++;
      _wanted.clear();
    }
    _canvas = canvas;
    _picture = picture;
    if (_row != _nowhere) {
      // An error has ended the last picture before it was drawn.
      for (final sheet in _sheets) {
        sheet.clear();
      }
      _forgetRows();
    }
    // Until then nothing is looked for either.
    if (_sheets.isEmpty && fillsAlone && _age.elapsed < fillDelay) {
      return false;
    }
    // Only [add] knows whether anything of this text can come from here.
    picture.atlasScale = null;
    return true;
  }

  /// Where to draw a line whose characters stand at [y]. If that is nearly
  /// between two pixels it is a 64th of one further to its side. The engine has
  /// smaller numbers, and with their errors it could decide for each line in
  /// another way.
  double settle(double y) {
    final row = _rowOf(y, _reported);
    final rest = row - row.roundToDouble();
    if (rest.abs() >= _tie) {
      return y;
    }
    final side = rest.abs() < 1e-6 ? _tieSide : rest.sign;
    return y + side / 64 / _ratio;
  }

  /// Where a baseline goes that is just between two pixels: 1 is down, as Skia
  /// and Impeller do. 0 while nobody knows, then such a line stays a paragraph.
  int _tieSide = 0;

  /// The row of pixels of a baseline at [y], with what rounds it. The paragraph
  /// is put where the baseline is that the engine tells, and that is
  /// [reported]. It draws the text at a whole point beside it.
  double _rowOf(double y, double reported) =>
      (_dy + y - reported + reported.roundToDouble()) * _ratio + 0.5;

  late Canvas _canvas;
  late TextPicture _picture;

  /// The row of the baseline of what was added last, and how far down the
  /// characters that wait to be drawn reach: those of that line, and those of
  /// the lines above it.
  int _row = _nowhere;
  int _bottom = _nowhere;
  int _bottomAbove = _nowhere;

  static const _nowhere = -1000000000;

  void _forgetRows() {
    _row = _bottom = _bottomAbove = _nowhere;
  }

  void drawAdded() {
    if (_row != _nowhere) {
      _drawAdded();
    }
  }

  /// Adds the characters of [glyphs], the first at [origin] on the baseline.
  /// Returns false if they have to be drawn as a paragraph.
  bool add(GridGlyphs glyphs, Offset origin) {
    final isThere = glyphs._prepare(this, (_dx + origin.dx) * _ratio);
    if (!glyphs._isTooLarge) {
      _picture.atlasScale = this.scale;
    }
    if (!isThere) {
      paragraphCount++;
      return false;
    }
    final y = _rowOf(origin.dy, glyphs._baseline);
    final row = y.floor();
    if (y - row < _tie || y - row > 1 - _tie) {
      paragraphCount++;
      return false;
    }
    pieceCount++;
    _picture.hasAtlasLetters = true;
    if (glyphs._places.isEmpty) {
      return true;
    }
    // Two parts of one line do not touch: so short ones are divided behind a space.
    if (row != _row) {
      _bottomAbove = math.max(_bottomAbove, _bottom);
      _bottom = _nowhere;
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
      final _Slot(:sheet, :area, :baseline) = slots[i]!;
      final batch = sheet.batchOf(passes[i]);
      final to = batch.reserve();
      batch.rects
        ..[to] = area.left
        ..[to + 1] = area.top
        ..[to + 2] = area.right
        ..[to + 3] = area.bottom;
      batch.transforms
        // Nothing is turned, so that the number behind it stays 0.
        ..[to] = scale
        ..[to + 2] = places[i] * scale - _dx
        ..[to + 3] = (row - baseline) * scale - _dy;
    }
    return true;
  }

  /// How near to the place between two pixels nobody can tell which one it will
  /// be.
  static const _tie = 1e-3;

  /// Draws what was added, and gets what was missing.
  void end() {
    drawAdded();
    if ((_wanted.isNotEmpty || _hasWantedPairs) &&
        _frameCount > 1 &&
        !_picture.isDraft) {
      _fillLater();
    }
  }

  void _drawAdded() {
    _forgetRows();
    final isSoft = _picture.isDraft || _picture.isLikely;
    for (var pass = 0, isLast = false; !isLast; pass++) {
      isLast = true;
      for (final sheet in _sheets) {
        if (sheet.drawTo(_canvas, pass, isSoft: isSoft)) {
          sheet
            ..lastPaint = _frameCount
            ..lastUse = _age.elapsed;
        }
        isLast = isLast && sheet.passCount <= pass + 1;
      }
    }
  }

  void _fillLater() {
    if (!fillsAlone) {
      return;
    }
    if (SchedulerBinding.instance.schedulerPhase == .idle) {
      unawaited(fill());
    } else {
      SchedulerBinding.instance.addPostFrameCallback((_) => unawaited(fill()));
    }
  }

  /// Gets all that was missing in the last picture. It is called without
  /// waiting for it, but for tests.
  Future<void> fill() =>
      _filling ??= _fill().whenComplete(() => _filling = null);

  Future<void> _fill() async {
    try {
      for (final pairs in [..._pairs.values]) {
        await pairs.compare();
      }
      while (!_isDisposed &&
          (_isTrusted ??= await _check()) &&
          await _addSheet()) {}
    } on Exception {
      // Such as no graphics while the application is in the background. The
      // paragraphs stay, and the next picture asks again.
    } on Object catch (error, stack) {
      // A fault in the program would come again with each picture.
      _isTrusted = false;
      _drop(_sheets);
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'fonaco',
          context: ErrorDescription('while making images of glyphs'),
        ),
      );
    }
  }

  Future<bool> _check() async {
    // The text itself could have nothing but letters that say little, such as
    // transparent ones.
    final tieSide = await _printer.checkIn(_high);
    if (tieSide != null) {
      _tieSide = tieSide;
    }
    return tieSide != null;
  }

  Future<bool> _addSheet() async {
    // Each round makes this shorter: a key gets a slot, or once the higher
    // room, or is too large for good.
    final missing = [
      for (final key in _wanted)
        if (!_has(key) && !_tooLarge.contains(key)) key,
    ];
    if (missing.isEmpty) {
      return false;
    }
    final room = _roomOf(missing.first);
    final most = _mostOf(room);
    final keys = [...missing.where((key) => _roomOf(key) == room).take(most)];
    // While someone types there is one more now and then, at each of its four
    // places.
    if (keys.length < most ~/ 8) {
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
        if (sheet.room == room && sheet.keys.length <= most ~/ 2) sheet,
    ];
    final joined = <GlyphSheet>[];
    if (small.length >= _maxSmall) {
      for (final sheet in small) {
        final used = [
          for (final key in sheet.keys)
            if (_slotOf(key)?.sheet == sheet) key,
        ];
        if (_byteCountOf(keys.length + used.length, room) > _maxSheet) {
          break;
        }
        joined.add(sheet);
        keys.addAll(used);
      }
    }
    if (!_makeRoom(_byteCountOf(keys.length, room), except: joined)) {
      return false;
    }
    final sheet = await _printer.draw(keys, room);
    if (_isDisposed) {
      sheet.dispose();
      return false;
    }
    _drop(joined);
    // As new as the last picture, or the next one would take its place for what
    // that picture needs too, without an end.
    _sheets.add(
      sheet
        ..lastPaint = _frameCount
        ..lastUse = _age.elapsed,
    );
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
      (_slots[style] ??= _Slots())[_codeOf(charCode, quarter)] = _Slot(
        sheet,
        area: GlyphPrinter.slotAt(i, room),
        baseline: room.baseline,
        reported: sheet.baselines[i],
        ink: ink,
      );
    }
    _generation++;
    return true;
  }

  static const _maxSmall = 6;

  /// What one image may take. With all of the limit in one, a new letter would take the
  /// place of all others.
  static int get _maxSheet => maxByteCount ~/ 4;

  static int _byteCountOf(int count, SlotRoom room) =>
      GlyphPrinter.byteCountOf(GlyphPrinter.sizeOf(count, room));

  /// How many characters go into a new image: fewer if they are large.
  static int _mostOf(SlotRoom room) {
    var count = _fillCount;
    while (count > 1 && _byteCountOf(count, room) > _maxSheet) {
      count ~/= 2;
    }
    return count;
  }

  /// How long an image stays that no picture needs. A text that needs more than there is
  /// room for would else get and lose images with each picture while it scrolls.
  @visibleForTesting
  static Duration keepTime = const Duration(seconds: 1);

  /// Whether so much more is allowed, if necessary without what was not needed
  /// for the longest time. What was needed a moment ago stays.
  bool _makeRoom(int byteCount, {required List<GlyphSheet> except}) {
    final old = [
      for (final sheet in _sheets)
        if (sheet.lastPaint < _frameCount &&
            _age.elapsed - sheet.lastUse >= keepTime &&
            !except.contains(sheet))
          sheet,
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

  /// Lets go of all images, as if they had been lost.
  @visibleForTesting
  void dropAll() => _drop(_sheets);

  void _drop(List<GlyphSheet> sheets) {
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
    final styles = {
      for (final sheet in _sheets)
        for (final key in sheet.keys) key.style,
    };
    _slots.removeWhere((style, _) => !styles.contains(style));
  }
}

/// The characters that the engine puts together, in all colors
typedef _Face = ({bool isBold, bool isItalic});

/// Where a character is in its image.
class const _Slot(
  final GlyphSheet sheet, {
  required final Rect area,
  required final int baseline,

  /// Where the engine says that its baseline is.
  required final double reported,
  required final GlyphInk ink,
});

/// The characters of one style. While a text moves sideways each one is looked
/// up for each picture, so that the usual ones have a table.
class _Slots {
  final List<_Slot?> _usual = List.filled(4 * 0x80, null);
  final Map<int, _Slot> _others = {};

  _Slot? operator [](int code) =>
      code < _usual.length ? _usual[code] : _others[code];

  void operator []=(int code, _Slot? slot) {
    if (code < _usual.length) {
      _usual[code] = slot;
    } else if (slot == null) {
      _others.remove(code);
    } else {
      _others[code] = slot;
    }
  }
}

/// Characters of one advance beside each other, with their places in the atlas.
class GridGlyphs._(
  final List<(String text, GlyphStyle style)> _runs,
  final List<GlyphStyle> _styles,

  /// Of each character that is no space: its code, its column and its style.
  final Int32List _charCodes,
  final Int32List _columns,
  final Int32List _styleOf,
) {
  factory(List<(String text, GlyphStyle style)> runs) {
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
      runs,
      [for (final (_, style) in runs) style],
      .fromList(charCodes),
      .fromList(columns),
      .fromList(styleOf),
    );
  }

  /// Whether there is a space, which is as high as the font although nobody sees it.
  late final bool _hasSpace = _runs.any(
    (run) => run.$1.contains(' ') || run.$1.contains('\u00A0'),
  );

  late final Int32List _places = Int32List(_charCodes.length);

  /// Usually 0. The images are drawn one after another, so that a character of
  /// a later one covers its neighbor. Where they touch and it is the first one
  /// in the text, the neighbor is drawn in the next pass.
  late final Int32List _passes = Int32List(_charCodes.length);
  late final List<_Slot?> _slots = List.filled(_charCodes.length, null);

  /// Where the engine would say that the baseline of them as a paragraph is.
  late double _baseline;

  /// How far up and down from the baseline they reach
  late int _inkTop;
  late int _inkBottom;

  GlyphAtlas? _atlas;
  late List<_Slots?> _slotsOfStyles;
  late int _generation;
  late double _start;
  late bool _isReady;

  /// Whether one is larger than a slot.
  late bool _isTooLarge;

  /// Finds the characters of a text that begins at [start], in pixels. Returns
  /// whether all are there. The missing ones are asked for.
  bool _prepare(GlyphAtlas atlas, double start) {
    if (_atlas != atlas) {
      _areSame = null;
    }
    if (_atlas != atlas || _generation != atlas._generation) {
      _isTooLarge = _atlas == atlas && _isTooLarge;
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
    _areSame ??= _askForPairs(atlas);
    if (_areSame == false ||
        _columns.isNotEmpty && _columns.last >= GlyphAtlas.maxLength) {
      _isTooLarge = true;
      return false;
    }
    _start = start;
    final advance = atlas._cell * atlas._ratio;
    final left = atlas._left;
    var baseline = _hasSpace ? atlas._reported : 0.0;
    _inkTop = _inkBottom = 0;
    var isComplete = true;
    _Slot? last;
    late int lastPlace, pass;
    for (var i = 0; i < _charCodes.length; i++) {
      // The engine adds up the widths, with numbers of 32 bits. A letter that is just
      // between two quarters of a pixel can stand in the other one there, which nobody
      // sees.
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
    return _isReady = isComplete && _areSame != null;
  }

  /// Whether each character looks the same beside its neighbors as alone, or null while
  /// that is not known. The engine puts together what has one face, in all colors.
  bool? _areSame;

  bool? _askForPairs(GlyphAtlas atlas) {
    bool? result = true;
    int? last;
    _Face? lastFace;
    for (final (text, style) in _runs) {
      final face = atlas._faceOf(style);
      final pairs = atlas._pairsOf(face);
      if (face != lastFace) {
        last = null;
        lastFace = face;
      }
      for (var i = 0; i < text.length; i++) {
        final charCode = text.codeUnitAt(i);
        if (last != null) {
          switch (pairs.areSame(last, charCode)) {
            case false:
              return false;
            case null:
              result = null;
            case true:
          }
        }
        last = charCode;
      }
    }
    return result;
  }
}
