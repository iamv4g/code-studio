import '../../common/config/font_info.dart';

/// The style in which a text is measured.
enum CharWidthRequestType { regular, italic, bold }

/// A text whose width is asked for.
class const CharWidthRequest(
  final String text, [
  final CharWidthRequestType type = .regular,
]);

/// Measures the texts of `requests` in `font` and gives their widths in the same
/// order, in logical pixels and not rounded.
///
/// The view package has it, since only that can lay out a text.
typedef CharWidthReader = List<double> Function(
  BareFontInfo font,
  List<CharWidthRequest> requests,
);
