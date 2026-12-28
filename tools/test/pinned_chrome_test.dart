@TestOn('vm')
library;

import 'dart:io';

import 'package:code_studio_tools/pinned_chrome.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

void main() {
  late Directory folder;
  late HttpServer server;
  late List<int> archive;
  late String hash;
  var requests = 0;
  var isSilent = false;

  setUp(() async {
    folder = Directory.systemTemp.createTempSync('chrome-test-');
    final program = File('${folder.path}/shell-linux64/shell')
      ..createSync(recursive: true)
      ..writeAsStringSync('program');
    final [zipper, ...arguments] = Platform.isWindows
        ? ['${Platform.environment['SystemRoot']}/System32/tar.exe', '-acf']
        : ['zip', '-q', '-r'];
    final zip = await Process.run(zipper, [
      ...arguments,
      'it.zip',
      'shell-linux64',
    ], workingDirectory: folder.path);
    expect(zip.exitCode, 0);
    program.parent.deleteSync(recursive: true);
    final file = File('${folder.path}/it.zip');
    archive = file.readAsBytesSync();
    hash = '${sha256.convert(archive)}';

    requests = 0;
    isSilent = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      requests++;
      if (isSilent) return;
      final isThere = request.uri.path == '/1.2/linux64/shell-linux64.zip';
      request.response.statusCode = isThere ? 200 : 404;
      if (isThere) request.response.add(archive);
      request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    folder.deleteSync(recursive: true);
  });

  PinnedChrome create({String? sha256, String version = '1.2'}) => PinnedChrome(
    name: 'shell',
    version: version,
    platform: 'linux64',
    source: 'http://localhost:${server.port}',
    sha256: sha256,
    folder: '${folder.path}/chrome',
    answerTimeout: const Duration(seconds: 1),
  );

  Matcher fails(String text) => throwsA(
    isA<ChromeException>().having(
      (it) => it.message,
      'message',
      contains(text),
    ),
  );

  test('is fetched once', () async {
    final path = await create(sha256: hash).fetch();
    expect(File(path).readAsStringSync(), 'program');
    expect(await create(sha256: hash).fetch(), path);
    expect(requests, 1);
  });

  test('is not used when it is another file', () async {
    final other = '0' * 64;
    await expectLater(create(sha256: other).fetch(), fails(hash));
    await expectLater(create().fetch(), fails('none for linux64'));
    expect(File(create().executable).existsSync(), isFalse);
    expect(create().archive.existsSync(), isFalse);
    // Also when it was unpacked before, with another hash.
    await create(sha256: hash).fetch();
    await expectLater(create(sha256: other).fetch(), fails(other));
  });

  test('is compared again when it comes from a cache', () async {
    final it = create(sha256: hash);
    final path = await it.fetch();
    it.archive.writeAsStringSync('something else');
    expect(await it.fetch(), path);
    expect(it.archive.readAsBytesSync(), archive);
    expect(requests, 2);
    // And when there is no other
    archive = [1, 2, 3];
    it.archive.writeAsStringSync('something else');
    await expectLater(it.fetch(), fails(hash));
    expect(it.archive.existsSync(), isFalse);
  });

  test('is unpacked again when its program is gone', () async {
    final it = create(sha256: hash);
    final path = await it.fetch();
    File(path).deleteSync();
    expect(File(await it.fetch()).existsSync(), isTrue);
    expect(requests, 1);
  });

  test('does not wait for a server that does not answer', () async {
    isSilent = true;
    await expectLater(create(sha256: hash).fetch(), fails('TimeoutException'));
  });

  test('says when there is no such version', () async {
    await expectLater(
      create(sha256: hash, version: '9').fetch(),
      fails('answers 404'),
    );
  });

  test('is pinned for this system', () {
    final PinnedChrome(:url, :version) = PinnedChrome.read(
      path: '../port/chrome.json',
    );
    expect(url, startsWith('https://'));
    expect(url, contains('/$version/'));
  });
}
