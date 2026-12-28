import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;

/// Why the browser cannot be used.
class const ChromeException(final String message) implements Exception {
  @override
  String toString() => message;
}

/// The browser that `port/chrome.json` names, for one system.
///
/// It is the build of Chrome that has no window and no updater, and that Google
/// keeps for tests under its version. Its signature on macOS names nobody, so
/// that only the hash in the repository vouches for the file. Nothing of it is
/// unpacked or started before that has been compared.
class const PinnedChrome({
  required final String name,
  required final String version,
  required final String platform,

  /// Where the archives of all versions are.
  required final String source,

  /// The SHA-256 of the archive, or null if nobody has looked at it yet.
  required final String? sha256,
  final String folder = 'parity/build/chrome',
  final Duration answerTimeout = const Duration(seconds: 60),
}) {
  /// The one for the system that this runs on.
  factory read({String path = 'port/chrome.json'}) {
    final pin = jsonDecode(File(path).readAsStringSync());
    final platform = switch (Abi.current()) {
      .macosArm64 => 'mac-arm64',
      .linuxX64 => 'linux64',
      .windowsX64 => 'win64',
      final other => throw ChromeException('No browser is pinned for $other.'),
    };
    if (pin case {
      'name': final String name,
      'version': final String version,
      'source': final String source,
      'sha256': final Map<String, Object?> hashes,
    }) {
      return PinnedChrome(
        name: name,
        version: version,
        platform: platform,
        source: source,
        sha256: hashes[platform] as String?,
      );
    }
    throw ChromeException('$path does not describe a browser.');
  }

  String get url => '$source/$version/$platform/$name-$platform.zip';

  String get _home => '$folder/$version/$platform';
  String get executable =>
      '$_home/$name-$platform/$name${platform == 'win64' ? '.exe' : ''}';

  /// What a cache may keep. It is compared at each use.
  File get archive => File('$folder/$name-$version-$platform.zip');

  /// Written when all is unpacked, with the hash of the archive.
  File get _mark => File('$_home/sha256');

  /// Fetches it unless it is there, and gives the path of its program. What is
  /// unpacked is not compared again.
  Future<String> fetch() async {
    var hash = archive.existsSync() ? await _hashArchive() : null;
    // What a cache has damaged is fetched again.
    if (hash == null || hash != sha256) {
      final part = File('${archive.path}.part')
        ..parent.createSync(recursive: true);
      await _download(part);
      part.renameSync(archive.path);
      hash = await _hashArchive();
    }
    if (hash != sha256) {
      archive.deleteSync();
      throw ChromeException(
        '$url\nhas the SHA-256 $hash,\nbut port/chrome.json has '
        '${sha256 ?? 'none for $platform'}. Nothing of it was used.',
      );
    }
    if (File(executable).existsSync() &&
        _mark.existsSync() &&
        _mark.readAsStringSync() == hash) {
      return executable;
    }
    final home = Directory(_home);
    if (home.existsSync()) {
      home.deleteSync(recursive: true);
    }
    home.createSync(recursive: true);
    if (Platform.isWindows) {
      // Its tar knows zip archives, and one of Git that comes first does not.
      final system = Platform.environment['SystemRoot'];
      await _run('$system/System32/tar.exe', [
        '-xf',
        archive.path,
        '-C',
        _home,
      ]);
    } else {
      await _run('unzip', ['-q', archive.path, '-d', _home]);
    }
    _mark.writeAsStringSync(hash);
    return executable;
  }

  Future<String> _hashArchive() async =>
      '${await crypto.sha256.bind(archive.openRead()).first}';

  Future<void> _download(File target) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close().timeout(answerTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw ChromeException('$url answers ${response.statusCode}.');
      }
      await response
          .timeout(const Duration(seconds: 60))
          .pipe(target.openWrite());
    } on Exception catch (error) {
      if (error is ChromeException) rethrow;
      throw ChromeException('$url: $error');
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> _run(String program, List<String> arguments) async {
    final result = await Process.run(program, arguments);
    if (result.exitCode != 0) {
      throw ChromeException('$program failed: ${result.stderr}');
    }
  }
}
