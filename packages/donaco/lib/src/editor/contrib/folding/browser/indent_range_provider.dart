import 'dart:async';
import 'dart:typed_data';

import '../../../../base/common/async.dart';
import '../../../../base/common/cancellation.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../common/core/misc/eol_counter.dart';
import '../../../common/languages/language_configuration.dart';
import '../../../common/languages/language_configuration_registry.dart';
import '../../../common/model.dart';
import '../../../common/model/mirror_text_model.dart';
import '../../../common/model/utils.dart';
import '../../../common/text_model_events.dart';
import 'folding_ranges.dart';
import 'region_provider.dart';

/// Finds the regions of a text by its indentation and by the markers of its language,
/// such as `#region`.
///
/// It remembers what it has read of each line, so that after an edit it reads only the lines
/// that have changed. If they have the same indentation as before, the regions are those
/// that it has found last, the same object.
class IndentRangeProvider(
  final ITextModel _text,
  final ILanguageConfigurationService _languageConfigurations,
  final FoldingLimit _limit,
) extends Disposable implements IRegionProvider {
  _LineIndents? _lines;
  ({FoldingRegions regions, int computed, int limit, bool offSide})? _last;

  /// A large text that it has not read yet is read in parts, while the user has nothing to
  /// wait for. Then it is a future, with null if [token] is cancelled before the end.
  @override
  FutureOr<FoldingRegions?> compute(CancellationToken token) {
    final rules = _languageConfigurations
        .getLanguageConfiguration(_text.languageId)
        .foldingRules;
    var lines = _lines;
    if (lines == null) {
      registerDisposable(
        _text.onDidChangeContent.listen((event) => _lines?.follow(event)),
      );
    }
    if (lines == null || !lines.isFor(rules.markers)) {
      lines = _lines = _LineIndents(_text, rules.markers);
    }
    if (!lines.readSome()) return _readLater(token);
    if (_last
        case (:final regions, :final computed, :final limit, :final offSide)
        when !lines.hasChanged &&
            limit == _limit.limit &&
            offSide == rules.offSide) {
      _limit.report(computed);
      return regions;
    }
    final found = _findRegions(lines, offSide: rules.offSide, limit: _limit);
    final regions = found.finish();
    lines.hasChanged = false;
    _last = (
      regions: regions,
      computed: found.length,
      limit: _limit.limit,
      offSide: rules.offSide,
    );
    _limit.report(found.length);
    return regions;
  }

  Future<FoldingRegions?> _readLater(CancellationToken token) {
    final later = Completer<void>();
    final wait = DisposableStore();
    void goOn() {
      wait.dispose();
      later.complete();
    }

    wait
      ..add(runWhenGlobalIdle((_) => goOn()))
      ..add(token.onCancellationRequested.listen((_) => goOn()));
    return later.future.then(
      (_) => token.isCancellationRequested || _lines == null || _text.isDisposed
          ? null
          : compute(token),
    );
  }

  @override
  void dispose() {
    _lines = null;
    _last = null;
    super.dispose();
  }
}

/// The regions of [text] by its indentation, and by the [markers] if there are any.
///
/// With [offSide] an empty line belongs to the block below it.
FoldingRegions computeRanges(
  ITextModel text, {
  required bool offSide,
  FoldingMarkers? markers,
  FoldingLimit? limit,
}) {
  limit ??= FoldingLimit(() => 5000);
  final found = _findRegions(
    _LineIndents(text, markers),
    offSide: offSide,
    limit: limit,
  );
  final regions = found.finish();
  limit.report(found.length);
  return regions;
}

/// Lines that an open region can begin with, from below.
class _Block(
  /// Or [_kEndMarker].
  var int indent,

  /// The first line of what is below.
  var int endAbove,

  /// The line with the marker.
  var int line,
);

const _kEndMarker = -2;

RegionCollector _findRegions(
  _LineIndents lines, {
  required bool offSide,
  required FoldingLimit limit,
}) {
  final result = RegionCollector(limit, levels: 1000, isReversed: true);
  final end = lines.length + 1;
  // The first one is never taken away.
  final blocks = [_Block(-1, end, end)];
  for (var line = lines.length; line > 0; line--) {
    final read = lines[line];
    var block = blocks.last;
    if (read == _LineIndents.blank) {
      if (offSide) block.endAbove = line;
      continue;
    }
    final indent = read >> 2;
    switch (read & 3) {
      case _LineIndents.startMarker:
        var i = blocks.length - 1;
        while (i > 0 && blocks[i].indent != _kEndMarker) {
          i--;
        }
        // Without an end it is a line as any other.
        if (i > 0) {
          blocks.length = i + 1;
          block = blocks[i];
          result.add(line, block.line, level: indent);
          block
            ..line = line
            ..indent = indent
            ..endAbove = line;
          continue;
        }
      case _LineIndents.endMarker:
        blocks.add(_Block(_kEndMarker, line, line));
        continue;
    }
    if (block.indent > indent) {
      do {
        blocks.removeLast();
        block = blocks.last;
      } while (block.indent > indent);
      final endLine = block.endAbove - 1;
      if (endLine > line) result.add(line, endLine, level: indent);
    }
    if (block.indent == indent) {
      block.endAbove = line;
    } else {
      blocks.add(_Block(indent, line, line));
    }
  }
  return result;
}

/// What is known of each line of a text: its indentation, whether it is blank and whether
/// it has a marker.
///
/// The lines are in one list with a gap where the last edit was. So an edit only moves the
/// lines between it and the one before.
class _LineIndents(final ITextModel _text, final FoldingMarkers? _markers) {
  this {
    _forget();
  }

