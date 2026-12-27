import 'dart:math' as math;

import '../../../../base/common/errors.dart';
import '../../../common/core/misc/eol_counter.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/model.dart';
import '../../../common/model/mirror_text_model.dart';
import '../../../common/text_model_events.dart';
import '../../../common/view_event_handler.dart';
import '../../../common/view_events.dart';
import '../../../common/view_layout/lines_layout.dart';
import '../../../common/view_model/view_context.dart';

/// How high a [ViewZone] is.
class const ViewZoneHeight._(final double _lines, final double _pixels) {
  /// As high as that many lines of the usual height, also when that changes.
  const new lines(double count) : this._(count, 0);

  const new pixels(double height) : this._(0, height);

  int _toPixels(double lineHeight) => (_lines * lineHeight + _pixels).toInt();
}

/// Room between two lines of the editor for something else, such as a peeked
/// definition or the deleted lines of a diff.
///
/// [ViewZones.changeZones] puts it into the editor and changes it there. The zone
/// follows its text: behind the end of a line it stays with that end, and behind
/// a column with what stands in front of it. In a part of the text that is replaced
/// it keeps the number of its line.
class ViewZone({
  /// The line in front of it, 0 for the start of the text.
  required int afterLineNumber,

  /// The place in the line, for one that is wrapped. Without it the zone is behind
  /// the whole line.
  int? afterColumn,

  /// To which part of a wrapped line [afterColumn] belongs if it is where two of
  /// them meet.
  PositionAffinity? affinity,
  ViewZoneHeight height = const .lines(1),

  /// How wide the text has to be at least, in pixels, so that all of the zone can
  /// be scrolled into view.
  int minWidth = 0,

  /// The order of the zones behind the same line. Without it that is
  /// [afterColumn], and those behind the whole line come last.
  int? ordinal,

  /// Whether it is there while its line is folded away.
  final bool showsInHiddenArea = false,

  /// Whether a click on it is one on the text beside it. Otherwise the editor does
  /// nothing.
  final bool sendsClicksToText = false,
}) {
  int _lineNumber = afterLineNumber;

  /// The end of the line if the zone is behind all of it.
  int _column = afterColumn ?? _kUnknownEnd;
  bool _isBehindLine = afterColumn == null;
  PositionAffinity? _affinity = affinity;
  ViewZoneHeight _height = height;
  int _minWidth = minWidth;
  int? _givenOrdinal = ordinal;
  late int _ordinal = _computeOrdinal();

  /// Behind everything that a line can have.
  static const _kUnknownEnd = 0x3fffffff;

  /// Those that it belongs to, and its room there.
  ViewZones? _owner;
  WhitespaceId? _id;

  /// The line in front of it, as the text is now.
  int get afterLineNumber => _lineNumber;

  /// The place in the line, as the text is now, or null behind the whole line.
  int? get afterColumn => _isBehindLine ? null : _column;

  PositionAffinity? get affinity => _affinity;
  ViewZoneHeight get height => _height;
  int get minWidth => _minWidth;
  int get ordinal => _ordinal;

  int _computeOrdinal() => _givenOrdinal ?? afterColumn ?? 10000;

  /// Whether its line is folded away and the zone with it.
  bool get isHidden => _isHidden;
  bool _isHidden = false;

  /// Whether the line in front of it is folded away. Its room is then behind an
  /// earlier line and does not move along with its own.
  bool _isLineHidden = false;

  /// Has to be called when the line can have another end that is not known yet.
  void _forgetEnd() {
    if (_isBehindLine) {
      _column = _kUnknownEnd;
    }
  }

  /// Follows the text through [change]. Returns whether its room has to be computed
  /// anew. If not, it has moved along with the lines of the view.
  bool _follow(ModelContentChange change) {
    if (_lineNumber == 0) {
      return false;
    }
    final Range(startPosition: start, endPosition: end, :isEmpty) =
        change.range;
    final line = _lineNumber;
    final place = Position(line, _column);
    final EolCount(:eolCount, :firstLineLength, :lastLineLength) = change.lines;
    if (place.isBefore(start)) {
      // Its own line can be wrapped elsewhere, and the next one be hidden now.
      return start.lineNumber <= line + 1;
    }
    if (isEmpty && place == start) {
      if (_isBehindLine) {
        _column += firstLineLength;
      }
    } else if (place.isBefore(end)) {
      _lineNumber = math.min(line, start.lineNumber + eolCount);
      _forgetEnd();
    } else {
      _lineNumber += eolCount - (end.lineNumber - start.lineNumber);
      if (line == end.lineNumber) {
        _column += lastLineLength - (end.column - 1);
        if (eolCount == 0) {
          _column += start.column - 1;
        }
      }
    }
    return line <= end.lineNumber;
  }
}

