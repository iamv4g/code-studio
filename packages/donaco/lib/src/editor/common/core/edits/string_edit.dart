import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../../base/common/strings.dart';
import '../ranges/offset_range.dart';
import '../text/abstract_text.dart';
import 'edit.dart';

/// A set of replacements to a string, which may carry more than their text.
abstract class BaseStringEdit<
  T extends BaseStringReplacement<T>,
  E extends BaseStringEdit<T, E>
>(super.replacements) extends BaseEdit<T, E> {
  /// Returns null for no edits.
  static E? composeOrNull<
    T extends BaseStringReplacement<T>,
    E extends BaseStringEdit<T, E>
  >(List<E> edits) => edits.isEmpty
      ? null
      : edits.reduce((result, edit) => result.compose(edit));

  /// ```txt
  /// r = e1.trySwap(e2)
  /// e1.compose(e2) == r.e1.compose(r.e2)
  /// ```
  ({StringEdit e1, StringEdit e2})? trySwap(
    BaseStringEdit<BaseStringReplacement<dynamic>, dynamic> e2,
  ) {
    // TODO make this more efficient
    final e1Inv = inverseOnSlice((start, endEx) => ' ' * (endEx - start));

    final newE1 = e2.tryRebase(e1Inv);
    if (newE1 == null) {
      return null;
    }
    final newE2 = tryRebase(newE1);
    if (newE2 == null) {
      return null;
    }

    return (e1: newE1, e2: newE2);
  }

  String apply(String base) {
    final resultText = StringBuffer();
    var pos = 0;
    for (final edit in replacements) {
      resultText
        ..write(OffsetRange(pos, edit.replaceRange.start).substring(base))
        ..write(edit.newText);
      pos = edit.replaceRange.endExclusive;
    }
    resultText.write(base.substring(math.min(pos, base.length)));
    return resultText.toString();
  }

  /// Creates an edit that reverts this edit.
  StringEdit inverseOnSlice(
    String Function(int start, int endEx) getOriginalSlice,
  ) {
    final edits = <StringReplacement>[];
    var offset = 0;
    for (final e in replacements) {
      edits.add(
        StringReplacement(
          OffsetRange.ofStartAndLength(
            e.replaceRange.start + offset,
            e.newLength,
          ),
          getOriginalSlice(e.replaceRange.start, e.replaceRange.endExclusive),
        ),
      );
      offset += e.lengthDelta;
    }
    return StringEdit(edits);
  }

  /// Creates an edit that reverts this edit.
  StringEdit inverse(String original) => inverseOnSlice(
    (start, endEx) => OffsetRange(start, endEx).substring(original),
  );

  /// Changes this edit so that it applies after [base], without the
  /// replacements that are in conflict with it.
  StringEdit rebaseSkipConflicting(StringEdit base) =>
      _tryRebase(base, noOverlap: false)!;

  /// Changes this edit so that it applies after [base], or returns null if
  /// they are in conflict.
  StringEdit? tryRebase(StringEdit base) => _tryRebase(base, noOverlap: true);

  StringEdit? _tryRebase(StringEdit base, {required bool noOverlap}) {
    final newEdits = <StringReplacement>[];

    var baseIdx = 0;
    var ourIdx = 0;
    var offset = 0;

    while (ourIdx < replacements.length) {
      // take the edit that starts first
      final baseEdit = base.replacements.elementAtOrNull(baseIdx);
      final ourEdit = replacements[ourIdx];

      if (baseEdit == null) {
        // no more edits from base
        newEdits.add(ourEdit._withOffset(offset));
        ourIdx++;
      } else if (ourEdit.replaceRange.intersects(baseEdit.replaceRange) ||
          _areConcurrentInserts(ourEdit.replaceRange, baseEdit.replaceRange) ||
          _isInsertStrictlyInsideRange(
            ourEdit.replaceRange,
            baseEdit.replaceRange,
          ) ||
          _isInsertStrictlyInsideRange(
            baseEdit.replaceRange,
            ourEdit.replaceRange,
          )) {
        ourIdx++; // Don't take our edit, as it is conflicting -> skip
        if (noOverlap) {
          return null;
        }
      } else if (ourEdit.replaceRange.start < baseEdit.replaceRange.start ||
          (ourEdit.replaceRange.isEmpty &&
              ourEdit.replaceRange.start == baseEdit.replaceRange.start)) {
        // Our edit starts first, or is an insert at the start of base's range
        newEdits.add(ourEdit._withOffset(offset));
        ourIdx++;
      } else {
        baseIdx++;
        offset += baseEdit.lengthDelta;
      }
    }

    return StringEdit(newEdits);
  }

  /// Warning: Be careful when changing this, as it is used for serialization!
  List<Map<String, Object?>> toJson() => [
    for (final e in replacements) e.toJson(),
  ];

  bool isNeutralOn(String text) =>
      replacements.every((e) => e.isNeutralOn(text));

  StringEdit removeCommonSuffixPrefix(String originalText) => StringEdit([
    for (final e in replacements)
      if (e.removeCommonSuffixPrefix(originalText) case final edit
          when !edit.isEmpty)
        edit,
  ]);

  /// Writes the line breaks of the new texts as [eol], `\r\n` or `\n`.
  StringEdit normalizeEol(String eol) =>
      StringEdit([for (final edit in replacements) edit.normalizeEol(eol)]);

  /// If `e1.apply(source) == e2.apply(source)`, then
  /// `e1.normalizeOnSource(source) == e2.normalizeOnSource(source)`.
  StringEdit normalizeOnSource(String source) {
    final result = apply(source);

    final edit = StringReplacement(OffsetRange.ofLength(source.length), result);
    final e = edit.removeCommonSuffixAndPrefix(source);
    if (e.isEmpty) {
      return StringEdit.empty;
    }
    return e.toEdit();
  }

  E removeCommonSuffixAndPrefix(String source) => createNew([
    for (final e in replacements) e.removeCommonSuffixAndPrefix(source),
  ]).normalize();

  StringText applyOnText(StringText docContents) =>
      StringText(apply(docContents.value));

  AnnotatedStringEdit<D> mapData<D extends IEditData<D>>(
    D Function(T replacement) f,
  ) => AnnotatedStringEdit([
    for (final e in replacements)
      AnnotatedStringReplacement(e.replaceRange, e.newText, f(e)),
  ]);
}

