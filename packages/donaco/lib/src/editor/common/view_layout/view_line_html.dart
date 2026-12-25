import '../../../base/common/char_code.dart';
import '../../../base/common/js_number.dart';
import '../../../nls.dart';
import 'view_line_renderer.dart';

/// Writes a drawn line as HTML, for the views that need it: the one of the web
/// and what is copied with its colors.
extension RenderedLineHtml on RenderedLine {
  String toHtml() {
    final result = StringBuffer();
    writeHtml(result);
    return result.toString();
  }

  void writeHtml(StringSink out) {
    if (characterMapping.length == 0) {
      out.write(
        isNewLine
            ? '<span><span>\n</span></span>'
            : '<span><span></span></span>',
      );
      return;
    }
    out.write('<span>');
    for (final RenderedPart(
          :text,
          :className,
          :containsRtl,
          :width,
          :isCentered,
        )
        in parts) {
      out.write('<span ');
      if (containsRtl) {
        out.write('style="unicode-bidi:isolate" ');
      } else if (isCentered) {
        out
          ..write('style="width:')
          ..write(formatJsNumber(width!))
          ..write('px" ');
      }
      out
        ..write('class="')
        ..write(className)
        ..write('"');
      if (width != null && !isCentered) {
        out
          ..write(' style="width:')
          ..write(formatJsNumber(width))
          ..write('px"');
      }
      out
        ..write('>')
        .._writeEscaped(text)
        ..write('</span>');
    }
    if (overflowingCharCount > 0) {
      out
        ..write('<span class="mtkoverflow">')
        ..write(
          _kNls.localize('showMore', 'Show more ({0})', [
            _formatCharCount(overflowingCharCount),
          ]),
        )
        ..write('</span>');
    }
    out.write('</span>');
  }
}

const _kNls = Nls('vs/editor/common/viewLayout/viewLineRenderer');

String _formatCharCount(int count) => switch (count) {
  < 1024 => _kNls.localize('overflow.chars', '{0} chars', [count]),
  < 1024 * 1024 => '${(count / 1024).toStringAsFixed(1)} KB',
  _ => '${(count / 1024 / 1024).toStringAsFixed(1)} MB',
};

extension on StringSink {
  void _writeEscaped(String text) {
    var start = 0;
    for (var i = 0; i < text.length; i++) {
      final escaped = switch (text.codeUnitAt(i)) {
        CharCode.lessThan => '&lt;',
        CharCode.greaterThan => '&gt;',
        CharCode.ampersand => '&amp;',
        0 => '&#00;',
        _ => null,
      };
      if (escaped != null) {
        write(text.substring(start, i));
        write(escaped);
        start = i + 1;
      }
    }
    write(start == 0 ? text : text.substring(start));
  }
}
