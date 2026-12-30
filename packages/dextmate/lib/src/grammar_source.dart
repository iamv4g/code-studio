import 'dart:convert';

import 'grammar/grammar_dependencies.dart';
import 'plist.dart';
import 'raw_grammar.dart';

/// What was read for a grammar. It becomes a grammar when a line reaches it, which
/// for most of those that a grammar includes never happens.
abstract interface class IGrammarSource {
  /// The scopes of all grammars that it can include.
  Set<String> get included;

  /// The same one each time. Throws a [FormatException] if it is not valid.
  RawGrammar get grammar;
}

/// The text of a grammar: JSON, or a property list in XML.
class GrammarText(
  String text, {

  /// The scope that it was read for, for the messages of errors.
  final String? _scopeName,
}) implements IGrammarSource {
  /// Without the mark for the order of bytes that a file can begin with.
  String? _text = text.startsWith('\ufeff') ? text.substring(1) : text;
  final _Form _form = .of(text, _scopeName);

  /// This does not read the whole form, which would take several times as long.
  @override
  late final Set<String> included = {
    for (final include in _form.includesOf(_text!))
      if (IncludeReference.parse(include)
          case TopLevelReference(:final scopeName) ||
              TopLevelRepositoryReference(:final scopeName))
        scopeName,
  };

  @override
  late final RawGrammar grammar = () {
    final Object? result;
    try {
      result = _form.decode(_text!);
    } on FormatException catch (error) {
      throw FormatException(
        '${_nameOf(_scopeName)} is not valid: ${error.message}',
        error.source,
        error.offset,
      );
    }
    if (result is! Map<String, Object?>) {
      throw FormatException('${_nameOf(_scopeName)} is not one');
    }
    // They are looked for in the text, which nobody needs any more.
    included;
    _text = null;
    return RawGrammar(result);
  }();
}

String _nameOf(String? scopeName) =>
    scopeName == null ? 'The grammar' : 'The grammar $scopeName';

/// How a grammar is written.
class _Form(final Object? Function(String text) decode, final RegExp _include) {
  static final _json = _Form(
    jsonDecode,
    RegExp(r'"include"\s*:\s*("(?:[^"\\]|\\.)*")'),
  );

  static final _propertyList = _Form(
    readPropertyList,
    RegExp(
      r'<\s*key\s*>include</[^>]*>(?:\s|<!--.*?-->)*'
      r'(<\s*string\s*>(?:[^<]|<(?!/))*</[^>]*>)',
      dotAll: true,
    ),
  );

  /// Upstream goes by the ending of the file, which is not known here.
  static _Form of(String text, String? scopeName) {
    final start = _start.firstMatch(text)?[1];
    return switch (start) {
      '{' => _json,
      '<' => _propertyList,
      _ => throw FormatException(
        '${_nameOf(scopeName)} is neither JSON nor a property list',
      ),
    };
  }

  static final _start = RegExp(r'^\ufeff?\s*([{<])');

  /// What stands behind each `include`. One that is not valid is left out: it is in a
  /// comment, or the whole text is not valid.
  Iterable<String> includesOf(String text) sync* {
    for (final match in _include.allMatches(text)) {
      final String include;
      try {
        include = decode(match[1]!)! as String;
      } on FormatException {
        continue;
      }
      yield include;
    }
  }
}