abstract class const BaseStringReplacement<T extends BaseStringReplacement<T>>(
  super.replaceRange,
  final String newText,
) extends BaseReplacement<T> {
  @override
  int get newLength => newText.length;

  @override
  String toString() => '$replaceRange -> ${jsonEncode(newText)}';

  /// Applies this replacement to [str].
  String replace(String str) =>
      str.substring(0, math.min(replaceRange.start, str.length)) +
      newText +
      str.substring(math.min(replaceRange.endExclusive, str.length));

  /// Checks if the edit would produce no changes when applied to the given
  /// text.
  bool isNeutralOn(String text) => newText == replaceRange.substring(text);

  StringReplacement _withOffset(int offset) =>
      StringReplacement(replaceRange.delta(offset), newText);

  /// Takes away what the old and the new text have in common at the start,
  /// and then what is left of it at the end.
  StringReplacement removeCommonSuffixPrefix(String originalText) {
    final oldText = replaceRange.substring(originalText);

    final prefixLen = commonPrefixLength(oldText, newText);
    final suffixLen = math.min(
      math.min(oldText.length, newText.length) - prefixLen,
      commonSuffixLength(oldText, newText),
    );

    return StringReplacement(
      OffsetRange(
        replaceRange.start + prefixLen,
        replaceRange.endExclusive - suffixLen,
      ),
      newText.substring(prefixLen, newText.length - suffixLen),
    );
  }

  /// Writes the line breaks of the new text as [eol], `\r\n` or `\n`.
  StringReplacement normalizeEol(String eol) =>
      StringReplacement(replaceRange, newText.replaceAll(_eolRegExp, eol));

  static final RegExp _eolRegExp = RegExp(r'\r\n|\n');

  /// Takes away what the old and the new text have in common at the end, and
  /// then what is left of it at the start.
  T removeCommonSuffixAndPrefix(String source) =>
      removeCommonSuffix(source).removeCommonPrefix(source);

  T removeCommonPrefix(String source) {
    final oldText = replaceRange.substring(source);

    final prefixLen = commonPrefixLength(oldText, newText);
    if (prefixLen == 0) {
      return this as T;
    }

    return slice(
      replaceRange.deltaStart(prefixLen),
      OffsetRange(prefixLen, newText.length),
    );
  }

  T removeCommonSuffix(String source) {
    final oldText = replaceRange.substring(source);

    final suffixLen = commonSuffixLength(oldText, newText);
    if (suffixLen == 0) {
      return this as T;
    }
    return slice(
      replaceRange.deltaEnd(-suffixLen),
      OffsetRange(0, newText.length - suffixLen),
    );
  }

  StringEdit toEdit() => StringEdit([StringReplacement(replaceRange, newText)]);

  /// Warning: Be careful when changing this, as it is used for serialization!
  Map<String, Object?> toJson() => {
    'txt': newText,
    'pos': replaceRange.start,
    'len': replaceRange.length,
  };
}

