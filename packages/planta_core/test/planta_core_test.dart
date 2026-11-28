import 'package:planta_core/planta_core.dart';
import 'package:test/test.dart';

void main() {
  group('PlantaEngine snap e metricas', () {
    test('arredonda escalares positivos, negativos e fronteiras para grade de 0,25 m', () {
      expect(PlantaEngine.gridStepMeters, 0.25);
      expect(PlantaEngine.snapScalar(0.13), 0.25);
      expect(PlantaEngine.snapScalar(0.12), 0.0);
      expect(PlantaEngine.snapScalar(-0.38), -0.5);
      expect(PlantaEngine.snapScalar(10.50), 10.5);
    });

    test('arredonda MetricPoint para a grade e calcula distancia euclidiana', () {
      const point = MetricPoint(1.13, 2.87);
      expect(PlantaEngine.snapPoint(point), const MetricPoint(1.25, 2.75));
      expect(const MetricPoint(0, 0).distanceTo(const MetricPoint(3, 4)), 5.0);
    });

    test('normaliza angulos ortogonais e rejeita angulos nao multiplos de 90', () {
      expect(PlantaEngine.normalizeOrthogonalAngle(-90), 270);
      expect(PlantaEngine.normalizeOrthogonalAngle(450), 90);
      expect(PlantaEngine.normalizeOrthogonalAngle(0), 0);
      expect(
        () => PlantaEngine.normalizeOrthogonalAngle(45),
        throwsArgumentError,
      );
    });
  });

  group('Vocabulario parametrico do dominio', () {
    test('expoe exatamente os 6 blocos parametricos e referencias de versao', () {
      expect(PlantaBlockType.values.map((b) => b.wireName), [
        'walkable_boundary',
        'opening',
        'gondola_run',
        'fixture_block',
        'section',
        'anchor',
      ]);
      expect(ConfiancaIndoor.values.length, 4);
      expect(AlocacaoTipo.values.map((t) => t.name), ['principal', 'secundaria']);

      const version = PlantaVersionRef(versaoPlanta: 4, versaoCatalogo: 9);
      expect(version.versaoPlanta, 4);
      expect(version.versaoCatalogo, 9);
    });
  });
}
