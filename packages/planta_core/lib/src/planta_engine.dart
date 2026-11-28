import 'metric_point.dart';

/// Nucleo deterministico para geometria e snapping metrico da `Planta`.
class PlantaEngine {
  PlantaEngine._();

  static const double gridStepMeters = 0.25;

  static double snapScalar(double value) {
    final double snapped = (value / gridStepMeters).roundToDouble() * gridStepMeters;
    return snapped == 0.0 ? 0.0 : snapped;
  }

  static MetricPoint snapPoint(MetricPoint point) {
    return MetricPoint(snapScalar(point.x), snapScalar(point.y));
  }

  /// Normaliza rotacoes ortogonais para {0, 90, 180, 270} e rejeita outros angulos.
  static int normalizeOrthogonalAngle(int degrees) {
    if (degrees % 90 != 0) {
      throw ArgumentError.value(
        degrees,
        'degrees',
        'Apenas rotacoes em multiplos de 90 graus sao permitidas na Planta.',
      );
    }
    final int normalized = degrees % 360;
    return normalized < 0 ? normalized + 360 : normalized;
  }
}