/// Represents a set of replacements to a string.
/// All these replacements are applied at once.
class StringEdit(super.replacements)
    extends BaseStringEdit<StringReplacement, StringEdit> {
  /// Parses an edit from its string representation.
  /// E.g. [[2, 12) -> "fgh", [14, 20) -> "qrst", [22, 22) -> "de\n"]
  factory parse(String toStringValue) => StringEdit([
    for (final match in _replacementRegExp.allMatches(toStringValue))
      StringReplacement(
        OffsetRange(int.parse(match[1]!), int.parse(match[2]!)),
        match[3]!
            .replaceAll(r'\n', '\n')
            .replaceAll(r'\r', '\r')
            .replaceAll(r'\\', r'\'),
      ),
  ]);

  static final RegExp _replacementRegExp = RegExp(
    r'\[(\d+),\s*(\d+)\)\s*->\s*"([^"]*)"',
  );

  static final StringEdit empty = StringEdit(const []);

  new single(StringReplacement replacement) : this([replacement]);

  new replace(OffsetRange range, String replacement)
    : this([StringReplacement(range, replacement)]);

  new insert(int offset, String replacement)
    : this([StringReplacement.insert(offset, replacement)]);

  new delete(OffsetRange range) : this([StringReplacement.delete(range)]);

  new fromJson(List<Object?> data)
    : this([
        for (final e in data)
          StringReplacement.fromJson(e! as Map<String, Object?>),
      ]);

  static StringEdit composeAll(List<StringEdit> edits) =>
      BaseStringEdit.composeOrNull<StringReplacement, StringEdit>(edits) ??
      empty;

  /// The replacements are applied in order!
  /// Equals `StringEdit.composeAll(replacements.map((r) => r.toEdit()))`, but
  /// is much more performant.
  factory composeSequentialReplacements(
    Iterable<StringReplacement> replacements,
  ) {
    var edit = empty;
    var curEditReplacements = <StringReplacement>[]; // These are reverse sorted

    for (final r in replacements) {
      final last = curEditReplacements.lastOrNull;
      if (last == null || r.replaceRange.isBefore(last.replaceRange)) {
        // Detect subsequences of reverse sorted replacements
        curEditReplacements.add(r);
      } else {
        // Once the subsequence is broken, compose the current replacements and
        // look for a new subsequence.
        edit = edit.compose(StringEdit([...curEditReplacements.reversed]));
        curEditReplacements = [r];
      }
    }

    return edit.compose(StringEdit([...curEditReplacements.reversed]));
  }

  /// Joins the texts of touching replacements at once, because each `+` copies
  /// the text on the VM.
  @override
  StringEdit normalize() {
    final result = <StringReplacement>[];
    OffsetRange? range;
    var text = StringBuffer();
    void add() {
      if (range case final range?) {
        result.add(StringReplacement(range, text.toString()));
      }
    }

    for (final r in replacements) {
      if (r.isEmpty) {
        continue;
      }
      if (range != null && range.endExclusive == r.replaceRange.start) {
        range = range.joinRightTouching(r.replaceRange);
        text.write(r.newText);
      } else {
        add();
        range = r.replaceRange;
        text = StringBuffer(r.newText);
      }
    }
    add();
    return StringEdit(result);
  }

  @override
  StringEdit createNew(List<StringReplacement> replacements) =>
      StringEdit(replacements);
}

class const StringReplacement(super.replaceRange, super.newText)
    extends BaseStringReplacement<StringReplacement> {
  new insert(int offset, String text) : this(OffsetRange.emptyAt(offset), text);

  new delete(OffsetRange range) : this(range, '');

  new fromJson(Map<String, Object?> data)
    : this(
        OffsetRange.ofStartAndLength(data['pos']! as int, data['len']! as int),
        data['txt']! as String,
      );

  @override
  bool operator ==(Object other) =>
      other is StringReplacement &&
      replaceRange == other.replaceRange &&
      newText == other.newText;

  @override
  int get hashCode => Object.hash(replaceRange, newText);

  @override
  StringReplacement tryJoinTouching(StringReplacement other) =>
      StringReplacement(
        replaceRange.joinRightTouching(other.replaceRange),
        newText + other.newText,
      );

  @override
  StringReplacement slice(
    OffsetRange newReplaceRange, [
    OffsetRange? rangeInReplacement,
  ]) => StringReplacement(
    newReplaceRange,
    rangeInReplacement?.substring(newText) ?? newText,
  );
}

/// Moves [sortedRanges] along with [edit]. The first range that a replacement
/// touches takes in the new text.
List<OffsetRange> applyEditsToRanges(
  List<OffsetRange> sortedRanges,
  StringEdit edit,
) {
  final queue = Queue<OffsetRange>.of(sortedRanges);

  // treat edits as deletion of the replace range and then as insertion that
  // extends the first range
  final result = <OffsetRange>[];

  var offset = 0;

  for (final e in edit.replacements) {
    // ranges before the current edit
    while (queue.isNotEmpty &&
        queue.first.endExclusive < e.replaceRange.start) {
      result.add(queue.removeFirst().delta(offset));
    }

    final intersecting = <OffsetRange>[];
    while (queue.isNotEmpty &&
        queue.first.intersectsOrTouches(e.replaceRange)) {
      intersecting.add(queue.removeFirst());
    }

    for (var i = intersecting.length - 1; i >= 0; i--) {
      var r = intersecting[i];

      final overlap = r.intersect(e.replaceRange)!.length;
      r = r.deltaEnd(-overlap + (i == 0 ? e.newLength : 0));

      final rangeAheadOfReplaceRange = r.start - e.replaceRange.start;
      if (rangeAheadOfReplaceRange > 0) {
        r = r.delta(-rangeAheadOfReplaceRange);
      }

      if (i != 0) {
        r = r.delta(e.newLength);
      }

      // We already took our offset into account.
      // Because we add r back to the queue (which then adds offset again),
      // we have to remove it here.
      r = r.delta(-e.lengthDelta);

      queue.addFirst(r);
    }

    offset += e.lengthDelta;
  }

  for (final r in queue) {
    result.add(r.delta(offset));
  }

  return result;
}

/// Represents data associated to a single edit, which survives certain edit
/// operations.
abstract interface class IEditData<T> {
  /// The data of two joined edits, or null if they may not be joined.
  T? join(T other);
}

@immutable
class const VoidEditData() implements IEditData<VoidEditData> {
  @override
  VoidEditData join(VoidEditData other) => this;
}

/// Represents a set of replacements to a string.
/// All these replacements are applied at once.
class AnnotatedStringEdit<T extends IEditData<T>>(super.replacements)
    extends
        BaseStringEdit<AnnotatedStringReplacement<T>, AnnotatedStringEdit<T>> {
  new empty() : this(const []);

  new single(AnnotatedStringReplacement<T> replacement) : this([replacement]);

  new replace(OffsetRange range, String replacement, T data)
    : this([AnnotatedStringReplacement(range, replacement, data)]);

  new insert(int offset, String replacement, T data)
    : this([AnnotatedStringReplacement.insert(offset, replacement, data)]);

  new delete(OffsetRange range, T data)
    : this([AnnotatedStringReplacement.delete(range, data)]);

  static AnnotatedStringEdit<T> composeAll<T extends IEditData<T>>(
    List<AnnotatedStringEdit<T>> edits,
  ) =>
      BaseStringEdit.composeOrNull<
        AnnotatedStringReplacement<T>,
        AnnotatedStringEdit<T>
      >(edits) ??
      AnnotatedStringEdit.empty();

  @override
  AnnotatedStringEdit<T> createNew(
    List<AnnotatedStringReplacement<T>> replacements,
  ) => AnnotatedStringEdit(replacements);

  /// The replacements for which [filter] returns true, or all, without their
  /// data.
  StringEdit toStringEdit([
    bool Function(AnnotatedStringReplacement<T> replacement)? filter,
  ]) => StringEdit([
    for (final r in replacements)
      if (filter == null || filter(r))
        StringReplacement(r.replaceRange, r.newText),
  ]);
}

class const AnnotatedStringReplacement<T extends IEditData<T>>(
  super.replaceRange,
  super.newText,
  final T data,
) extends BaseStringReplacement<AnnotatedStringReplacement<T>> {
  new insert(int offset, String text, T data)
    : this(OffsetRange.emptyAt(offset), text, data);

  new delete(OffsetRange range, T data) : this(range, '', data);

  @override
  bool operator ==(Object other) =>
      other is AnnotatedStringReplacement<T> &&
      replaceRange == other.replaceRange &&
      newText == other.newText &&
      data == other.data;

  @override
  int get hashCode => Object.hash(replaceRange, newText, data);

  @override
  AnnotatedStringReplacement<T>? tryJoinTouching(
    AnnotatedStringReplacement<T> other,
  ) {
    final joined = data.join(other.data);
    if (joined == null) {
      return null;
    }
    return AnnotatedStringReplacement(
      replaceRange.joinRightTouching(other.replaceRange),
      newText + other.newText,
      joined,
    );
  }

  @override
  AnnotatedStringReplacement<T> slice(
    OffsetRange newReplaceRange, [
    OffsetRange? rangeInReplacement,
  ]) => AnnotatedStringReplacement(
    newReplaceRange,
    rangeInReplacement?.substring(newText) ?? newText,
    data,
  );
}

/// Returns true if both ranges are empty (inserts) at the exact same position.
/// In this case, although they don't "intersect" in the traditional sense,
/// they conflict because the order of insertion matters.
bool _areConcurrentInserts(OffsetRange r1, OffsetRange r2) =>
    r1.isEmpty && r2.isEmpty && r1.start == r2.start;

/// Returns true if [insert] is an empty range (insert) strictly inside [range].
/// For example, insert at position 5 is inside [3, 7) but not inside [5, 7) or
/// [3, 5).
bool _isInsertStrictlyInsideRange(OffsetRange insert, OffsetRange range) =>
    insert.isEmpty &&
    range.start < insert.start &&
    insert.start < range.endExclusive;
