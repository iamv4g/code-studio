import 'dart:math' as math;
import 'dart:typed_data';

import '../core/range.dart';
import '../model.dart';

/// The lanes of the glyph margin that each line needs.
class GlyphMarginLanesModel(int maxLine) implements IGlyphMarginLanesModel {
  /// A set of lanes for each line, one bit for each of [GlyphMarginLane].
  Uint8List _lanes = Uint8List(maxLine + 1);

  /// The first and the last line of each range in [_lanes], in turn, so that
  /// [reset] need not go through all lines. It also empties this list, which
  /// would grow without an end otherwise.
  final List<int> _filled = [];

  /// The lanes that every line has.
  int _persistent = 0;

  @override
  int get requiredLanes => _requiredLanes;
  int _requiredLanes = 1; // always render at least one lane

  /// The lanes of each set, in their order. A line without any has the middle
  /// one.
  static const List<List<GlyphMarginLane>> _lanesOfSet = [
    [.center],
    [.left],
    [.center],
    [.left, .center],
    [.right],
    [.left, .right],
    [.center, .right],
    [.left, .center, .right],
  ];

  @override
  void reset(int maxLine) {
    if (_lanes.length <= maxLine) {
      _lanes = Uint8List(maxLine + 1);
    } else {
      for (var i = 0; i < _filled.length; i += 2) {
        _lanes.fillRange(_filled[i], _filled[i + 1] + 1, 0);
      }
    }
    _filled.clear();
    _requiredLanes = 1;
  }

  @override
  void push(GlyphMarginLane lane, Range range, {bool persist = false}) {
    final bit = 1 << lane.index;
    if (persist) {
      _persistent |= bit;
    }
    _requiredLanes = math.max(_requiredLanes, _lanesOfSet[_persistent].length);
    final last = math.min(range.endLineNumber, _lanes.length - 1);
    if (range.startLineNumber > last) {
      return;
    }
    _filled
      ..add(range.startLineNumber)
      ..add(last);
    for (var line = range.startLineNumber; line <= last; line++) {
      _lanes[line] |= bit;
      _requiredLanes = math.max(_requiredLanes, getLanesAtLine(line).length);
    }
  }

  @override
  List<GlyphMarginLane> getLanesAtLine(int lineNumber) =>
      _lanesOfSet[_persistent |
          (lineNumber < _lanes.length ? _lanes[lineNumber] : 0)];
}
