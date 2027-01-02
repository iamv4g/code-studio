import 'dart:math';

import 'package:meta/meta.dart';

import '../../../../base/common/char_code.dart';
import '../../../../base/common/js_number.dart';
import '../../../../base/common/strings.dart';
import 'snippet_transform.dart';

enum TokenType {
  dollar,
  colon,
  comma,
  curlyOpen,
  curlyClose,
  backslash,
  forwardSlash,
  pipe,
  integer,
  variableName,
  format,
  plus,
  dash,
  questionMark,
  eof;

  /// Null if it is none of the signs that mean something.
  static TokenType? _ofSign(int unit) => switch (unit) {
    CharCode.dollarSign => dollar,
    CharCode.colon => colon,
    CharCode.comma => comma,
    CharCode.openCurlyBrace => curlyOpen,
    CharCode.closeCurlyBrace => curlyClose,
    CharCode.backslash => backslash,
    CharCode.slash => forwardSlash,
    CharCode.pipe => pipe,
    CharCode.plus => plus,
    CharCode.dash => dash,
    CharCode.questionMark => questionMark,
    _ => null,
  };
}

class const Token(
  final TokenType type, {
  required final int start,
  required final int end,
});

/// Cuts a snippet into what means something there.
class Scanner([var String value = '']) {
  int position = 0;

  /// How many were read, also those that were read again.
  int get readCount => _readCount;
  int _readCount = 0;

  String textOf(Token token) => value.substring(token.start, token.end);

  Token next() {
    _readCount++;
    final start = position;
    if (start >= value.length) {
      return Token(.eof, start: start, end: start);
    }
    final first = value.codeUnitAt(start);
    var type = TokenType._ofSign(first);
    if (type != null) {
      position++;
    } else if (isAsciiDigit(first)) {
      type = .integer;
      _skipWhile(isAsciiDigit);
    } else if (_isVariableCharacter(first)) {
      type = .variableName;
      _skipWhile((unit) => _isVariableCharacter(unit) || isAsciiDigit(unit));
    } else {
      type = .format;
      _skipWhile(
        (unit) =>
            TokenType._ofSign(unit) == null &&
            !isAsciiDigit(unit) &&
            !_isVariableCharacter(unit),
      );
    }
    return Token(type, start: start, end: position);
  }

  void _skipWhile(bool Function(int unit) test) {
    do {
      position++;
    } while (position < value.length && test(value.codeUnitAt(position)));
  }

  static bool _isVariableCharacter(int unit) =>
      unit == CharCode.underline ||
      isLowerAsciiLetter(unit) ||
      isUpperAsciiLetter(unit);
}

/// A part of a snippet.
sealed class Marker() {
  MarkerParent? get parent => _parent;
  MarkerParent? _parent;

  List<Marker> get children => const [];

  /// The last one in the snippet that begins in this.
  Marker get rightMostDescendant =>
      children.isEmpty ? this : children.last.rightMostDescendant;

  /// The snippet that this belongs to.
  TextmateSnippet? get snippet {
    Marker? candidate = this;
    while (candidate != null && candidate is! TextmateSnippet) {
      candidate = candidate.parent;
    }
    return candidate as TextmateSnippet?;
  }

  /// Puts [others] in the place of this one.
  void replaceWith(List<Marker> others) {
    final parent = _parent!;
    final index = parent._children.indexWhere(
      (child) => identical(child, this),
    );
    // A new list: somebody can be going through the old one.
    parent._children = [
      ...parent._children.take(index),
      ...others,
      ...parent._children.skip(index + 1),
    ];
    for (final other in others) {
      other._parent = parent;
    }
    parent.snippet?._placeholders = null;
  }

  /// What it puts into the text.
  String get text {
    final result = StringBuffer();
    _writeTo(result);
    return result.toString();
  }

  void _writeTo(StringBuffer result) {
    for (final child in children) {
      child._writeTo(result);
    }
  }

  /// The length of its own text, without that of its [children].
  int get length => 0;

  /// The text from which a snippet reads this.
  String toTextmateString();

  /// One without a parent.
  Marker clone();

  @override
  String toString() => '$runtimeType(${toTextmateString()})';
}

/// A part that has others in it.
sealed class MarkerParent() extends Marker {
  @override
  List<Marker> get children => _children;
  List<Marker> _children = [];

  void appendChild(Marker child) {
    if ((_children.lastOrNull, child) case (final Text last, final Text text)) {
      (last._more ??= StringBuffer()).write(text.value);
      return;
    }
    _add(child);
  }

