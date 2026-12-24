/// The name of the CSS class for the font of a token.
String classNameForFontTokenDecorations(String fontFamily, double fontSize) {
  final family = fontFamily.toLowerCase().trim();
  // As JavaScript writes a number: 2 and not 2.0
  final size = '$fontSize'.replaceFirst(RegExp(r'\.0$'), '');
  return _cleanClassName(
    'font-decoration-${family.isEmpty ? 'default' : family}-$size',
  );
}

final _notInClassName = RegExp('[^a-z0-9_-]', caseSensitive: false);

String _cleanClassName(String className) =>
    className.replaceAll(_notInClassName, '-');
