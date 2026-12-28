import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../view.dart';
import '../view_parts/view_lines/glyph_atlas.dart';

/// Paints a layer of the editor that has to know where in the window it lies.
///
/// What is around it can move without painting it again, so that it cannot know that
/// while it is painted. But a [Layer] can ask to be heard each time the layers are put
/// together to a picture, and then its parents are at their places.
class const PlacedPaint(final EditorLayer layer, {super.key})
    extends LeafRenderObjectWidget {
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPlacedPaint(layer);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderPlacedPaint renderObject,
  ) => renderObject.editorLayer = layer;
}

class _RenderPlacedPaint(var EditorLayer _editorLayer) extends RenderBox {
  final LayerHandle<PlacedLayer> _handle = LayerHandle();

  set editorLayer(EditorLayer value) {
    if (value != _editorLayer) {
      if (attached) {
        _editorLayer.removeListener(markNeedsPaint);
        value.addListener(markNeedsPaint);
      }
      _editorLayer = value;
      markNeedsPaint();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _editorLayer.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _editorLayer.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  bool get isRepaintBoundary => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final size = this.size;
    final layer = PlacedLayer(
      offset,
      (canvas) => _editorLayer.paint(canvas, size),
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

@visibleForTesting
class PlacedLayer(
  final Offset _offset,
  final void Function(Canvas canvas) _paint,
) extends Layer {
  /// A test puts the layers together outside of a frame.
  static bool isInFrame = false;

  /// How often it was painted, and how often with an atlas.
  static int count = 0;
  static int placedCount = 0;

  ui.Picture? _picture;
  ({Offset offset, double scale})? _place;

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void addToScene(ui.SceneBuilder builder) {
    final place = _findPlace();
    if (_picture == null || place != _place) {
      _picture?.dispose();
      final recorder = ui.PictureRecorder();
      final before = GlyphAtlas.place;
      GlyphAtlas.place = _place = place;
      count++;
      if (place != null) {
        placedCount++;
      }
      try {
        _paint(Canvas(recorder));
      } finally {
        GlyphAtlas.place = before;
        _picture = recorder.endRecording();
      }
    }
    builder.addPicture(_offset, _picture!);
  }

  /// Null if it is not known for certain.
  ({Offset offset, double scale})? _findPlace() {
    // For `toImage` the layers are put together with another scale.
    if (!isInFrame &&
        SchedulerBinding.instance.schedulerPhase != .persistentCallbacks) {
      return null;
    }
    final layers = <Layer>[this];
    for (var layer = parent; layer != null; layer = layer.parent) {
      if (!_isKnown(layer)) {
        return null;
      }
      layers.add(layer);
    }
    // Not for a picture of a part, such as that of a `SnapshotWidget`.
    if (layers.last.owner is! RenderView) {
      return null;
    }
    final transform = Matrix4.identity();
    for (var i = layers.length - 1; i > 0; i--) {
      (layers[i] as ContainerLayer).applyTransform(layers[i - 1], transform);
    }
    final all = transform.storage;
    final scale = all[0];
    if (scale <= 0 || all[5] != scale || all[15] != 1) {
      return null;
    }
    for (final i in const [1, 2, 3, 4, 6, 7, 8, 9, 11, 14]) {
      if (all[i] != 0) {
        return null;
      }
    }
    // Only the part behind whole pixels counts.
    final x = all[12] + _offset.dx * scale, y = all[13] + _offset.dy * scale;
    return (offset: Offset(x - x.floor(), y - y.floor()), scale: scale);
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