  void _add(Marker child) {
    child._parent = this;
    _children.add(child);
    snippet?._placeholders = null;
  }

  T _withClonesOf<T extends MarkerParent>(T result) {
    for (final child in _children) {
      result._children.add(child.clone().._parent = result);
    }
    return result;
  }

  String get _childrenAsTextmateString =>
      _children.map((child) => child.toTextmateString()).join();
}

class Text(var String _value) extends Marker {
  /// Who sets it must not change the number of placeholders with it.
  String get value {
    if (_more case final more?) {
      _value += more.toString();
      _more = null;
    }
    return _value;
  }

  set value(String value) {
    _value = value;
    _more = null;
  }

  /// What was added to [_value], piece by piece.
  StringBuffer? _more;

  static String escape(String value) =>
      value.replaceAllMapped(_special, (match) => '\\${match[0]}');

  static final _special = RegExp(r'[$}\\]');

  @override
  void _writeTo(StringBuffer result) => result.write(value);

  @override
  int get length => value.length;

  @override
  String toTextmateString() => escape(value);

  @override
  Text clone() => Text(value);
}

/// A place where the user types. Those with the same [index] have the same text.
class Placeholder(
  /// The places come in the order of it. Only the last one has 0.
  var int index, {

  /// What becomes of the text when the user leaves it.
  final Transform? transform,
}) extends MarkerParent {
  /// For [List.sort].
  static int compareByIndex(Placeholder a, Placeholder b) => a.index == b.index
      ? 0
      : a.isFinalTabstop
      ? 1
      : b.isFinalTabstop
      ? -1
      : a.index.compareTo(b.index);

  bool get isFinalTabstop => index == 0;

  /// What the user can choose from here.
  Choice? get choice => switch (_children) {
    [final Choice choice] => choice,
    _ => null,
  };

  /// Those that it lies in, from the inside to the outside.
  List<Placeholder> get enclosingPlaceholders {
    final result = <Placeholder>[];
    for (var parent = _parent; parent != null; parent = parent._parent) {
      if (parent is Placeholder) result.add(parent);
    }
    return result;
  }

  @override
  String toTextmateString() {
    final transform = this.transform?.toTextmateString() ?? '';
    if (_children.isEmpty) {
      return transform.isEmpty ? '\$$index' : '\${$index$transform}';
    }
    return choice == null
        ? '\${$index:$_childrenAsTextmateString$transform}'
        : '\${$index|$_childrenAsTextmateString|$transform}';
  }

  @override
  Placeholder clone() =>
      _withClonesOf(Placeholder(index, transform: transform));
}

/// Texts of which the user chooses one. The first is there until then.
class Choice(final List<String> options) extends Marker {
  @override
  void _writeTo(StringBuffer result) => result.write(options.firstOrNull ?? '');

  @override
  int get length => options.firstOrNull?.length ?? 0;

  @override
  String toTextmateString() => [
    for (final option in options)
      option.replaceAllMapped(_special, (match) => '\\${match[0]}'),
  ].join(',');

  static final _special = RegExp(r'[|,\\]');

  @override
  Choice clone() => Choice(options);
}

/// A name that stands for a text of the editor or of the system.
class Variable(final String name, {final Transform? transform})
    extends MarkerParent {
  /// The white space with which the line begins on which this stands, as far as the
  /// snippet has it. [TextmateSnippet.resolveVariables] finds it out.
  String get indentation => _indentation;
  String _indentation = '';

  /// Whether the line begins before the snippet, where the text was already.
  bool get isOnFirstLine => _isOnFirstLine;
  bool _isOnFirstLine = true;

  /// Takes the text that [resolver] has for it. If it has none, what the snippet gives
  /// instead stays, and the result is false.
  bool resolve(IVariableResolver resolver, [TransformRunner? runner]) {
    var value = resolver.resolve(this);
    if (transform case final transform?) {
      value = (runner ?? TransformRunner()).run(transform, value ?? '');
    }
    if (value == null) return false;
    _children = [Text(value).._parent = this];
    snippet?._placeholders = null;
    return true;
  }

  @override
  String toTextmateString() {
    final transform = this.transform?.toTextmateString() ?? '';
    return _children.isEmpty
        ? '\${$name$transform}'
        : '\${$name:$_childrenAsTextmateString$transform}';
  }

  @override
  Variable clone() => _withClonesOf(Variable(name, transform: transform));
}

