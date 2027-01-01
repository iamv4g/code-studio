import 'package:donaco/donaco.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'find_box_button.dart';

/// A field for text in the find box. It is as high as its lines, up to [maxHeight], and
/// scrolls sideways.
class const BoxField({
  required final TextEditingController text,
  required final FocusNode focusNode,
  required final ValueChanged<String> onChanged,
  required final IColorTheme theme,

  /// What stands there while it is empty.
  required final String placeholder,

  /// What a screen reader calls it.
  required final String label,
  final bool hasFault = false,

  /// How much of its right side is covered.
  final double coveredWidth = 0,
  super.key,
}) extends StatefulWidget {
  static const lineHeight = 19.0;
  static const maxHeight = 120.0;

  @override
  State<BoxField> createState() => _BoxFieldState();
}

class _BoxFieldState extends State<BoxField>
    implements TextSelectionGestureDetectorBuilderDelegate {
  @override
  final editableTextKey = GlobalKey<EditableTextState>();
  final _sideways = ScrollController();

  /// What the mouse does in a text.
  late final _mouse = TextSelectionGestureDetectorBuilder(delegate: this);

  @override
  bool get forcePressEnabled => false;
  @override
  bool get selectionEnabled => true;

  @override
  void dispose() {
    _sideways.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final BoxField(:text, :focusNode, :theme, :coveredWidth) = widget;
    final style = DefaultTextStyle.of(context).style.copyWith(
      fontSize: 13,
      height: BoxField.lineHeight / 13,
      leadingDistribution: .even,
      color: theme[kInputForeground],
    );
    final cursorColor = theme[kInputForeground] ?? const Color(0xFF808080);
    final border = widget.hasFault
        ? theme[kInputValidationErrorBorder]
        : focusNode.hasFocus
        ? theme[kFocusBorder]
        : theme[kInputBorder];
    final field = EditableText(
      key: editableTextKey,
      controller: text,
      focusNode: focusNode,
      onChanged: widget.onChanged,
      // What is clicked takes the keyboard itself, if it wants it.
      onTapOutside: (_) {},
      style: style,
      strutStyle: .fromTextStyle(style, forceStrutHeight: true),
      textScaler: .noScaling,
      cursorColor: cursorColor,
      backgroundCursorColor: cursorColor,
      selectionColor: theme[kEditorSelectionBackground],
      cursorWidth: 1,
      maxLines: null,
      keyboardType: .multiline,
      autocorrect: false,
      enableSuggestions: false,
      spellCheckConfiguration: const .disabled(),
      scrollPadding: .zero,
      rendererIgnoresPointer: true,
      // The page has these line breaks too.
      inputFormatters: [FilteringTextInputFormatter.deny('\r')],
      mouseCursor: SystemMouseCursors.text,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme[kInputBackground],
        borderRadius: const .all(.circular(4)),
      ),
      child: Container(
        // Over the text that scrolls.
        foregroundDecoration: BoxDecoration(
          border: border == null ? null : .all(color: border),
          borderRadius: const .all(.circular(4)),
        ),
        constraints: const BoxConstraints(
          minHeight: 25,
          maxHeight: BoxField.maxHeight,
        ),
        padding: .fromLTRB(7, 3, 3 + coveredWidth, 3),
        child: _mouse.buildGestureDetector(
          behavior: .translucent,
          child: MouseRegion(
            cursor: SystemMouseCursors.text,
            child: Stack(
              children: [
                if (text.text.isEmpty)
                  ExcludeSemantics(
                    child: Text(
                      widget.placeholder,
                      maxLines: 1,
                      softWrap: false,
                      textScaler: .noScaling,
                      style: style.copyWith(
                        color: theme[kInputPlaceholderForeground],
                      ),
                    ),
                  ),
                LayoutBuilder(
                  builder: (context, constraints) => ScrollConfiguration(
                    behavior: const _NoBars(),
                    child: SingleChildScrollView(
                      controller: _sideways,
                      scrollDirection: .horizontal,
                      physics: const ClampingScrollPhysics(),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: constraints.maxWidth,
                        ),
                        // As wide as its longest line, so that none is wrapped.
                        child: IntrinsicWidth(
                          child: Semantics(label: widget.label, child: field),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class const _NoBars() extends ScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => const {};

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