/// Changes the zones of an editor, as long as the callback of
/// [ViewZones.changeZones] runs.
abstract interface class ViewZoneChanges {
  /// Returns [zone].
  ViewZone add(ViewZone zone);

  /// Does nothing if [zone] is not in this editor.
  void remove(ViewZone zone);

  /// Moves [zone] behind [afterColumn] of the line [afterLineNumber], or behind the
  /// whole line, as a new one with these. Does nothing if it is not in this editor.
  void move(
    ViewZone zone, {
    required int afterLineNumber,
    int? afterColumn,
    PositionAffinity? affinity,
  });

  /// What is not given stays as it is. Does nothing if [zone] is not in this
  /// editor.
  void update(
    ViewZone zone, {
    ViewZoneHeight? height,
    int? minWidth,
    int? ordinal,
  });
}

typedef _Room = ({int afterLineNumber, int height});

/// The zones of an editor. Gives them their room and keeps it right.
class ViewZones(final ViewContext _context) extends ViewEventHandler {
  final Map<WhitespaceId, ViewZone> _zones = {};

  this {
    _context.addEventHandler(this);
    registerDisposable(_context.viewModel.onDidFollowText.listen(_followText));
  }

  @override
  void dispose() {
    _context.removeEventHandler(this);
    for (final zone in _zones.values) {
      zone
        .._owner = null
        .._id = null;
    }
    _zones.clear();
    super.dispose();
  }

  /// The zone with the room [id], as [ViewZoneTarget] has it.
  ViewZone? operator [](WhitespaceId id) => _zones[id];

  double get _lineHeight => _context.configuration.options.get(.lineHeight);

  /// Adds, removes and changes zones together, so that all of it is one change for
  /// the view. Returns whether there was any.
  bool changeZones(void Function(ViewZoneChanges change) callback) {
    var hasChanged = false;
    _context.viewModel.changeWhitespace((accessor) {
      final changes = _Changes(this, accessor);
      try {
        callback(changes);
      } catch (error, stackTrace) {
        onUnexpectedError(error, stackTrace);
      } finally {
        changes._isValid = false;
        hasChanged = changes._hasChanged;
      }
    });
    return hasChanged;
  }

  @override
  void handleEvents(List<ViewEvent> events) {
    if (_zones.isEmpty) {
      return;
    }
    if (events.any(_movesZones)) {
      _placeAgain((_) => true);
      return;
    }
    // A text that is only shown can part a wrapped line elsewhere.
    for (final event in events) {
      if (event case ViewLinesChangedEvent(
        :final fromLineNumber,
        :final count,
      )) {
        _placeAgain((room) {
          final index = room.afterLineNumber - fromLineNumber;
          return 0 <= index && index < count;
        });
      }
    }
  }

  /// Changes of the text come from [_followText].
  static bool _movesZones(ViewEvent event) => switch (event) {
    ViewLineMappingChangedEvent() => true,
    ViewConfigurationChangedEvent() => event.hasChanged(.lineHeight),
    _ => false,
  };

  void _followText(ModelContentChangedEvent event) {
    if (event.isFlush) {
      // Nothing is left of the old text. The numbers of the lines stay.
      for (final zone in _zones.values) {
        zone._forgetEnd();
      }
      _placeAgain((_) => true);
    } else if (!event.isEolChange) {
      final concerned = {
        for (final MapEntry(key: id, value: zone) in _zones.entries)
          if (event.changes.fold(
            zone._isLineHidden,
            (isConcerned, change) => zone._follow(change) || isConcerned,
          ))
            id,
      };
      if (concerned.isNotEmpty) {
        _placeAgain((room) => concerned.contains(room.id));
      }
    }
  }