/// Knows the texts of some variables.
abstract interface class IVariableResolver {
  /// Null if it does not know [variable], or if there is nothing. The next one is asked
  /// then.
  String? resolve(Variable variable);
}

/// A snippet: text with places where the user types and with variables.
class TextmateSnippet() extends MarkerParent {
  /// In the order of the text.
  List<Placeholder> get placeholders {
    if (_placeholders case final result?) return result;
    final result = <Placeholder>[];
    walk((marker) {
      if (marker is Placeholder) result.add(marker);
      return true;
    });
    return _placeholders = .unmodifiable(result);
  }

  List<Placeholder>? _placeholders;

  /// Adds the parts of [other] to the end, each as it is.
  void addPartsOf(TextmateSnippet other) => other._children.forEach(_add);

  /// Where [marker] begins in the text, or -1 if it is not in this snippet.
  int offsetOf(Marker marker) {
    var offset = 0;
    var isFound = false;
    walk((candidate) {
      isFound = identical(candidate, marker);
      if (!isFound) offset += candidate.length;
      return !isFound;
    });
    return isFound ? offset : -1;
  }

  /// Where each placeholder begins and ends in the text.
  List<({Placeholder placeholder, int start, int end})> get placeholderPlaces {
    final result = <({Placeholder placeholder, int start, int end})>[];
    var offset = 0;
    void visit(List<Marker> markers) {
      for (final marker in markers) {
        offset += marker.length;
        final start = offset;
        final index = result.length;
        if (marker is Placeholder) {
          result.add((placeholder: marker, start: start, end: start));
        }
        visit(marker.children);
        if (marker is Placeholder) {
          result[index] = (placeholder: marker, start: start, end: offset);
        }
      }
    }

    visit(_children);
    return result;
  }

  /// A snippet can name a large selection thousands of times.
  static const _maxResolvedLength = 1 << 24;

  /// Gives the variables the text that [resolver] has for them, with [lineEnding] at the
  /// end of its lines.
  void resolveVariables(
    IVariableResolver resolver, {
    TransformRunner? runner,
    String? lineEnding,
  }) {
    final theRunner = runner ?? TransformRunner();
    final line = _LineStart();
    var length = 0;
    walk((marker) {
      if (marker is Variable && length <= _maxResolvedLength) {
        marker
          .._indentation = line.indentation
          .._isOnFirstLine = line.isFirst;
        if (marker.resolve(resolver, theRunner)) {
          final text = marker._children.single as Text;
          length += text.length;
          if (lineEnding != null) {
            text.value = splitLines(text.value).join(lineEnding);
          }
        }
      }
      if (marker.length > 0) line.add(marker);
      return true;
    });
  }

  /// Goes through all parts in the order of the text, each one before its children, until
  /// [visitor] returns false. Its children are those that it has after the visit.
  void walk(bool Function(Marker marker) visitor) {
    final lists = [_children];
    final indices = [0];
    while (lists.isNotEmpty) {
      final index = indices.last++;
      if (index == lists.last.length) {
        lists.removeLast();
        indices.removeLast();
        continue;
      }
      final marker = lists.last[index];
      if (!visitor(marker)) return;
      if (marker.children.isNotEmpty) {
        lists.add(marker.children);
        indices.add(0);
      }
    }
  }

  @override
  String toTextmateString() => _childrenAsTextmateString;

  @override
  TextmateSnippet clone() => _withClonesOf(TextmateSnippet());
}

/// How the last line of a text begins that comes piece by piece.
class _LineStart() {
  String indentation = '';
  bool isFirst = true;
  bool _isInIndentation = true;

  /// Adds what [marker] has itself.
  void add(Marker marker) {
    final text = marker is Text ? marker.value : marker.text;
    final lineEnd = max(text.lastIndexOf('\n'), text.lastIndexOf('\r'));
    if (lineEnd >= 0) {
      indentation = '';
      isFirst = false;
      _isInIndentation = true;
    }
    if (!_isInIndentation) return;
    final more = getLeadingWhitespace(text, lineEnd + 1);
    indentation += more;
    _isInIndentation = lineEnd + 1 + more.length == text.length;
  }
}

/// Reads snippets.
///
/// A snippet comes from outside, such as from a language server. What it cannot read is
/// text, and nothing in it takes long: the limits below are far from what anybody writes.
class SnippetParser() {
  static String escape(String value) => Text.escape(value);

  /// The text of the snippet [value] without its placeholders and variables.
  static String asInsertText(String value) => SnippetParser().parse(value).text;

