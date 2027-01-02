import 'dart:math' as math;

import '../../../../base/common/async.dart';
import '../../../../base/common/cancellation.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../common/model.dart';
import '../../../common/text_model_events.dart';
import 'words_in_line.dart';

/// The words of a text, as [definition] finds them. They are read when somebody asks, and
/// after a change only the lines around it are read again.
///
/// Each block of lines has its words, and each word counts the blocks that have it. So one
/// that is no longer in the text goes with the last block.
class TextWords(
  final ITextModel _text,
  final Pattern definition, {

  /// With more words than these nothing more is read.
  final int _limit = 10000,
}) extends Disposable {
  /// A change reads so many lines again, and with fewer each word is kept more often.
  static const _linesOfBlock = 256;

  /// From the first line on. What comes after the last block has not been read.
  final List<_Block> _blocks = [];
  final Map<String, _Word> _words = {};
  int _version = _text.versionId;

  /// Whether somebody has asked after a change of which this has not heard yet. Its event
  /// can have earlier changes in it, which count already.
  bool _isAhead = false;
  final WordFinder _finder = WordFinder(definition);

  this {
    registerDisposable(_text.onDidChangeContent.listen(_onDidChange));
  }

  /// Those that are read, each once.
  Iterable<String> get words => _words.keys;

  /// Reads what is missing, until there are enough words or the text ends. It is false if
  /// that was stopped by [token] or by the end of the text itself.
  Future<bool> read(
    TimeSlices slices, {
    CancellationToken token = .none,
  }) async {
    anew:
    while (true) {
      // Who asks can be a listener that hears of a change before this does.
      if (_text.versionId != _version) {
        _forget();
        _version = _text.versionId;
        _isAhead = true;
      }
      final version = _version;
      var line = 1;
      for (var i = 0; ; i++) {
        if (i == _blocks.length) {
          final rest = _text.lineCount - line + 1;
          if (rest == 0 || _words.length > _limit) return true;
          _blocks.add(_Block(math.min(rest, _linesOfBlock), isNew: true));
        }
        final block = _blocks[i];
        if (block.words == null && (!block.isNew || _words.length <= _limit)) {
          for (final _ in _read(block, line)) {
            if (!slices.isOver) continue;
            await slices.rest();
            if (token.isCancellationRequested || _text.isDisposed) return false;
            if (_text.versionId != version) continue anew;
          }
        }
        line += block.lineCount;
      }
    }
  }

  /// Reads the lines of [block], which begins at [firstLine], and can stop after some
  /// steps: a line can be very long, and can have more words than are wanted.
  Iterable<void> _read(_Block block, int firstLine) sync* {
    final found = <String>{};
    var steps = 0;
    for (var i = 0; i < block.lineCount && found.length <= _limit; i++) {
      final line = _text.getLineContent(firstLine + i);
      final words = _finder.wordsIn(line);
      while (found.length <= _limit && words.moveNext()) {
        if (words.word.isNotEmpty) found.add(words.word);
        if (++steps % 512 == 0) yield null;
      }
    }
    // Another one who asks can have read it meanwhile.
    block.words ??= [
      for (final word in found) (_words[word] ??= _Word(word))..blocks += 1,
    ];
    yield null;
  }

  void _onDidChange(ModelContentChangedEvent event) {
    if (event.versionId <= _version) {
      if (event.versionId == _version) _isAhead = false;
      return;
    }
    _version = event.versionId;
    if (event.isFlush || _isAhead) {
      _isAhead = false;
      return _forget();
    }
    if (event.isEolChange) return;
    // They are fewer than 1000: the text makes one of more.
    for (final change in event.changes) {
      _replace(
        change.range.startLineNumber,
        change.range.endLineNumber,
        change.lines.eolCount + 1,
      );
    }
  }

  /// The lines from [start] to [end] are [count] others now.
  void _replace(int start, int end, int count) {
    var (from, firstLine) = (0, 1);
    while (from < _blocks.length &&
        firstLine + _blocks[from].lineCount <= start) {
      firstLine += _blocks[from++].lineCount;
    }
    if (from == _blocks.length) return;

    var (to, nextLine) = (from, firstLine);
    while (to < _blocks.length && nextLine <= end) {
      nextLine += _blocks[to].lineCount;
      _release(_blocks[to++]);
    }
    final lineCount =
        math.max(nextLine, end + 1) - firstLine - (end - start + 1) + count;
    _blocks.replaceRange(from, to, [
      if (lineCount <= 2 * _linesOfBlock)
        _Block(lineCount)
      else
        for (var rest = lineCount; rest > 0; rest -= _linesOfBlock)
          _Block(math.min(rest, _linesOfBlock), isNew: true),
    ]);
  }

  void _release(_Block block) {
    for (final word in block.words ?? const <_Word>[]) {
      if (--word.blocks == 0) _words.remove(word.text);
    }
  }

  void _forget() {
    _blocks.clear();
    _words.clear();
  }
}

/// Some lines that follow each other.
class _Block(
  final int lineCount, {

  /// Whether it is read only if there are too few words without it. One that was read
  /// before a change is read again: the user may have typed a word there.
  final bool isNew = false,
}) {
  /// Each once. Null if they have not been read since the last change.
  List<_Word>? words;
}

class _Word(final String text) {
  /// How many have it.
  int blocks = 0;
}
