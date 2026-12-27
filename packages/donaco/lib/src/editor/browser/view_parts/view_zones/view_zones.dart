import '../../../../base/common/errors.dart';
import '../../../common/config/editor_configuration.dart';
import '../../../common/core/misc/eol_counter.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/model.dart';
import '../../../common/model/mirror_text_model.dart';
import '../../../common/text_model_events.dart';
import '../../../common/view_event_handler.dart';
import '../../../common/view_events.dart';
import '../../../common/view_layout/lines_layout.dart';
import '../../../common/view_model/view_model_impl.dart';

/// The column of the end of a line that is not known yet, behind everything that a
/// line can have.
const _kUnknownEnd = 0x3fffffff;

/// How high a [ViewZone] is.
class const ViewZoneHeight._(final double _lines, final double _pixels) {
  /// As high as that many lines of the usual height, also when that changes.
  const new lines(double count) : this._(count, 0);

  const new pixels(double height) : this._(0, height);

  int _toPixels(double lineHeight) => (_lines * lineHeight + _pixels).toInt();
}

/// How wide the widget in a [ViewZone] is.
enum ViewZoneWidth {
  /// As the part of the editor in which the text is seen. It stays where it is when
  /// the text scrolls sideways.
  view,

  /// As all of the text, with which it scrolls sideways. For something whose letters
  /// stand under those of the text, such as the deleted lines of a diff.
  text,
}

