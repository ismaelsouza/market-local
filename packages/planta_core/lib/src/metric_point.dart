import 'dart:math' as math;

/// Ponto imutavel em coordenadas metricas locais `(x, y)` da `Planta`.
class MetricPoint {
  const MetricPoint(this.x, this.y);

  final double x;
  final double y;

  double distanceTo(MetricPoint other) {
    final double dx = other.x - x;
    final double dy = other.y - y;
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is MetricPoint && other.x == x && other.y == y;
  }

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'MetricPoint($x, $y)';
}