  /// Whether the clipboard has to be read for [template].
  static bool guessNeedsClipboard(String template) =>
      _clipboard.hasMatch(template);

  static final _clipboard = RegExp(r'\$\{?CLIPBOARD');

  /// What lies in as many others is text.
  static const _maxNesting = 100;

  /// With more tokens read again than this for each character, `/` begins no transform
  /// anymore.
  static const _maxReadsPerCharacter = 5;

  /// What placeholders with the same number may take over from each other in all.
  static const _maxClones = 100000;
  static const _maxClonedLength = 1 << 24;

  Scanner _scanner = Scanner();
  Token _token = const Token(.eof, start: 0, end: 0);
  int _nesting = 0;

  /// Where the last `}` of the snippet is, without which nothing has an end.
  late int _lastCurlyClose;

  /// How many tokens the last snippet took, also those that were read again.
  @visibleForTesting
  int get readCount => _scanner.readCount;

  /// Reads the snippet [value].
  ///
  /// With [enforceFinalTabstop] it gets the last place to go to at its end if it has none,
  /// with [insertFinalTabstop] only when it has another one.
  TextmateSnippet parse(
    String value, {
    bool insertFinalTabstop = false,
    bool enforceFinalTabstop = false,
  }) {
    final snippet = TextmateSnippet();
    parseFragment(value, snippet);
    ensureFinalTabstop(
      snippet,
      enforce: enforceFinalTabstop,
      insert: insertFinalTabstop,
    );
    return snippet;
  }

  /// Adds the snippet [value] to the end of [snippet], and returns what was added.
  ///
  /// The first placeholder with a number that has a text gives it to all others with this
  /// number, also to those that were there before.
  List<Marker> parseFragment(String value, TextmateSnippet snippet) {
    final added = TextmateSnippet();
    _scanner = Scanner(value);
    _token = _scanner.next();
    _lastCurlyClose = value.lastIndexOf('}');
    while (_parse(added)) {}

    final offset = snippet._children.length;
    added._children.forEach(snippet._add);
    fillIn(snippet);
    return snippet._children.sublist(offset);
  }

  /// Gives the placeholders without a text that of the first one with the same number.
  void fillIn(TextmateSnippet snippet) {
    final texts = <int, List<Marker>?>{};
    final empty =
        <({Placeholder placeholder, MarkerParent parent, int index})>[];
    void visit(MarkerParent parent) {
      for (final (index, marker) in parent._children.indexed) {
        if (marker is Placeholder) {
          if (marker.isFinalTabstop) {
            texts[0] = null;
          } else if (marker._children.isNotEmpty &&
              !texts.containsKey(marker.index)) {
            // Without what is filled in later.
            texts[marker.index] = [...marker._children];
          } else {
            empty.add((placeholder: marker, parent: parent, index: index));
          }
        }
        if (marker is MarkerParent) visit(marker);
      }
    }

    visit(snippet);

    var clones = 0;
    var clonedLength = 0;
    bool hasRoomFor(Marker marker) {
      clones++;
      clonedLength += marker.length;
      return clones <= _maxClones &&
          clonedLength <= _maxClonedLength &&
          marker.children.every(hasRoomFor);
    }

    // The numbers whose text is being filled in, which may need itself.
    final open = <int>{};
    void fill(Placeholder placeholder, MarkerParent parent, int index) {
      final children = texts[placeholder.index];
      if (children == null || open.length > _maxNesting) return;
      final filled = Placeholder(
        placeholder.index,
        transform: placeholder.transform,
      );
      for (final child in children) {
        if (!hasRoomFor(child)) return;
        final copy = child.clone();
        filled._add(copy);
        if (copy is Placeholder &&
            texts.containsKey(copy.index) &&
            open.add(copy.index)) {
          fill(copy, filled, filled._children.length - 1);
          open.remove(copy.index);
        }
      }
      parent._children[index] = filled.._parent = parent;
    }

    for (final (:placeholder, :parent, :index) in empty) {
      fill(placeholder, parent, index);
    }
    snippet._placeholders = null;
  }

  /// Adds the last place to go to at the end of [snippet] if it has none. With [insert]
  /// only when it has another one.
  void ensureFinalTabstop(
    TextmateSnippet snippet, {
    required bool enforce,
    required bool insert,
  }) {
    final placeholders = snippet.placeholders;
    if ((enforce || insert && placeholders.isNotEmpty) &&
        !placeholders.any((placeholder) => placeholder.isFinalTabstop)) {
      snippet.appendChild(Placeholder(0));
    }
  }