/// Room between two lines of the editor for something else, such as a peeked
/// definition or the deleted lines of a diff.
///
/// [ViewZones.changeZones] puts it into the editor and changes it there. The zone
/// follows its text: behind the end of a line it stays with that end, and behind
/// a column with what stands in front of it. In a part of the text that is replaced
/// it keeps the number of its line, but does not leave what was put there.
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
  /// nothing. The widget in it hears of no mouse and no finger then.
  final bool sendsClicksToText = false,
  final ViewZoneWidth width = .view,

  /// Whether the widget in it keeps its state while the zone is out of view or
  /// folded away. Otherwise it is made anew when the zone comes back, which takes
  /// less memory: one with a text field takes about 100 KB. One that has the focus is
  /// kept while it is only out of view.
  ///
  /// It lives no longer than the view that shows the editor. What must not be lost
  /// belongs into [content], such as the controller of a text field.
  final bool keepsWidget = false,

  /// What the widget in it is made from. The editor does not look at it, and does not
  /// dispose of it.
  final Object? content,
}) {
  int _lineNumber = afterLineNumber;

  /// The end of the line if the zone is behind all of it.
  int _column = afterColumn ?? _kUnknownEnd;
  bool _isBehindLine = afterColumn == null;
  PositionAffinity? _affinity = affinity;
  ViewZoneHeight _height = height;
  int _minWidth = minWidth;
  int? _givenOrdinal = ordinal;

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
  int get ordinal => _givenOrdinal ?? afterColumn ?? 10000;

  /// Whether its line is folded away and the zone with it.
  bool get isHidden => _isHidden;
  bool _isHidden = false;

  /// Whether the line in front of it is folded away. Its room is then behind an
  /// earlier line and does not move along with its own.
  late bool _isLineHidden;

  /// Has to be called when the line can have another end that is not known yet.
  void _forgetEnd() {
    if (_isBehindLine) {
      _column = _kUnknownEnd;
    }
  }

  /// Follows the text through [change], which is not above the line in front of it.
  void _follow(ModelContentChange change) {
    final Range(startPosition: start, endPosition: end, :isEmpty) =
        change.range;
    final line = _lineNumber;
    final place = Position(line, _column);
    final EolCount(:eolCount, :firstLineLength, :lastLineLength) = change.lines;
    if (place.isBefore(start)) {
      return;
    }
    if (isEmpty && place == start) {
      if (_isBehindLine) {
        _column += firstLineLength;
      }
    } else if (place.isBefore(end)) {
      var newEnd = Position(
        start.lineNumber + eolCount,
        lastLineLength + (eolCount == 0 ? start.column : 1),
      );
      if (newEnd.column == 1 &&
          newEnd.lineNumber > 1 &&
          end.lineNumber > start.lineNumber) {
        // That line has only text that was behind the change.
        newEnd = Position(newEnd.lineNumber - 1, _kUnknownEnd);
      }
      if (!place.isBefore(newEnd)) {
        _lineNumber = newEnd.lineNumber;
        _column = newEnd.column;
      }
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
  }
}

/// Changes the zones of an editor, as long as the callback of
/// [ViewZones.changeZones] runs.
abstract interface class IViewZoneChanges {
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
class ViewZones(
  final IEditorConfiguration _configuration,
  final ViewModel _viewModel,
) extends ViewEventHandler {
  final Map<WhitespaceId, ViewZone> _zones = {};

  /// How many callbacks of [changeZones] run now, and whether the text or its lines
  /// in the view were changed in one of them.
  int _callbackCount = 0;
  bool _hasViewChangedInCallback = false;
  bool _isDisposed = false;

  this {
    _viewModel.addViewEventHandler(this);
    registerDisposable(_viewModel.onDidFollowText.listen(_followText));
  }

  /// Also takes the rooms of its zones out of the layout, which can outlive it. That
  /// is why it has to come before the view model is disposed of.
  @override
  void dispose() {
    _viewModel.removeViewEventHandler(this);
    _isDisposed = true;
    // Otherwise changeZones does it at the end, when the callback has added all.
    if (_callbackCount == 0) {
      _viewModel.changeWhitespace(_removeAll);
    }
    super.dispose();
  }

  void _removeAll(IWhitespaceChangeAccessor accessor) {
    _zones.keys.forEach(accessor.removeWhitespace);
    for (final zone in _zones.values) {
      zone
        .._owner = null
        .._id = null
        .._isHidden = false;
    }
    _zones.clear();
  }

  bool get isEmpty => _zones.isEmpty;

  /// The room of [zone], or null if it is not one of these.
  WhitespaceId? idOf(ViewZone zone) => zone._owner == this ? zone._id : null;

  /// The zone with the room [id], as [ViewZoneTarget] has it.
  ViewZone? operator [](WhitespaceId id) => _zones[id];

  double get _lineHeight => _configuration.options.get(.lineHeight);

  /// Adds, removes and changes zones together, so that all of it is one change for
  /// the view. Returns whether there was any.
  bool changeZones(void Function(IViewZoneChanges change) callback) {
    late bool hasChanged;
    _callbackCount++;
    _viewModel.changeWhitespace((accessor) {
      final changes = _Changes(this, accessor);
      try {
        callback(changes);
      } catch (error, stackTrace) {
        onUnexpectedError(error, stackTrace);
      } finally {
        changes._isValid = false;
        hasChanged = changes._hasChanged;
        _callbackCount--;
        if (_isDisposed && _callbackCount == 0) {
          _removeAll(accessor);
        }
      }
    });
    if (_callbackCount == 0 && _hasViewChangedInCallback) {
      // What the callback said about rooms was still about the lines before.
      _hasViewChangedInCallback = false;
      _placeAgain(_zones.keys);
    }
    return hasChanged;
  }

  @override
  void handleEvents(List<ViewEvent> events) {
    if (_zones.isEmpty) {
      return;
    }
    // Each change of the text comes here too.
    _hasViewChangedInCallback |= _callbackCount > 0;
    if (events.any(_movesZones)) {
      _placeAgain(_zones.keys);
      return;
    }
    // A text that is only shown can part a wrapped line elsewhere.
    final layout = _viewModel.viewLayout;
    _placeAgain({
      for (final event in events)
        if (event case ViewLinesChangedEvent(
          :final fromLineNumber,
          :final count,
        ))
          for (final room in layout.getWhitespacesBehind(fromLineNumber, count))
            room.id,
    });
  }

  /// Changes of the text come from [_followText].
  static bool _movesZones(ViewEvent event) => switch (event) {
    ViewLineMappingChangedEvent() => true,
    ViewConfigurationChangedEvent() => event.hasChanged(.lineHeight),
    _ => false,
  };

  void _followText(ModelContentChangedEvent event) {
    if (event.isEolChange || _zones.isEmpty) {
      return;
    }
    if (event.isFlush) {
      // Nothing is left of the old text. The numbers of the lines stay.
      for (final zone in _zones.values) {
        zone._forgetEnd();
      }
      _placeAgain(_zones.keys);
      return;
    }
    // They go from the end of the text to its start.
    final changes = event.changes;
    final count = changes.length;
    // How many lines come with each change and those after it in the list.
    final newLines = List.filled(count, 0);
    var sum = 0;
    for (var i = count - 1; i >= 0; i--) {
      final ModelContentChange(:range, :lines) = changes[i];
      sum += lines.eolCount - (range.endLineNumber - range.startLineNumber);
      newLines[i] = sum;
    }
    final concerned = <WhitespaceId>[];
    for (final zone in _zones.values) {
      if (zone._lineNumber == 0) {
        continue;
      }
      // A change in the line behind it can show or hide it.
      var isConcerned = zone._isLineHidden;
      for (
        var i = _findFirstUpTo(zone._lineNumber + 1, changes);
        i < count;
        i++
      ) {
        if (changes[i].range.endLineNumber < zone._lineNumber) {
          // This one and all others are above it.
          zone._lineNumber += newLines[i];
          break;
        }
        zone._follow(changes[i]);
        isConcerned = true;
      }
      if (isConcerned) {
        concerned.add(zone._id!);
      }
    }
    _placeAgain(concerned);
  }

  /// The index of the first of [changes] that begins in [lineNumber] or above.
  static int _findFirstUpTo(int lineNumber, List<ModelContentChange> changes) {
    var low = 0;
    var high = changes.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (changes[middle].range.startLineNumber > lineNumber) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  /// Computes the rooms [ids] again.
  void _placeAgain(Iterable<WhitespaceId> ids) {
    if (ids.isEmpty) {
      return;
    }
    final layout = _viewModel.viewLayout;
    _viewModel.changeWhitespace((accessor) {
      for (final id in ids) {
        final room = layout.getWhitespaceById(id);
        final zone = _zones[id];
        if (room == null || zone == null) {
          // A room is only added when a callback ends, and others can have some too.
          continue;
        }
        final (:afterLineNumber, :height) = _placeOf(zone);
        if (afterLineNumber != room.afterLineNumber ||
            height != room.height ||
            zone.ordinal != room.ordinal) {
          accessor.changeOneWhitespace(
            id,
            afterLineNumber: afterLineNumber,
            height: height,
            ordinal: zone.ordinal,
          );
        }
      }
    });
  }

  /// Computes the room of [zone]. Its place is then one that is in the text.
  _Room _placeOf(ViewZone zone) {
    final height = zone._height._toPixels(_lineHeight);
    if (zone._lineNumber == 0) {
      zone._isHidden = false;
      return (afterLineNumber: 0, height: height);
    }
    final model = _viewModel.model;
    final before = model.validatePosition(
      Position(zone._lineNumber, zone._column),
    );
    zone
      .._lineNumber = before.lineNumber
      .._column = before.column;
    // Lines are hidden as a whole, so that it is the line of the text behind the zone
    // that counts.
    final after = before.column == model.getLineMaxColumn(before.lineNumber)
        ? model.validatePosition(before.delta(1))
        : before;
    final converter = _viewModel.coordinatesConverter;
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
) implements IViewZoneChanges {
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
      ordinal: zone.ordinal,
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
        .._column = afterColumn ?? _kUnknownEnd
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
      ordinal: zone.ordinal,
      minWidth: zone._minWidth,
    );
  }
}
