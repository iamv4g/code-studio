"""Makes the application of app_pixels.dart: python3 app_pixels.py APP, in the repository.

APP is an empty application of `flutter create`. Then build and start it there: its
output has the lines that app_pixels.dart describes, and ends with ATLAS END."""
import pathlib
import re
import shutil
import sys

app = pathlib.Path(sys.argv[1])
sources = app / 'sources'
for name in ('donaco', 'fonaco'):
    shutil.copytree(f'packages/{name}', sources / name, ignore=shutil.ignore_patterns('example', 'build', '.dart_tool'))
    shutil.copytree(f'packages/{name}/test', app / 'lib' / name / 'test')
    pubspec = sources / name / 'pubspec.yaml'
    text = pubspec.read_text().replace('resolution: workspace\n', '')
    pubspec.write_text(re.sub(r'dev_dependencies:\n((  .*)?\n)+', '', text))
sdk = re.search(r'sdk: (\S+)', (sources / 'fonaco/pubspec.yaml').read_text()).group(1)
(app / 'pubspec.yaml').write_text(f'''name: pixels
publish_to: none
environment:
  sdk: {sdk}
dependencies:
  flutter:
    sdk: flutter
  flutter_test:
    sdk: flutter
  donaco:
    path: sources/donaco
  fonaco:
    path: sources/fonaco
dependency_overrides:
  donaco:
    path: sources/donaco
flutter:
  assets: [fonts/]
''')
(app / 'fonts').mkdir()
shutil.copy('packages/fonaco/test/fonts/JetBrainsMono-Regular.ttf', app / 'fonts/test.ttf')
(app / 'lib/main.dart').write_text(
    "import 'fonaco/test/app_pixels.dart' as it;\nFuture<void> main() => it.main();\n")
