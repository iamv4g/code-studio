import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../view.dart';
import '../view_parts/view_lines/glyph_atlas.dart';

/// Paints the text of the editor, which has to know where in the window it
/// lies.
///
/// What is around it can move without painting it again, so that it cannot know
/// that while it is painted. But a [Layer] can ask to be heard each time the
/// layers are put together to a picture, and then its parents are at their
/// places.
class const PlacedPaint(final TextLayer layer, {super.key})
    extends LeafRenderObjectWidget {
  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderPlacedPaint(layer);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderPlacedPaint renderObject,
  ) => renderObject.textLayer = layer;
}

class RenderPlacedPaint(var TextLayer _textLayer) extends RenderBox {
  final LayerHandle<PlacedLayer> _handle = LayerHandle();

  set textLayer(TextLayer value) {
    if (value != _textLayer) {
      if (attached) {
        _textLayer.removeListener(markNeedsPaint);
        value.addListener(markNeedsPaint);
      }
      _textLayer = value;
      markNeedsPaint();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _textLayer.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _textLayer.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool get isRepaintBoundary => true;

  @override
  void markNeedsPaint() {
    _handle.layer?._isOld = true;
    super.markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // A repaint boundary begins at zero.
    final size = this.size;
    final layer = PlacedLayer(
      (canvas, picture) => _textLayer.paintPlaced(canvas, size, picture),
      () => _textLayer.isPrepared(),
      _handle.layer?._lastPlace,
    );
    _handle.layer = layer;
    context.addLayer(layer);
  }

  @override
  void dispose() {
    _handle.layer = null;
    super.dispose();
  }
}

/// The picture of the text. It is painted when the layers are put together, and
/// once more when it has got another place behind the whole pixels of the
/// screen.
@visibleForTesting
class PlacedLayer(
  final void Function(Canvas canvas, TextPicture picture) _paint,
  final bool Function() _isPrepared, [

  /// The last one at which letters came from an atlas
  var PixelPlace? _lastPlace,
]) extends Layer {
  /// A test puts the layers together outside of a frame.
  static bool isInFrame = false;

  /// How often one was painted.
  static int paintCount = 0;

  ui.Picture? _picture;
  PixelPlace? _place;

  /// Whether the next frame goes on with [_picture], see [TextPicture.isDraft].
  late bool _isDraft;

  /// Whether the text has to be painted again and gets another layer in the next frame.
  bool _isOld = false;

  /// See [TextPicture].
  late bool _hasAtlasLetters;
  double? _atlasScale;

  /// Whether [_picture] looks different at [place], or could have more from the atlas.
  bool _isOtherAt(PixelPlace? place) =>
      place != _place &&
      (_hasAtlasLetters || place != null && place.scale == _atlasScale);

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void addToScene(ui.SceneBuilder builder) {
    // For `toImage` the layers are put together with another scale, and it
    // wants them as they are.
    final isFrame =
        isInFrame ||
        SchedulerBinding.instance.schedulerPhase == .persistentCallbacks;
    final (:place, :isLikely) = isFrame ? _findPlace() : _unknown;
    // Between two frames the text can have changed already, and what is around it not.
    // Then the last picture is right, although it can be soft.
    final canPaint = isFrame || !_isOld && _isPrepared();
    if (_picture == null || canPaint && (_isDraft || _isOtherAt(place))) {
      _record(
        TextPicture(
          place: place,
          draftPlace: isFrame && _isOnScreen ? _lastPlace : null,
          isLikely: isLikely,
        ),
      );
    }
    builder.addPicture(.zero, _picture!);
  }

  void _record(TextPicture text) {
    _picture?.dispose();
    _picture = null;
    _place = text.place;
    paintCount++;
    final recorder = ui.PictureRecorder();
    try {
      _paint(Canvas(recorder), text);
    } on Object catch (error, stack) {
      // The window would get no picture at all.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'fonaco',
          context: ErrorDescription('while painting the text of an editor'),
        ),
      );
    }
    _picture = recorder.endRecording();
    _isDraft = text.isDraft;
    _hasAtlasLetters = text.hasAtlasLetters;
    _atlasScale = text.atlasScale;
    if (_isDraft) {
      // Also if nothing else moves any more
      SchedulerBinding.instance.scheduleFrame();
    } else if (text.hasAtlasLetters) {
      _lastPlace = text.place;
    } else {
      // The paragraphs are there, so that nothing needs the letters any more.
      _lastPlace = null;
    }
  }

  /// Not so for a picture of a part, such as that of a `SnapshotWidget`. That
  /// one is shown for as long as something moves, and is not drawn a second
  /// time.
  bool get _isOnScreen {
    Layer top = this;
    for (var it = parent; it != null; it = it.parent) {
      top = it;
    }
    return top.owner is RenderView;
  }

  static const _unknown = (place: null, isLikely: false);

  /// Where it lies, or null if that is not known for certain.
  ({PixelPlace? place, bool isLikely}) _findPlace() {
    final layers = <Layer>[this];
    for (var layer = parent; layer != null; layer = layer.parent) {
      if (!_isKnown(layer)) {
        return _unknown;
      }
      layers.add(layer);
    }
    final transform = Matrix4.identity();
    final top = layers.last;
    var isLikely = false;
    if (top.owner is! RenderView) {
      // A picture of a part that is taken within a frame, such as that of a
      // `SnapshotWidget`. It has the scale of the window and begins at a whole pixel.
      final scale = _lastPlace?.scale;
      if (scale == null || top is! OffsetLayer || top.offset != .zero) {
        return _unknown;
      }
      transform.scaleByDouble(scale, scale, 1, 1);
      isLikely = true;
    }
    for (var i = layers.length - 1; i > 0; i--) {
      (layers[i] as ContainerLayer).applyTransform(layers[i - 1], transform);
    }
    final all = transform.storage;
    final scale = all[0];
    if (scale <= 0 || all[5] != scale || all[15] != 1) {
      return _unknown;
    }
    for (final i in const [1, 2, 3, 4, 6, 7, 8, 9, 11, 14]) {
      if (all[i] != 0) {
        return _unknown;
      }
    }
    // Only the part behind whole pixels counts.
    return (
      place: (
        offset: Offset(_behindPixel(all[12]), _behindPixel(all[13])),
        scale: scale,
      ),
      isLikely: isLikely,
    );
  }

  /// The part of [value] behind a whole number, without the errors of the last bits.
  /// With them a move by whole pixels would be one to another place.
  static double _behindPixel(double value) {
    final rounded = (value * 0x100000).roundToDouble() / 0x100000;
    return rounded - rounded.floorToDouble();
  }

  /// Whether nothing but its transform changes how letters look.
  static bool _isKnown(ContainerLayer layer) => switch (layer.runtimeType) {
    const (ContainerLayer) ||
    const (OffsetLayer) ||
    const (TransformLayer) ||
    const (LeaderLayer) ||
    const (FollowerLayer) => true,
    const (ClipRectLayer) =>
      (layer as ClipRectLayer).clipBehavior != .antiAliasWithSaveLayer,
    const (ClipRRectLayer) =>
      (layer as ClipRRectLayer).clipBehavior != .antiAliasWithSaveLayer,
    const (ClipPathLayer) =>
      (layer as ClipPathLayer).clipBehavior != .antiAliasWithSaveLayer,
    const (OpacityLayer) => (layer as OpacityLayer).alpha == 255,
    _ => layer is AnnotatedRegionLayer,
  };

  @override
  void dispose() {
    _picture?.dispose();
    super.dispose();
  }
}
