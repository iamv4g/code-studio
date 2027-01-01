import 'dart:async';

import 'package:collection/collection.dart';

import '../../../../base/common/cancellation.dart';
import '../../../../base/common/errors.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';
import 'folding_ranges.dart';
import 'region_provider.dart';

/// Finds the regions of a text with the [_providers] of its language, the best one first.
///
/// What a provider says counts for the text that it was asked about: cancel the token of
/// [compute] when the text changes.
class SyntaxRangeProvider(
  final ITextModel _text,
  final List<IFoldingRangeProvider> _providers,
  final FoldingLimit _limit, {

  /// Asked when no provider has an answer. This object disposes of it.
  final IRegionProvider? _fallback,

  /// Called when the regions have to be asked for again, without a change of the text.
  required void Function() onDidChange,
}) extends Disposable implements IRegionProvider {
  this {
    if (_fallback case final fallback?) registerDisposable(fallback);
    for (final provider in _providers) {
      registerDisposable(provider.onDidChange.listen((_) => onDidChange()));
    }
  }

  @override
  FutureOr<FoldingRegions?> compute(CancellationToken token) {
    final answers = [for (final provider in _providers) _ask(provider, token)];
    final pending = answers.whereType<Future<Object?>>();
    return pending.isEmpty
        ? _join(answers.cast(), token)
        : Future.wait([for (final answer in answers) Future.value(answer)])
              .then((answers) => _join(answers, token));
  }

  /// An error is reported, and the others can still have an answer.
  FutureOr<List<FoldingRange>?> _ask(
    IFoldingRangeProvider provider,
    CancellationToken token,
  ) {
    List<FoldingRange>? report(Object error, StackTrace stackTrace) {
      onUnexpectedExternalError(error, stackTrace);
      return null;
    }

    try {
      final answer = provider.provideFoldingRanges(_text, token);
      return answer is Future<List<FoldingRange>?>
          ? answer.then((ranges) => ranges, onError: report)
          : answer;
    } catch (error, stackTrace) {
      return report(error, stackTrace);
    }
  }

  FutureOr<FoldingRegions?> _join(
    List<List<FoldingRange>?> answers,
    CancellationToken token,
  ) {
    if (token.isCancellationRequested || _text.isDisposed) return null;
    if (answers.every((ranges) => ranges == null)) {
      return _fallback?.compute(token);
    }
    final lineCount = _text.lineCount;
    final ranges = [
      for (final answer in answers)
        for (final range in answer ?? const <FoldingRange>[])
          if (range.start > 0 && range.end > range.start)
            if (range.end <= lineCount) range,
    ];
    int compare(FoldingRange a, FoldingRange b) => a.start.compareTo(b.start);
    // Of those with the same first line the one of the better provider stays in front.
    if (!ranges.isSorted(compare)) mergeSort(ranges, compare: compare);
    return _collect(ranges);
  }

  /// Takes the first of those [ranges] that begin at the same line. They are sorted.
  FoldingRegions _collect(List<FoldingRange> ranges) {
    final collector = RegionCollector(_limit, levels: 30);
    final around = <FoldingRange>[];
    for (final range in ranges) {
      final FoldingRange(:start, :end, :kind) = range;
      if (around.lastOrNull case final last?) {
        if (start == last.start) continue;
        if (start <= last.end && last.end < end) {
          // It begins inside of the last one and ends behind it. Nothing is inside of it.
          collector.add(start, end, level: around.length - 1, kind: kind);
          continue;
        }
        while (around.isNotEmpty && around.last.end < start) {
          around.removeLast();
        }
      }
      collector.add(start, end, level: around.length, kind: kind);
      around.add(range);
    }
    final regions = collector.finish();
    _limit.report(collector.length);
    return regions;
  }
}
