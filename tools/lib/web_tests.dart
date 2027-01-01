import 'dart:io';

import 'windows.dart';

final _vmOnly = RegExp(r'''^@TestOn\(['"]vm['"]\)''', multiLine: true);

/// The files with tests in [package], as paths from there: those that `dart test`
/// takes when it is given none.
List<String> testsOf(Directory package) =>
    Directory('${package.path}/test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('_test.dart'))
        .map((file) => file.path.substring(package.path.length + 1))
        .map(withSlashes)
        .toList()
      ..sort();

/// The files with tests in [package] that do not say that they run only on the
/// VM, as paths from there.
///
/// `flutter test` compiles each file that it gets for the web before it looks at
/// that, and a test for the VM can use what is not there.
List<String> webTestsOf(Directory package) => [
  for (final path in testsOf(package))
    if (!_vmOnly.hasMatch(File('${package.path}/$path').readAsStringSync()))
      path,
];

/// One of the parts that divide the files with tests among machines.
///
/// Files and not single tests, as `dart test --total-shards` does: each part would
/// compile every file then, which takes most of the time on the web.
class const TestPart(final int number, final int total) {
  /// Reads `2/3`, the second of three.
  factory parse(String text) {
    final match = RegExp(r'^(\d+)/(\d+)$').firstMatch(text);
    if (match != null) {
      final number = int.parse(match[1]!);
      final total = int.parse(match[2]!);
      if (number >= 1 && number <= total) return .new(number, total);
    }
    throw FormatException('Not a part such as 2/3', text);
  }

  /// The files of this part for each of [packages]. Every file is in exactly one
  /// of the parts. Neighbors come into different ones, because what takes long is
  /// often in one directory.
  Map<String, List<String>> filesOf(Map<String, List<String>> packages) {
    var index = 0;
    return {
      for (final MapEntry(key: package, value: files) in packages.entries)
        package: [
          for (final file in files)
            if (index++ % total == number - 1) file,
        ],
    };
  }
}
