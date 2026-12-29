/// Reads a property list in XML, the form in which TextMate has its grammars: maps,
/// lists, texts, numbers and booleans, as `jsonDecode` gives them.
///
/// Throws a [FormatException] if it is not one. A date is the text that stands
/// there, because no grammar has a use for it.
Object? readPropertyList(String text) => _Reader(text).read();

/// A `dict` or an `array` that has not ended yet.
sealed class _Open {
  Object get value;

  void add(Object value, _Reader reader);
}

class _OpenDict extends _Open {
  @override
  final Map<String, Object?> value = {};

  String? key;

  @override
  void add(Object value, _Reader reader) {
    final key = this.key ?? reader.fail('There is no <key>');
    this.value[key] = value;
    this.key = null;
  }
}

class _OpenArray extends _Open {
  @override
  final List<Object?> value = [];

  @override
  void add(Object value, _Reader reader) => this.value.add(value);
}

class _Reader(final String _text) {
  int _at = 0;
  Object? _result;

  /// What is around the next value. It is a list, so that nothing is too deep.
  final List<_Open> _open = [];

  static final _space = RegExp(r'\s*');

  Never fail(String message) => throw FormatException(message, _text, _at);

  Object? read() {
    // It can begin with the mark for the order of bytes.
    if (_text.startsWith('\ufeff')) _at = 1;
    while (true) {
      _at = _space.matchAsPrefix(_text, _at)!.end;
      if (_at == _text.length) break;
      if (!_text.startsWith('<', _at)) fail('Expected <');
      _readTag();
    }
    if (_open.isNotEmpty) fail('A tag is not closed');
    return _result ?? fail('There is no value');
  }

  void _readTag() {
    if (_text.startsWith('<!--', _at)) {
      _at += 4;
      _until('-->');
      return;
    }
    final start = _at++;
    if (_text.startsWith('?', _at)) {
      _until('?>');
      return;
    }
    var tag = _until('>');
    if (tag.startsWith('!')) return;
    if (tag.startsWith('/')) {
      _close(tag.substring(1).trim(), start);
      return;
    }
    final isEmpty = tag.endsWith('/');
    if (isEmpty) tag = tag.substring(0, tag.length - 1);
    // Only `plist` has attributes.
    final name = tag.trim();
    if (name == 'plist' || name.startsWith(_plistStart)) return;
    switch (name) {
      case 'dict' || 'array':
        final open = name == 'dict' ? _OpenDict() : _OpenArray();
        _add(open.value);
        if (!isEmpty) _open.add(open);
      case 'key':
        final key = _content(isEmpty: isEmpty);
        switch (_open.lastOrNull) {
          case final _OpenDict dict when dict.key == null:
            dict.key = key;
          case _:
            fail('A <key> stands where none can');
        }
      case 'string' || 'data' || 'date':
        _add(_content(isEmpty: isEmpty));
      case 'integer':
        _add(_number(_integer, isEmpty: isEmpty));
      case 'real':
        _add(_number(_real, isEmpty: isEmpty));
      case 'true' || 'false':
        _content(isEmpty: isEmpty);
        _add(name == 'true');
      case _:
        _at = start;
        fail('A property list has no <$name>');
    }
  }

  static final _plistStart = RegExp(r'plist\s');

  void _add(Object value) {
    if (_open.lastOrNull case final open?) {
      open.add(value, this);
    } else {
      _result = value;
    }
  }

  void _close(String name, int start) {
    // As in VS Code only the start counts.
    if (name.startsWith('plist')) return;
    final isRight = switch (_open.lastOrNull) {
      _OpenDict(:final key) => name.startsWith('dict') && key == null,
      _OpenArray() => name.startsWith('array'),
      null => false,
    };
    if (!isRight) {
      _at = start;
      fail('</$name> stands where it cannot');
    }
    _open.removeLast();
  }

  /// All up to [sign], and goes behind it.
  String _until(String sign) {
    final end = _text.indexOf(sign, _at);
    if (end < 0) fail('There is no $sign');
    final result = _text.substring(_at, end);
    _at = end + sign.length;
    return result;
  }

  String _content({required bool isEmpty}) {
    if (isEmpty) return '';
    final result = _until('</');
    // Whatever is closed here, as in VS Code.
    _until('>');
    return result.contains('&') ? _unescaped(result) : result;
  }

  // As in VS Code what stands behind the number does not count.
  static final _integer = RegExp(r'\s*([-+]?[0-9]+)');
  static final _real = RegExp(
    r'\s*([-+]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:[eE][-+]?[0-9]+)?)',
  );

  num _number(RegExp form, {required bool isEmpty}) {
    final text = _content(isEmpty: isEmpty);
    final number = form.matchAsPrefix(text)?[1] ?? fail('This is no number');
    return num.parse(number);
  }

  static final _escape = RegExp(
    '&(?:#([0-9]+)|#x([0-9a-fA-F]+)|(amp|lt|gt|quot|apos));',
  );

  String _unescaped(String text) => text.replaceAllMapped(_escape, (match) {
    if (match[3] case final name?) {
      return switch (name) {
        'amp' => '&',
        'lt' => '<',
        'gt' => '>',
        'quot' => '"',
        _ => "'",
      };
    }
    final code = int.tryParse(
      match[1] ?? match[2]!,
      radix: match[1] == null ? 16 : 10,
    );
    if (code == null || code > 0x10ffff) fail('${match[0]} is no character');
    return .fromCharCode(code);
  });
}
