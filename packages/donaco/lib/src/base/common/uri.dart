import 'dart:convert';

import 'package:meta/meta.dart';

import 'char_code.dart';
import 'path.dart';
import 'platform.dart';

final _schemePattern = RegExp(r'^\w[\w\d+.-]*$');
final _illegalInScheme = RegExp(r'[^\w\d+.-]', unicode: true);

final _regexp = RegExp(
  r'^(([^:/?#]+?):)?(\/\/([^/?#]*))?([^?#]*)(\?([^#]*))?(#(.*))?',
);

/// Uniform Resource Identifier (URI) http://tools.ietf.org/html/rfc3986.
/// This class is a simple parser which creates the basic component parts
/// (http://tools.ietf.org/html/rfc3986#section-3) with minimal validation
/// and encoding.
///
/// ```txt
///       foo://example.com:8042/over/there?name=ferret#nose
///       \_/   \______________/\_________/ \_________/ \__/
///        |           |            |            |        |
///     scheme     authority       path        query   fragment
///        |   _____________________|__
///       / \ /                        \
///       urn:example:animal:ferret:nose
/// ```
///
/// Unlike [Uri] it keeps its components decoded and does not normalize them.
/// Two are equal if [toString] gives the same.
@immutable
class ResourceUri._(
  /// scheme is the 'http' part of
  /// 'http://www.example.com/some/path?query#fragment'.
  /// The part before the first colon.
  final String scheme,

  /// authority is the 'www.example.com' part of
  /// 'http://www.example.com/some/path?query#fragment'.
  /// The part between the first double slashes and the next slash.
  final String authority,

  /// path is the '/some/path' part of
  /// 'http://www.example.com/some/path?query#fragment'.
  final String path,

  /// query is the 'query' part of
  /// 'http://www.example.com/some/path?query#fragment'.
  final String query,

  /// fragment is the 'fragment' part of
  /// 'http://www.example.com/some/path?query#fragment'.
  final String fragment,
) {
  /// Creates new URI from uri components.
  ///
  /// Unless [strict] is `true` the scheme is defaults to be `file`. Throws a
  /// [FormatException] if the components do not fit together.
  factory({
    required String scheme,
    String authority = '',
    String path = '',
    String query = '',
    String fragment = '',
    bool strict = false,
  }) {
    // for a while we allowed uris *without* schemes and this is the migration
    // for them, e.g. an uri without scheme and without strict-mode warns and
    // falls back to the file-scheme. that should cause the least carnage and
    // still be a clear warning
    if (scheme.isEmpty && !strict) {
      scheme = 'file';
    }
    return ResourceUri._(
      scheme,
      authority,
      _referenceResolution(scheme, path),
      query,
      fragment,
    ).._validate();
  }

  /// Creates a new URI from a string, e.g. `http://www.example.com/some/path`,
  /// `file:///usr/home`, or `scheme:with/path`.
  ///
  /// The [value] is a string which represents an URI, see [toString]. Throws a
  /// [FormatException] if it cannot be one.
  factory parse(String value, {bool strict = false}) {
    // Every part is optional, so that there always is a match.
    final match = _regexp.firstMatch(value)!;
    return ResourceUri(
      scheme: match[2] ?? '',
      authority: _percentDecode(match[4] ?? ''),
      path: _percentDecode(match[5] ?? ''),
      query: _percentDecode(match[7] ?? ''),
      fragment: _percentDecode(match[9] ?? ''),
      strict: strict,
    );
  }

  /// Creates a new URI from a file system path, e.g. `c:\my\files`,
  /// `/usr/home`, or `\\server\share\some\path`.
  ///
  /// The *difference* between [ResourceUri.parse] and [ResourceUri.file] is
  /// that the latter treats the argument as path, not as stringified-uri. E.g.
  /// `ResourceUri.file(path)` is **not the same as**
  /// `ResourceUri.parse('file://$path')` because the path might contain
  /// characters that are interpreted (# and ?). See the following sample:
  ///
  /// ```dart
  /// final good = ResourceUri.file('/coding/c#/project1');
  /// good.scheme == 'file';
  /// good.path == '/coding/c#/project1';
  /// good.fragment == '';
  /// final bad = ResourceUri.parse('file:///coding/c#/project1');
  /// bad.scheme == 'file';
  /// bad.path == '/coding/c'; // path is now broken
  /// bad.fragment == '/project1';
  /// ```
  factory file(String path) {
    var authority = '';

    // normalize to fwd-slashes on windows,
    // on other systems bwd-slashes are valid
    // filename character, eg /f\oo/ba\r.txt
    if (isWindows) {
      path = path.replaceAll(r'\', '/');
    }

    // check for authority as used in UNC shares
    // or use the path as given
    if (path.startsWith('//')) {
      final idx = path.indexOf('/', 2);
      if (idx == -1) {
        authority = path.substring(2);
        path = '/';
      } else {
        authority = path.substring(2, idx);
        path = path.substring(idx);
      }
    }

    return ResourceUri(scheme: 'file', authority: authority, path: path);
  }

  /// Creates a URI from the result of [toJson], without any validation.
  ///
  /// Use [ResourceUri.new] for "untrusted" uri components such as command
  /// arguments or data from storage.
  factory fromJson(Map<String, Object?> json) => ResourceUri._(
    json['scheme'] as String? ?? '',
    json['authority'] as String? ?? '',
    json['path'] as String? ?? '',
    json['query'] as String? ?? '',
    json['fragment'] as String? ?? '',
  );

  // implements a bit of https://tools.ietf.org/html/rfc3986#section-5
  static String _referenceResolution(String scheme, String path) =>
      // the slash-character is our 'default base' as we don't
      // support constructing URIs relative to other URIs. This
      // also means that we alter and potentially break paths.
      // see https://tools.ietf.org/html/rfc3986#section-5.1.4
      switch (scheme) {
        'https' || 'http' || 'file' when !path.startsWith('/') => '/$path',
        _ => path,
      };

  void _validate() {
    // scheme, must be set
    if (scheme.isEmpty) {
      throw FormatException(
        '[UriError]: Scheme is missing: {scheme: "", authority: "$authority", '
        'path: "$path", query: "$query", fragment: "$fragment"}',
      );
    }

    // scheme, https://tools.ietf.org/html/rfc3986#section-3.1
    // ALPHA *( ALPHA / DIGIT / "+" / "-" / "." )
    if (!_schemePattern.hasMatch(scheme)) {
      final matches = _illegalInScheme.allMatches(scheme);
      final detail = matches.isEmpty
          ? ''
          : " Found '${matches.first[0]}' at index ${matches.first.start} "
                '(${matches.length} total)';
      throw FormatException(
        '[UriError]: Scheme contains illegal characters.$detail '
        '(len:${scheme.length})',
      );
    }

    // path, http://tools.ietf.org/html/rfc3986#section-3.3
    // If a URI contains an authority component, then the path component
    // must either be empty or begin with a slash ("/") character.  If a URI
    // does not contain an authority component, then the path cannot begin
    // with two slash characters ("//").
    if (authority.isNotEmpty) {
      if (path.isNotEmpty && !path.startsWith('/')) {
        throw const FormatException(
          '[UriError]: If a URI contains an authority component, then the path '
          'component must either be empty or begin with a slash ("/") '
          'character',
        );
      }
    } else if (path.startsWith('//')) {
      throw const FormatException(
        '[UriError]: If a URI does not contain an authority component, then '
        'the path cannot begin with two slash characters ("//")',
      );
    }
  }

  // ---- filesystem path -----------------------

  /// Returns a string representing the corresponding file system path of this
  /// URI. Will handle UNC paths, normalizes windows drive letters to
  /// lower-case, and uses the platform specific path separator.
  ///
  /// * Will *not* validate the path for invalid characters and semantics.
  /// * Will *not* look at the scheme of this URI.
  /// * The result shall *not* be used for display purposes but for accessing a
  ///   file on disk.
  ///
  /// The *difference* to [path] is the use of the platform specific separator
  /// and the handling of UNC paths. See the below sample of a file-uri with an
  /// authority (UNC path).
  ///
  /// ```dart
  /// final u = ResourceUri.parse('file://server/c$/folder/file.txt');
  /// u.authority == 'server';
  /// u.path == r'/c$/folder/file.txt';
  /// u.fsPath == r'\\server\c$\folder\file.txt';
  /// ```
  ///
  /// Using [path] to read a file (using fs-apis) would not be enough because
  /// parts of the path, namely the server name, would be missing. Therefore
  /// [fsPath] exists - it's sugar to ease working with URIs that represent
  /// files on disk (`file` scheme).
  String get fsPath => toFsPath();

  /// Compute [fsPath], with the drive letter as it is if
  /// [keepDriveLetterCasing] is set.
  String toFsPath({bool keepDriveLetterCasing = false}) {
    final String value;
    if (authority.isNotEmpty && path.length > 1 && scheme == 'file') {
      // unc path: file://shares/c$/far/boo
      value = '//$authority$path';
    } else if (path.length > 2 &&
        // Most paths have none, and the pattern takes long on the VM.
        path.codeUnitAt(2) == CharCode.colon &&
        path.startsWith(_driveLetterPath)) {
      value = keepDriveLetterCasing
          ? path.substring(1)
          // windows drive letter: file:///c:/far/boo
          : path[1].toLowerCase() + path.substring(2);
    } else {
      // other path
      value = path;
    }
    return isWindows ? value.replaceAll('/', r'\') : value;
  }

  static final _driveLetterPath = RegExp('/[A-Za-z]:');

  // ---- modify to new -------------------------

  /// Returns a URI with other components, or this one if nothing changes. An
  /// empty string removes a component.
  ResourceUri copyWith({
    String? scheme,
    String? authority,
    String? path,
    String? query,
    String? fragment,
  }) {
    scheme ??= this.scheme;
    authority ??= this.authority;
    path ??= this.path;
    query ??= this.query;
    fragment ??= this.fragment;

    if (scheme == this.scheme &&
        authority == this.authority &&
        path == this.path &&
        query == this.query &&
        fragment == this.fragment) {
      return this;
    }

    return ResourceUri(
      scheme: scheme,
      authority: authority,
      path: path,
      query: query,
      fragment: fragment,
    );
  }

  /// Join a URI path with path fragments and normalizes the resulting path.
  ResourceUri joinPath(List<String> pathFragments) {
    if (path.isEmpty) {
      throw StateError(
        '[UriError]: cannot call joinPath on URI without path: $this',
      );
    }
    final newPath = isWindows && scheme == 'file'
        ? ResourceUri.file(
            PathStyle.win32.join([
              toFsPath(keepDriveLetterCasing: true),
              ...pathFragments,
            ]),
          ).path
        : PathStyle.posix.join([path, ...pathFragments]);
    return copyWith(path: newPath);
  }

  // ---- printing/externalize ---------------------------

  late final String _formatted = _format(_encodeUriComponentFast);

  /// Creates a string representation for this URI. It's guaranteed that calling
  /// [ResourceUri.parse] with the result of this function creates an URI which
  /// is equal to this URI.
  ///
  /// * The result shall *not* be used for display purposes but for
  ///   externalization or transport.
  /// * The result will be encoded using the percentage encoding and encoding
  ///   happens mostly ignore the scheme-specific encoding rules.
  ///
  /// With [skipEncoding] only `#` and `?` are encoded, and not in the fragment.
  @override
  String toString({bool skipEncoding = false}) =>
      // we don't cache the second one
      skipEncoding ? _format(_encodeUriComponentMinimal) : _formatted;

  /// Create the external version of a uri
  String _format(_Encoder encoder) {
    final res = StringBuffer();
    if (scheme.isNotEmpty) {
      res.write('$scheme:');
    }
    if (authority.isNotEmpty || scheme == 'file') {
      res.write('//');
    }
    if (authority.isNotEmpty) {
      var authority = this.authority;
      final at = authority.indexOf('@');
      if (at != -1) {
        // <user>@<auth>
        final userinfo = authority.substring(0, at);
        authority = authority.substring(at + 1);
        final colon = userinfo.indexOf(':');
        if (colon == -1) {
          res.write(encoder(userinfo));
        } else {
          // <user>:<pass>@<auth>
          res.write(encoder(userinfo.substring(0, colon)));
          res.write(':');
          res.write(encoder(userinfo.substring(colon + 1)));
        }
        res.write('@');
      }
      authority = authority.toLowerCase();
      final colon = authority.lastIndexOf(':');
      if (colon == -1) {
        res.write(encoder(authority, isAuthority: true));
      } else {
        // <auth>:<port>
        res.write(encoder(authority.substring(0, colon), isAuthority: true));
        res.write(authority.substring(colon));
      }
    }
    if (path.isNotEmpty) {
      var path = this.path;
      // HTTP paths are case-sensitive, even when their first segment resembles
      // a drive letter.
      final lowerScheme = scheme.toLowerCase();
      if (lowerScheme != 'http' && lowerScheme != 'https') {
        path = path.replaceFirstMapped(
          _upperCaseDriveLetter,
          (match) => match[0]!.toLowerCase(),
        );
      }
      // encode the rest of the path
      res.write(encoder(path, isPath: true));
    }
    if (query.isNotEmpty) {
      res.write('?');
      res.write(encoder(query));
    }
    if (fragment.isNotEmpty) {
      res.write('#');
      res.write(
        identical(encoder, _encodeUriComponentMinimal)
            ? fragment
            : encoder(fragment),
      );
    }
    return '$res';
  }

  static final _upperCaseDriveLetter = RegExp('^/?[A-Z]:');

  /// The components that are not empty, for [ResourceUri.fromJson].
  Map<String, Object?> toJson() => {
    r'$mid': _kMarshalledId,
    if (path.isNotEmpty) 'path': path,
    if (scheme.isNotEmpty) 'scheme': scheme,
    if (authority.isNotEmpty) 'authority': authority,
    if (query.isNotEmpty) 'query': query,
    if (fragment.isNotEmpty) 'fragment': fragment,
  };

  /// Compares [toString], as upstream's `ResourceMap` and `isEqual` do. So the
  /// case of a drive letter and of the authority does not matter.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ResourceUri && _formatted == other._formatted;

  @override
  int get hashCode => _formatted.hashCode;
}

/// `MarshalledId.Uri` of `marshallingIds.ts`.
const _kMarshalledId = 1;

typedef _Encoder = String Function(
  String uriComponent, {
  bool isPath,
  bool isAuthority,
});

// reserved characters: https://tools.ietf.org/html/rfc3986#section-2.2
const _kEncodeTable = {
  CharCode.colon: '%3A', // gen-delims
  CharCode.slash: '%2F',
  CharCode.questionMark: '%3F',
  CharCode.hash: '%23',
  CharCode.openSquareBracket: '%5B',
  CharCode.closeSquareBracket: '%5D',
  CharCode.atSign: '%40',

  CharCode.exclamationMark: '%21', // sub-delims
  CharCode.dollarSign: '%24',
  CharCode.ampersand: '%26',
  CharCode.singleQuote: '%27',
  CharCode.openParen: '%28',
  CharCode.closeParen: '%29',
  CharCode.asterisk: '%2A',
  CharCode.plus: '%2B',
  CharCode.comma: '%2C',
  CharCode.semicolon: '%3B',
  CharCode.equals: '%3D',

  CharCode.space: '%20',
};

/// Matches any character that [_encodeUriComponentFast] changes in a path
final _pathCharsToEncode = RegExp(r'[^\w.~/-]');

String _encodeUriComponentFast(
  String uriComponent, {
  bool isPath = false,
  bool isAuthority = false,
}) {
  if (isPath && !_pathCharsToEncode.hasMatch(uriComponent)) {
    return uriComponent;
  }

  StringBuffer? res;
  var nativeEncodePos = -1;

  for (var pos = 0; pos < uriComponent.length; pos++) {
    final code = uriComponent.codeUnitAt(pos);

    // unreserved characters: https://tools.ietf.org/html/rfc3986#section-2.3
    if ((code >= CharCode.lowerA && code <= CharCode.lowerZ) ||
        (code >= CharCode.upperA && code <= CharCode.upperZ) ||
        (code >= CharCode.digit0 && code <= CharCode.digit9) ||
        code == CharCode.dash ||
        code == CharCode.period ||
        code == CharCode.underline ||
        code == CharCode.tilde ||
        (isPath && code == CharCode.slash) ||
        (isAuthority && code == CharCode.openSquareBracket) ||
        (isAuthority && code == CharCode.closeSquareBracket) ||
        (isAuthority && code == CharCode.colon)) {
      // check if we are delaying native encode
      if (nativeEncodePos != -1) {
        res!.write(_encode(uriComponent.substring(nativeEncodePos, pos)));
        nativeEncodePos = -1;
      }
      // check if we write into a new string (by default we try to return the
      // param)
      res?.writeCharCode(code);
    } else {
      // encoding needed, we need to allocate a new string
      res ??= StringBuffer(uriComponent.substring(0, pos));

      // check with default table first
      if (_kEncodeTable[code] case final escaped?) {
        // check if we are delaying native encode
        if (nativeEncodePos != -1) {
          res.write(_encode(uriComponent.substring(nativeEncodePos, pos)));
          nativeEncodePos = -1;
        }

        // append escaped variant to result
        res.write(escaped);
      } else if (nativeEncodePos == -1) {
        // use native encode only when needed
        nativeEncodePos = pos;
      }
    }
  }

  if (nativeEncodePos != -1) {
    res!.write(_encode(uriComponent.substring(nativeEncodePos)));
  }

  return res?.toString() ?? uriComponent;
}

final _loneSurrogate = RegExp(r'\p{Surrogate}', unicode: true);

/// `encodeURIComponent` of JavaScript, which throws where [Uri] writes a
/// replacement character.
String _encode(String text) {
  if (_loneSurrogate.hasMatch(text)) {
    throw const FormatException('URI malformed');
  }
  return Uri.encodeComponent(text);
}

final _hashOrQuestionMark = RegExp('[#?]');

String _encodeUriComponentMinimal(
  String path, {
  bool? isPath,
  bool? isAuthority,
}) => path.replaceAllMapped(
  _hashOrQuestionMark,
  (match) => match[0] == '#' ? '%23' : '%3F',
);

// --- decode

/// Decodes [str], which has only triples such as `%C3`, from the first one from
/// where on all are right.
String _decodeUriComponentGraceful(String str) {
  final bytes = [
    for (var i = 0; i < str.length; i += 3)
      // -1 is never right.
      int.tryParse(str.substring(i + 1, i + 3), radix: 16) ?? -1,
  ];
  // Upstream tries again one triple later after each error. The one after the
  // last error is found in one pass: a start before it, also one within a
  // character, meets the same or an earlier error.
  var start = 0;
  for (var i = 0; i < bytes.length;) {
    final length = _utf8Length(bytes, i);
    if (length == 0) {
      start = ++i;
    } else {
      i += length;
    }
  }
  if (start == bytes.length) {
    return str;
  }
  // [Utf8Decoder] leaves out a byte order mark at the start. With a character
  // before it, the mark counts as a character.
  return str.substring(0, start * 3) +
      utf8.decode([CharCode.space, ...bytes.skip(start)]).substring(1);
}

/// Returns how many bytes the character at [index] has, or 0 if it is wrong.
int _utf8Length(List<int> bytes, int index) {
  final (length, low, high) = switch (bytes[index]) {
    >= 0 && < 0x80 => (1, 0, 0),
    >= 0xC2 && <= 0xDF => (2, 0x80, 0xBF),
    0xE0 => (3, 0xA0, 0xBF),
    // Without the surrogates.
    0xED => (3, 0x80, 0x9F),
    >= 0xE1 && <= 0xEF => (3, 0x80, 0xBF),
    0xF0 => (4, 0x90, 0xBF),
    >= 0xF1 && <= 0xF3 => (4, 0x80, 0xBF),
    0xF4 => (4, 0x80, 0x8F),
    _ => (0, 0, 0),
  };
  if (index + length > bytes.length) {
    return 0;
  }
  if (length > 1 && (bytes[index + 1] < low || bytes[index + 1] > high)) {
    return 0;
  }
  for (var i = index + 2; i < index + length; i++) {
    if (bytes[i] < 0x80 || bytes[i] > 0xBF) {
      return 0;
    }
  }
  return length;
}

final _encodedAsHex = RegExp('(?:%[0-9A-Za-z][0-9A-Za-z])+');

String _percentDecode(String str) => str.replaceAllMapped(
  _encodedAsHex,
  (match) => _decodeUriComponentGraceful(match[0]!),
);