  // region Tokens

  /// Goes on and returns the text of the token if it is a [type].
  String? _accept(TokenType type) => _token.type == type ? _take() : null;

  /// Goes on and returns the text of the token. Null at the end.
  String? _take() {
    if (_token.type == .eof) return null;
    final text = _scanner.textOf(_token);
    _token = _scanner.next();
    return text;
  }

  /// Returns false, for a function that has found nothing.
  bool _backTo(Token token) {
    _scanner.position = token.end;
    _token = token;
    return false;
  }

  /// The text up to the next [type], without the signs that take its meaning away. Null if
  /// there is none.
  String? _until(TokenType type) {
    if (_hasReadTooMuch) return null;
    final start = _token.start;
    while (_token.type != type) {
      if (_token.type == .eof) return null;
      if (_token.type == .backslash) {
        final next = _scanner.next();
        if (!const [
          TokenType.dollar,
          TokenType.curlyClose,
          TokenType.backslash,
        ].contains(next.type)) {
          return null;
        }
      }
      _token = _scanner.next();
    }
    final text = _scanner.value.substring(start, _token.start);
    _token = _scanner.next();
    return text.replaceAllMapped(_escaped, (match) => match[1]!);
  }

  static final _escaped = RegExp(r'\\([$}\\])');

  bool get _hasReadTooMuch =>
      _scanner.readCount >
      _maxReadsPerCharacter * (_scanner.value.length + 200);

  // endregion

  /// Reads the next part into [parent]. False at the end.
  bool _parse(MarkerParent parent) =>
      _parseEscaped(parent) ||
      _parseTabstopOrVariableName(parent) ||
      _parseComplexPlaceholder(parent) ||
      _parseComplexVariable(parent) ||
      _parseAnything(parent);

  /// `\$`, `\\`, `\}`: only text.
  bool _parseEscaped(MarkerParent parent) {
    final backslash = _accept(.backslash);
    if (backslash == null) return false;
    parent.appendChild(
      Text(
        _accept(.dollar) ??
            _accept(.curlyClose) ??
            _accept(.backslash) ??
            backslash,
      ),
    );
    return true;
  }

  /// `$foo`, `$1`
  bool _parseTabstopOrVariableName(MarkerParent parent) {
    final token = _token;
    if (_accept(.dollar) != null) {
      if (_accept(.variableName) case final name?) {
        parent.appendChild(Variable(name));
        return true;
      }
      if (_accept(.integer) case final index?) {
        parent.appendChild(Placeholder(_indexOf(index)));
        return true;
      }
    }
    return _backTo(token);
  }

  static int _indexOf(String digits) =>
      min(int.tryParse(digits) ?? kMaxSafeInteger, kMaxSafeInteger);

  /// `${1:<children>}`, `${1|<options>|}`, `${1/<transform>}`, `${1}`
  bool _parseComplexPlaceholder(MarkerParent parent) {
    final token = _token;
    if (_accept(.dollar) == null || _accept(.curlyOpen) == null) {
      return _backTo(token);
    }
    final digits = _accept(.integer);
    if (digits == null) return _backTo(token);
    final index = _indexOf(digits);

    if (_nesting < _maxNesting && _accept(.colon) != null) {
      _parseChildren(parent, Placeholder(index), '\${$digits:');
      return true;
    }
    if (index > 0 && _accept(.pipe) != null) {
      final options = _parseOptions();
      if (options == null) return _backTo(token);
      parent.appendChild(Placeholder(index)..appendChild(Choice(options)));
      return true;
    }
    if (_accept(.forwardSlash) != null) {
      final transform = _parseTransform();
      if (transform == null) return _backTo(token);
      parent.appendChild(Placeholder(index, transform: transform));
      return true;
    }
    if (_accept(.curlyClose) != null) {
      parent.appendChild(Placeholder(index));
      return true;
    }
    return _backTo(token);
  }

  /// Reads what is in [child] up to its `}`. If there is none, [start] and what is in it
  /// belong to [parent].
  void _parseChildren(MarkerParent parent, MarkerParent child, String start) {
    _nesting++;
    while (true) {
      if (_accept(.curlyClose) != null) {
        parent.appendChild(child);
        break;
      }
      if (!_parse(child)) {
        parent.appendChild(Text(start));
        child._children.forEach(parent.appendChild);
        break;
      }
    }
    _nesting--;
  }

