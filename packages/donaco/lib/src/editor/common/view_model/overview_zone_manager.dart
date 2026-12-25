import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

/// The least height of a zone, in pixels of the screen.
const _kMinimumHeight = 4;

/// Where a color is drawn, in pixels of the screen.
@immutable
class const ColorZone(final int from, final int to, final int colorId)
    implements Comparable<ColorZone> {
  @override
  int compareTo(ColorZone other) {
    if (colorId != other.colorId) {
      return colorId - other.colorId;
    }
    if (from != other.from) {
      return from - other.from;
    }
    return to - other.to;
  }

  @override
  bool operator ==(Object other) =>
      other is ColorZone &&
      from == other.from &&
      to == other.to &&
      colorId == other.colorId;

  @override
  int get hashCode => Object.hash(from, to, colorId);

  @override
  String toString() => '[$from,$to] $colorId';
}

/// A zone in the overview ruler
class OverviewRulerZone(
  final int startLineNumber,
  final int endLineNumber,

  /// If set to 0, the height in lines will be determined based on
  /// [endLineNumber].
  final int heightInLines,
  final String color,
) implements Comparable<OverviewRulerZone> {
  /// Where the [OverviewZoneManager] has drawn it last.
  ColorZone? _colorZone;

  @override
  int compareTo(OverviewRulerZone other) {
    if (color != other.color) {
      return color.compareTo(other.color);
    }
    if (startLineNumber != other.startLineNumber) {
      return startLineNumber - other.startLineNumber;
    }
    if (heightInLines != other.heightInLines) {
      return heightInLines - other.heightInLines;
    }
    return endLineNumber - other.endLineNumber;
  }
}

/// Finds where the zones of the overview ruler are drawn.
class OverviewZoneManager(
  final double Function(int lineNumber) _getVerticalOffsetForLine,
) {
  List<OverviewRulerZone> _zones = const [];
  bool _colorZonesInvalid = false;

  double get domWidth => _domWidth;
  double _domWidth = 0;

  double get domHeight => _domHeight;
  double _domHeight = 0;

  double get canvasWidth => _domWidth * _pixelRatio;
  double get canvasHeight => _domHeight * _pixelRatio;

  double get pixelRatio => _pixelRatio;
  double _pixelRatio = 1;
  set pixelRatio(double value) {
    _pixelRatio = value;
    _colorZonesInvalid = true;
  }

  /// The height of all lines.
  double get outerHeight => _outerHeight;
  double _outerHeight = 0;

  double get lineHeight => _lineHeight;
  double _lineHeight = 0;

  final Map<String, int> _colorIds = {};
  final List<String> _colors = [];

  /// The color that a [ColorZone.colorId] stands for.
  String getColor(int colorId) => _colors[colorId - 1];

  void setZones(List<OverviewRulerZone> zones) {
    _zones = zones.sorted((a, b) => a.compareTo(b));
  }

  /// Returns whether it was another height. So do the methods below.
  bool setLineHeight(double lineHeight) {
    if (_lineHeight == lineHeight) {
      return false;
    }
    _lineHeight = lineHeight;
    return _colorZonesInvalid = true;
  }

  bool setDomWidth(double width) {
    if (_domWidth == width) {
      return false;
    }
    _domWidth = width;
    return _colorZonesInvalid = true;
  }

  bool setDomHeight(double height) {
    if (_domHeight == height) {
      return false;
    }
    _domHeight = height;
    return _colorZonesInvalid = true;
  }

  bool setOuterHeight(double outerHeight) {
    if (_outerHeight == outerHeight) {
      return false;
    }
    _outerHeight = outerHeight;
    return _colorZonesInvalid = true;
  }

  /// The places of all zones, sorted by their color.
  ///
  /// A zone keeps its place until a size changes.
  List<ColorZone> resolveColorZones() {
    // Without any lines the ratio is no number, and the places are 0.
    final totalHeight = canvasHeight.floorToDouble();
    final heightRatio = totalHeight / _outerHeight.floorToDouble();
    final lineHeight = _lineHeight.floorToDouble();
    final halfMinimumHeight = (_kMinimumHeight * _pixelRatio / 2)
        .floorToDouble();

    final result = <ColorZone>[];
    for (final zone in _zones) {
      if (zone._colorZone case final colorZone? when !_colorZonesInvalid) {
        result.add(colorZone);
        continue;
      }
      final top = _getVerticalOffsetForLine(zone.startLineNumber);
      final bottom = zone.heightInLines == 0
          ? _getVerticalOffsetForLine(zone.endLineNumber) + lineHeight
          : top + zone.heightInLines * lineHeight;
      final y1 = (heightRatio * top).floorToDouble();
      final y2 = (heightRatio * bottom).floorToDouble();

      var center = ((y1 + y2) / 2).floorToDouble();
      var halfHeight = y2 - center;
      if (halfHeight < halfMinimumHeight) {
        halfHeight = halfMinimumHeight;
      }
      if (center - halfHeight < 0) {
        center = halfHeight;
      }
      if (center + halfHeight > totalHeight) {
        center = totalHeight - halfHeight;
      }

      result.add(
        zone._colorZone = ColorZone(
          _toInt(center - halfHeight),
          _toInt(center + halfHeight),
          _getColorId(zone.color),
        ),
      );
    }
    _colorZonesInvalid = false;
    // Mostly they are in order already, as the zones are.
    return result.isSorted((a, b) => a.compareTo(b))
        ? result
        : (result..sort());
  }

  int _getColorId(String color) => _colorIds.putIfAbsent(color, () {
    _colors.add(color);
    return _colors.length;
  });
}

int _toInt(double value) => value.isFinite ? value.toInt() : 0;