  static const _unknown = -2;
  static const blank = -1;

  /// All other values have one of these in the last two bits, and the indentation in front
  /// of them.
  static const startMarker = 1;
  static const endMarker = 2;

  late Int32List _values;
  late int _gapStart;
  late int _gapEnd;
  late int _versionId;
  late int _tabSize;

  /// Whether any line is not as it was when this was last set to false.
  bool hasChanged = true;

  int get length => _values.length - (_gapEnd - _gapStart);

  void _forget() {
    _values = Int32List(_text.lineCount)
      ..fillRange(0, _text.lineCount, _unknown);
    _gapStart = _gapEnd = 0;
    _unreadEnd = length;
    hasChanged = true;
    _versionId = _text.versionId;
    _tabSize = _text.options.tabSize;
  }

  /// Whether this can be used for the text as it is now, with [markers].
  bool isFor(FoldingMarkers? markers) =>
      identical(markers, _markers) &&
      // Who asks can have heard of an edit before this did.
      _versionId == _text.versionId &&
      _tabSize == _text.options.tabSize;

  /// All lines behind it are known.
  late int _unreadEnd;

  static const _linesAtOnce = 10000;

  /// Reads the next lines that are not known, and returns whether all are known now.
  bool readSome() {
    var left = _linesAtOnce;
    while (_unreadEnd > 0) {
      if (_values[_indexOf(_unreadEnd)] == _unknown) {
        if (left-- == 0) return false;
        this[_unreadEnd];
      }
      _unreadEnd--;
    }
    return true;
  }

  int _indexOf(int line) =>
      line <= _gapStart ? line - 1 : line - 1 + _gapEnd - _gapStart;

  int operator [](int line) {
    final index = _indexOf(line);
    final value = _values[index];
    return value == _unknown ? _values[index] = _read(line) : value;
  }

  int _read(int line) {
    final content = _text.getLineContent(line);
    final indent = computeIndentLevel(content, _tabSize);
    return indent == -1 ? blank : indent << 2 | _markerIn(content);
  }

  /// Both markers in one, if their flags allow it. The start is the first group.
  late final RegExp? _marker = switch (_markers) {
    FoldingMarkers(:final start, :final end)
        when start.isCaseSensitive == end.isCaseSensitive &&
            start.isMultiLine == end.isMultiLine &&
            start.isUnicode == end.isUnicode &&
            start.isDotAll == end.isDotAll =>
      RegExp(
        '(${start.pattern})|(?:${end.pattern})',
        caseSensitive: start.isCaseSensitive,
        multiLine: start.isMultiLine,
        unicode: start.isUnicode,
        dotAll: start.isDotAll,
      ),
    _ => null,
  };

  int _markerIn(String line) {
    final markers = _markers;
    if (markers == null) return 0;
    if (_marker case final marker?) {
      return switch (marker.firstMatch(line)) {
        null => 0,
        final match when match[1]?.isNotEmpty ?? false => startMarker,
        _ => endMarker,
      };
    }
    if (markers.start.hasMatch(line)) return startMarker;
    return markers.end.hasMatch(line) ? endMarker : 0;
  }

  void follow(ModelContentChangedEvent event) {
    // Each reason stands for one version. If some changes are known already, because
    // somebody has asked before this has heard of them, they do not count twice.
    // Where that does not hold, as for a step back over an edit and other line ends, the text
    // is read anew.
    final isNext = event.versionId - event.detailedReasons.length == _versionId;
    if (event.isFlush || !isNext) {
      _forget();
      return;
    }
    _versionId = event.versionId;
    if (event.isEolChange) return;
    if (event.changes case [ModelContentChange(:final range, :final text)]
        when range.startLineNumber == range.endLineNumber &&
            _versionId == _text.versionId &&
            countEol(text).eolCount == 0) {
      // Most of what a user types leaves the indentation as it is.
      final index = _indexOf(range.startLineNumber);
      if (_values[index] case final old when old != _unknown) {
        final value = _values[index] = _read(range.startLineNumber);
        hasChanged = hasChanged || value != old;
      }
      return;
    }
    for (final ModelContentChange(:range, :text) in event.changes) {
      _replace(
        range.startLineNumber - 1,
        range.endLineNumber - range.startLineNumber + 1,
        countEol(text).eolCount + 1,
      );
    }
    _unreadEnd = length;
    hasChanged = true;
  }

  /// In the place of [removed] lines from [index] on there are [inserted] new ones.
  void _replace(int index, int removed, int inserted) {
    _moveGap(index);
    _gapEnd += removed;
    if (_gapEnd - _gapStart < inserted) _widenGap(inserted);
    _values.fillRange(_gapStart, _gapStart += inserted, _unknown);
  }

  void _moveGap(int index) {
    final size = _gapEnd - _gapStart;
    if (index < _gapStart) {
      _values.setRange(index + size, _gapEnd, _values, index);
    } else {
      _values.setRange(_gapStart, index, _values, _gapEnd);
    }
    _gapStart = index;
    _gapEnd = index + size;
  }

  void _widenGap(int size) {
    final tail = _values.length - _gapEnd;
    final wider = Int32List(_gapStart + size + 64 + length ~/ 8 + tail)
      ..setRange(0, _gapStart, _values);
    final gapEnd = wider.length - tail;
    wider.setRange(gapEnd, wider.length, _values, _gapEnd);
    _values = wider;
    _gapEnd = gapEnd;
  }
}