  /// `one,two,three|}`
  List<String>? _parseOptions() {
    final options = <String>[];
    do {
      final option = _parseOption();
      if (option == null) return null;
      options.add(option);
    } while (_accept(.comma) != null);
    return _accept(.pipe) != null && _accept(.curlyClose) != null
        ? options
        : null;
  }

  /// Null if there is none, or if the snippet ends in it.
  String? _parseOption() {
    final result = StringBuffer();
    while (_token.type != .comma && _token.type != .pipe) {
      final text = _take();
      if (text == null) return null;
      result.write(
        text == r'\'
            ? _accept(.comma) ?? _accept(.pipe) ?? _accept(.backslash) ?? text
            : text,
      );
    }
    return result.isEmpty ? null : result.toString();
  }

  /// `${foo:<children>}`, `${foo/<transform>}`, `${foo}`
  bool _parseComplexVariable(MarkerParent parent) {
    final token = _token;
    if (_accept(.dollar) == null || _accept(.curlyOpen) == null) {
      return _backTo(token);
    }
    final name = _accept(.variableName);
    if (name == null) return _backTo(token);

    if (_nesting < _maxNesting && _accept(.colon) != null) {
      _parseChildren(parent, Variable(name), '\${$name:');
      return true;
    }
    if (_accept(.forwardSlash) != null) {
      final transform = _parseTransform();
      if (transform == null) return _backTo(token);
      parent.appendChild(Variable(name, transform: transform));
      return true;
    }
    if (_accept(.curlyClose) != null) {
      parent.appendChild(Variable(name));
      return true;
    }
    return _backTo(token);
  }

  /// `<expression>/<format>/<flags>}`
  Transform? _parseTransform() {
    if (_hasReadTooMuch || _token.start > _lastCurlyClose) return null;
    final pattern = StringBuffer();
    while (_accept(.forwardSlash) == null) {
      final text = _take();
      if (text == null) return null;
      pattern.write(text == r'\' ? _accept(.forwardSlash) ?? text : text);
    }

    final parts = <TransformPart>[];
    final text = StringBuffer();
    void endText() {
      if (text.isNotEmpty) parts.add(TransformText(text.toString()));
      text.clear();
    }

    while (_accept(.forwardSlash) == null) {
      if (_parseFormatString() case final part?) {
        endText();
        parts.add(part);
        continue;
      }
      final next = _take();
      if (next == null) return null;
      text.write(
        next == r'\'
            ? _accept(.backslash) ?? _accept(.forwardSlash) ?? next
            : next,
      );
    }
    endText();

    final flags = StringBuffer();
    while (_accept(.curlyClose) == null) {
      final next = _take();
      if (next == null) return null;
      flags.write(next);
      // No more can be valid together, and the rest of a long snippet can follow.
      if (flags.length > 7) return null;
    }
    return .of(pattern.toString(), parts, flags: flags.toString());
  }

  /// `$1`, `${1}`, `${1:/upcase}`, `${1:+<if>}`, `${1:-<else>}`, `${1:?<if>:<else>}`,
  /// `${1:<else>}`
  FormatString? _parseFormatString() {
    final token = _token;
    final result = _readFormatString();
    if (result == null) _backTo(token);
    return result;
  }

  FormatString? _readFormatString() {
    if (_accept(.dollar) == null) return null;
    final isComplex = _accept(.curlyOpen) != null;
    final digits = _accept(.integer);
    if (digits == null) return null;
    final index = _indexOf(digits);
    if (!isComplex || _accept(.curlyClose) != null) return FormatString(index);
    if (_accept(.colon) == null) return null;

    if (_accept(.forwardSlash) != null) {
      final name = _accept(.variableName);
      return name == null || _accept(.curlyClose) == null
          ? null
          : FormatString(index, shorthandName: name);
    }
    if (_accept(.plus) != null) {
      final text = _until(.curlyClose);
      return text == null || text.isEmpty
          ? null
          : FormatString(index, ifValue: text);
    }
    String? ifValue;
    if (_accept(.questionMark) != null) {
      ifValue = _until(.colon);
      if (ifValue == null || ifValue.isEmpty) return null;
    } else {
      _accept(.dash);
    }
    final elseValue = _until(.curlyClose);
    return elseValue == null || elseValue.isEmpty
        ? null
        : FormatString(index, ifValue: ifValue, elseValue: elseValue);
  }

  bool _parseAnything(MarkerParent parent) {
    final text = _take();
    if (text == null) return false;
    parent.appendChild(Text(text));
    return true;
  }
}
