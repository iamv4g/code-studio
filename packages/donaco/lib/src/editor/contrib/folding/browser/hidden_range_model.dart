import 'package:collection/collection.dart';

import '../../../../base/common/arrays_find.dart';
import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../common/core/misc/eol_counter.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/text_model_events.dart';
import 'folding_model.dart';

/// The lines that the folded regions of [_model] hide.
class HiddenRangeModel(final FoldingModel _model) extends Disposable {
  this {
    registerDisposable(_model.onDidChange.listen((_) => _update()));
    _update();
  }

  /// In the order of their lines, and apart from each other.
  List<Range> get hiddenRanges => _hiddenRanges;
  List<Range> _hiddenRanges = const [];

  final _onDidChange = Emitter<List<Range>>();

  /// Other lines are to be hidden, or the same ones after an edit that can have moved them.
  Event<List<Range>> get onDidChange => _onDidChange.event;

  /// Whether an edit can have moved the lines since [hiddenRanges] was worked out.
  bool get isOutdated => _isOutdated;
  bool _isOutdated = false;

  void follow(ModelContentChangedEvent event) {
    _isOutdated =
        _isOutdated ||
        _hiddenRanges.isNotEmpty &&
            event.changes.any(
              (change) =>
                  change.range.startLineNumber != change.range.endLineNumber ||
                  countEol(change.text).eolCount > 0,
            );
  }

  void _update() {
    final regions = _model.regions;
    final ranges = <Range>[];
    var last = 0;
    for (var i = 0; i < regions.length; i++) {
      final end = regions.getEndLineNumber(i);
      if (end > last && regions.isCollapsed(i)) {
        ranges.add(Range(regions.getStartLineNumber(i) + 1, 1, end, 1));
        last = end;
      }
    }
    if (_isOutdated ||
        !const ListEquality<Range>().equals(ranges, _hiddenRanges)) {
      _hiddenRanges = ranges;
      _isOutdated = false;
      _onDidChange.fire(ranges);
    }
  }

  bool isHidden(int line) => _findRange(line) != null;

  Range? _findRange(int line) {
    final range = findLastMonotonous(
      _hiddenRanges,
      (range) => range.startLineNumber <= line,
    );
    return range != null && line <= range.endLineNumber ? range : null;
  }

  /// [selections] with the ends that are hidden moved to the end of the line above, or null
  /// if none is hidden.
  List<Selection>? adjustSelections(List<Selection> selections) {
    var hasChanged = false;
    int? lineAbove(int line) {
      final range = _findRange(line);
      if (range == null) return null;
      hasChanged = true;
      return range.startLineNumber - 1;
    }

    final text = _model.text;
    final adjusted = [
      for (var selection in selections)
        () {
          if (lineAbove(selection.startLineNumber) case final line?) {
            selection = selection.setStartPosition(
              line,
              text.getLineMaxColumn(line),
            );
          }
          if (lineAbove(selection.endLineNumber) case final line?) {
            selection = selection.setEndPosition(
              line,
              text.getLineMaxColumn(line),
            );
          }
          return selection;
        }(),
    ];
    return hasChanged ? adjusted : null;
  }

  @override
  void dispose() {
    super.dispose();
    if (_hiddenRanges.isNotEmpty) {
      _hiddenRanges = const [];
      _onDidChange.fire(const []);
    }
    _onDidChange.dispose();
  }
}
