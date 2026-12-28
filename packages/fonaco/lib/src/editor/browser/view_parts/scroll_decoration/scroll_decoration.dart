import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';

import '../../../../platform/colors.dart';
import '../../view/view_part.dart';

const _kHeight = 6.0;

/// How strong the shadow is at the top, and after each sixth of its height: that
/// of an edge which is blurred by [_kHeight].
const _kStrengths = [0.5, 0.369, 0.252, 0.159, 0.091, 0.048, 0.023];

/// The shadow at the top, as long as there are lines above.
class ScrollDecoration(super.context) extends ViewPart {
  this {
    _isShown = _shouldShow;
  }

  late bool _isShown;

  bool get isShown => _isShown;

  @override
  bool handleEvent(ViewEvent event) => switch (event) {
    ViewScrollChangedEvent() => _update(),
    ViewConfigurationChangedEvent() =>
      _update() || event.hasChanged(.layoutInfo),
    ViewThemeChangedEvent() => true,
    _ => false,
  };

  bool get _shouldShow =>
      context.configuration.options.get(.scrollbar).useShadows &&
      context.viewLayout.currentScrollTop > 0;

  /// Returns whether it comes or goes.
  bool _update() {
    final isShown = _shouldShow;
    final hasChanged = isShown != _isShown;
    _isShown = isShown;
    return hasChanged;
  }

  /// Without a minimap beside the scrollbar it reaches over that.
  int get _width {
    final EditorLayoutInfo(:width, :minimap, :verticalScrollbarWidth) = context
        .configuration
        .options
        .get(.layoutInfo);
    return minimap.minimapLeft == 0 ? width : width - verticalScrollbarWidth;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final color = context.theme.getColor(kScrollbarShadow)?.toUi();
    if (!_isShown || color == null) {
      return;
    }
    canvas.drawRect(
      Rect.fromLTWH(0, 0, _width.toDouble(), _kHeight),
      Paint()
        ..shader = Gradient.linear(
          Offset.zero,
          const Offset(0, _kHeight),
          [
            for (final strength in _kStrengths)
              color.withValues(alpha: color.a * strength),
          ],
          [
            for (var i = 0; i < _kStrengths.length; i++)
              i / (_kStrengths.length - 1),
          ],
        ),
    );
  }
}