  /// Computes the rooms again that [concerns] says.
  void _placeAgain(bool Function(EditorWhitespace room) concerns) =>
      _context.viewModel.changeWhitespace((accessor) {
        for (final room in _context.viewLayout.whitespaces) {
          if (_zones[room.id] case final zone? when concerns(room)) {
            final (:afterLineNumber, :height) = _placeOf(zone);
            if (afterLineNumber != room.afterLineNumber ||
                height != room.height) {
              accessor.changeOneWhitespace(
                room.id,
                afterLineNumber: afterLineNumber,
                height: height,
              );
            }
          }
        }
      });

  /// Computes the room of [zone]. Its place is then one that is in the text.
  _Room _placeOf(ViewZone zone) {
    final height = zone._height._toPixels(_lineHeight);
    if (zone._lineNumber == 0) {
      zone
        .._isHidden = false
        .._isLineHidden = false;
      return (afterLineNumber: 0, height: height);
    }
    final model = _context.viewModel.model;
    final before = model.validatePosition(
      Position(zone._lineNumber, zone._column),
    );
    zone
      .._lineNumber = before.lineNumber
      .._column = before.column;
    final after = model.validatePosition(
      before.column == model.getLineMaxColumn(before.lineNumber)
          ? Position(before.lineNumber + 1, 1)
          : Position(before.lineNumber, before.column + 1),
    );
    final converter = _context.viewModel.coordinatesConverter;
    zone
      .._isHidden =
          !zone.showsInHiddenArea && !converter.modelPositionIsVisible(after)
      .._isLineHidden = !converter.modelPositionIsVisible(before);
    return (
      afterLineNumber: converter
          .convertModelPositionToViewPosition(
            before,
            affinity: zone._affinity,
            allowZeroLineNumber: true,
          )
          .lineNumber,
      height: zone._isHidden ? 0 : height,
    );
  }
}

class _Changes(
  final ViewZones _owner,
  final IWhitespaceChangeAccessor _accessor,
) implements ViewZoneChanges {
  bool _isValid = true;
  bool _hasChanged = false;

  void _assertValid() {
    if (!_isValid) {
      throw StateError('The zones can only be changed inside of the callback.');
    }
  }

  @override
  ViewZone add(ViewZone zone) {
    _assertValid();
    if (zone._owner != null) {
      throw StateError('The zone is already in an editor.');
    }
    _hasChanged = true;
    // The text can have changed since it was in an editor the last time.
    zone._forgetEnd();
    final room = _owner._placeOf(zone);
    final id = _accessor.insertWhitespace(
      room.afterLineNumber,
      ordinal: zone._ordinal,
      height: room.height,
      minWidth: zone._minWidth,
    );
    zone
      .._owner = _owner
      .._id = id;
    return _owner._zones[id] = zone;
  }

  @override
  void remove(ViewZone zone) {
    _assertValid();
    if (zone._owner != _owner) {
      return;
    }
    _hasChanged = true;
    _accessor.removeWhitespace(zone._id!);
    _owner._zones.remove(zone._id);
    zone
      .._owner = null
      .._id = null
      .._isHidden = false;
  }

  @override
  void move(
    ViewZone zone, {
    required int afterLineNumber,
    int? afterColumn,
    PositionAffinity? affinity,
  }) {
    _assertValid();
    if (zone._owner == _owner) {
      zone
        .._lineNumber = afterLineNumber
        .._column = afterColumn ?? ViewZone._kUnknownEnd
        .._isBehindLine = afterColumn == null
        .._affinity = affinity;
      _change(zone);
    }
  }

  @override
  void update(
    ViewZone zone, {
    ViewZoneHeight? height,
    int? minWidth,
    int? ordinal,
  }) {
    _assertValid();
    if (zone._owner == _owner) {
      zone
        .._height = height ?? zone._height
        .._minWidth = minWidth ?? zone._minWidth
        .._givenOrdinal = ordinal ?? zone._givenOrdinal;
      _change(zone);
    }
  }

  void _change(ViewZone zone) {
    _hasChanged = true;
    final room = _owner._placeOf(zone);
    _accessor.changeOneWhitespace(
      zone._id!,
      afterLineNumber: room.afterLineNumber,
      height: room.height,
      ordinal: zone._ordinal = zone._computeOrdinal(),
      minWidth: zone._minWidth,
    );
  }
}
