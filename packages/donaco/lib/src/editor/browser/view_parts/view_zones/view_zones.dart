import '../../../../base/common/errors.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/model.dart';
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
/// a column with what stands in front of it.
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
  int _afterLineNumber = afterLineNumber;
  int? _afterColumn = afterColumn;
  PositionAffinity? _affinity = affinity;
  ViewZoneHeight _height = height;
  int _minWidth = minWidth;
  int? _givenOrdinal = ordinal;
  late int _ordinal = _computeOrdinal();

  /// Those that it belongs to, and its room there.
  ViewZones? _owner;
  WhitespaceId? _id;

  /// Follows its place in the text.
  String? _trackedRange;

  /// The line in front of it, as the text is now.
  int get afterLineNumber {
    _owner?._follow(this);
    return _afterLineNumber;
  }

  /// The place in the line, as the text is now, or null behind the whole line.
  int? get afterColumn {
    _owner?._follow(this);
    return _afterColumn;
  }

  PositionAffinity? get affinity => _affinity;
  ViewZoneHeight get height => _height;
  int get minWidth => _minWidth;
  int get ordinal => _ordinal;

  int _computeOrdinal() => _givenOrdinal ?? _afterColumn ?? 10000;

  /// Whether its line is folded away and the zone with it.
  bool get isHidden => _isHidden;
  bool _isHidden = false;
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
  }

  @override
  void dispose() {
    _context.removeEventHandler(this);
    for (final zone in _zones.values) {
      _release(zone);
    }
    _zones.clear();
    super.dispose();
  }

  /// The zone with the room [id], as [ViewZoneTarget] has it.
  ViewZone? operator [](WhitespaceId id) => _zones[id];

  double get _lineHeight => _context.configuration.options.get(.lineHeight);

  ITextModel get _model => _context.viewModel.model;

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
    if (_zones.isNotEmpty && events.any(_movesZones)) {
      _placeAgain();
    }
  }

  static bool _movesZones(ViewEvent event) => switch (event) {
    ViewFlushedEvent() ||
    ViewLineMappingChangedEvent() ||
    ViewLinesInsertedEvent() ||
    ViewLinesDeletedEvent() => true,
    ViewConfigurationChangedEvent() => event.hasChanged(.lineHeight),
    _ => false,
  };

  void _placeAgain() => _context.viewModel.changeWhitespace((accessor) {
    for (final whitespace in _context.viewLayout.whitespaces) {
      if (_zones[whitespace.id] case final zone?) {
        _follow(zone);
        final room = _placeOf(zone);
        if (room.afterLineNumber != whitespace.afterLineNumber ||
            room.height != whitespace.height) {
          accessor.changeOneWhitespace(
            whitespace.id,
            afterLineNumber: room.afterLineNumber,
            height: room.height,
          );
        }
      }
    }
  });

  /// Reads where the text of [zone] is now. After a new text nothing is there to
  /// read, and it keeps its last place.
  void _follow(ViewZone zone) {
    if (zone._trackedRange case final id?) {
      if (_model.getTrackedRange(id)?.startPosition case final position?) {
        zone._afterLineNumber = position.lineNumber;
        if (zone._afterColumn != null) {
          zone._afterColumn = position.column;
        }
      }
    }
  }

  /// Computes the room of [zone], and follows its place from now on.
  _Room _placeOf(ViewZone zone) {
    final height = zone._height._toPixels(_lineHeight);
    if (zone._afterLineNumber == 0) {
      _track(zone, null);
      zone._isHidden = false;
      return (afterLineNumber: 0, height: height);
    }
    final model = _model;
    var before = model.validatePosition(
      Position(zone._afterLineNumber, zone._afterColumn ?? 1),
    );
    final end = model.getLineMaxColumn(before.lineNumber);
    if (zone._afterColumn == null) {
      before = Position(before.lineNumber, end);
    }
    _track(zone, before);
    final after = model.validatePosition(
      before.column == end
          ? Position(before.lineNumber + 1, 1)
          : Position(before.lineNumber, before.column + 1),
    );
    final converter = _context.viewModel.coordinatesConverter;
    zone._isHidden =
        !zone.showsInHiddenArea && !converter.modelPositionIsVisible(after);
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

  void _track(ViewZone zone, Position? position) {
    final id = zone._trackedRange;
    if (position == null
        ? id == null
        : id != null && _model.getTrackedRange(id)?.startPosition == position) {
      return;
    }
    // Only its start counts, and that stays where it is when something is typed
    // there: a new line behind the end of a line comes below the zone.
    zone._trackedRange = _model.setTrackedRange(
      id,
      position == null ? null : Range.fromPositions(position),
      .growsOnlyWhenTypingBefore,
    );
  }

  void _release(ViewZone zone) {
    _follow(zone);
    _track(zone, null);
    zone
      .._owner = null
      .._id = null
      .._isHidden = false;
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
    _owner._release(zone);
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
        .._afterLineNumber = afterLineNumber
        .._afterColumn = afterColumn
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
      _owner._follow(zone);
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
