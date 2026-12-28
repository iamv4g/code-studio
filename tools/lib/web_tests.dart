import 'dart:io';

import 'windows.dart';

final _vmOnly = RegExp(r'''^@TestOn\(['"]vm['"]\)''', multiLine: true);

/// The files with tests in [package] that do not say that they run only on the
/// VM, as paths from there.
///
/// `flutter test` compiles each file that it gets for the web before it looks at
/// that, and a test for the VM can use what is not there.
List<String> webTestsOf(Directory package) =>
    Directory('${package.path}/test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('_test.dart'))
        .where((file) => !_vmOnly.hasMatch(file.readAsStringSync()))
        .map((file) => file.path.substring(package.path.length + 1))
        .map(withSlashes)
        .toList()
      ..sort();
