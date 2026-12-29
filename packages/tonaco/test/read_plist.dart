/// Reads a property list in XML, the form in which TextMate itself has its
/// grammars. Only for the grammars of the tests: it takes [text] to be right.
Map<String, Object?> readPlist(String text) {
  final tags = _tag.allMatches(text.replaceAll(_comment, '')).iterator;

  // What the next tag begins, or _kEnd where it closes what is around it.
  Object? next() {
    while (tags.moveNext()) {
      final [close, name, empty, content] = tags.current.groups([1, 2, 3, 4]);
      final isEmpty = empty != '';
      if (close != '') {
        if (name == 'dict' || name == 'array') return _kEnd;
        continue;
      }
      switch (name) {
        case 'dict':
          final result = <String, Object?>{};
          if (isEmpty) return result;
          for (var key = next(); key != _kEnd; key = next()) {
            result[key! as String] = next();
          }
          return result;
        case 'array':
          return [
            if (!isEmpty)
              for (var item = next(); item != _kEnd; item = next()) item,
          ];
        case 'key' || 'string':
          return isEmpty ? '' : _unescaped(content!);
        case 'integer':
          return int.parse(content!);
        case 'true' || 'false':
          return name == 'true';
      }
    }
    throw FormatException('There is no value', text);
  }

  return next()! as Map<String, Object?>;
}

const _kEnd = #end;

final _comment = RegExp('<!--.*?-->', dotAll: true);

final _tag = RegExp(r'<(/?)(\w+)\s*(/?)>([^<]*)');

const _kEntities = {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'"};

String _unescaped(String text) => text.replaceAllMapped(
  RegExp(r'&(?:#x([0-9a-fA-F]+)|#(\d+)|(\w+));'),
  (match) => switch (match.groups([1, 2, 3])) {
    [final hex?, _, _] => .fromCharCode(int.parse(hex, radix: 16)),
    [_, final number?, _] => .fromCharCode(int.parse(number)),
    [_, _, final name] => _kEntities[name]!,
    _ => throw StateError(''),
  },
);
