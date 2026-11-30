import 'package:planta_core/planta_core.dart';
import 'package:test/test.dart';

void main() {
  group('Ancoras AprilTag e sugestoes assistidas', () {
    test('serializa e desserializa AnchorBlock com tamanhoCm, familia e tagId mantendo retrocompatibilidade', () {
      const legacyJson = {
        'id': 'anc-legacy',
        'type': 'anchor',
        'codigo': 'ANC-01',
        'x': 2.0,
        'y': 3.0,
        'rotation': 0,
        'ativa': true,
      };
      final legacy = PlantaBlock.fromJson(legacyJson) as AnchorBlock;
      expect(legacy.tamanhoCm, 14.0);
      expect(legacy.familia, AnchorFamily.tagStandard41h12);
      expect(legacy.tagId, isNull);

      const configured = AnchorBlock(
        id: 'anc-2',
        codigo: 'ANC-02',
        x: 4.0,
        y: 5.0,
        rotation: 90,
        ativa: true,
        tamanhoCm: 12.5,
        familia: AnchorFamily.tag36h11,
        tagId: 7,
      );
      final roundTrip = PlantaBlock.fromJson(configured.toJson()) as AnchorBlock;
      expect(roundTrip, configured);
      expect(roundTrip.tamanhoCm, 12.5);
      expect(roundTrip.familia, AnchorFamily.tag36h11);
      expect(roundTrip.tagId, 7);

      expect(
        () => PlantaBlock.fromJson({
          ...legacyJson,
          'tamanho_cm': 10.0,
        }),
        throwsArgumentError,
      );
    });

    test('sugere Ancoras em extremidades, cabeceiras e trechos medios das gondolas e descarta < 2,5 m de Ancoras ativas', () {
      const doc = PlantaDocument(
        schemaVersion: 1,
        blocks: [
          WalkableBoundaryBlock(
            id: 'wb-1',
            x: 0,
            y: 0,
            width: 24,
            height: 14,
          ),
          OpeningBlock(
            id: 'open-main',
            x: 1,
            y: 0,
            width: 3,
            rotation: 0,
            kind: OpeningKind.entradaPrincipal,
          ),
          GondolaRunBlock(
            id: 'gond-longa',
            x: 3,
            y: 4,
            length: 14,
            depth: 1,
            rotation: 0,
            corredor: 'C01',
            modulos: 7,
            lados: GondolaLados.ambos,
          ),
          // Ancora ativa proxima da extremidade esquerda (2.5, 4.5) -> deve descartar sugestoes < 2,5 m
          AnchorBlock(
            id: 'anc-1',
            codigo: 'ANC-01',
            x: 2.5,
            y: 4.5,
            rotation: 0,
            ativa: true,
          ),
          // Ancora inativa proxima ao meio (10.0, 3.5) -> NAO deve suprimir sugestoes
          AnchorBlock(
            id: 'anc-2',
            codigo: 'ANC-02',
            x: 10.0,
            y: 3.5,
            rotation: 0,
            ativa: false,
          ),
        ],
      );

      final suggestions = PlantaEngine.suggestAnchors(doc);
      expect(suggestions, isNotEmpty);

      final reasons = suggestions.map((s) => s.reason).toSet();
      expect(reasons, contains(AnchorSuggestionReason.extremidade));
      expect(reasons, contains(AnchorSuggestionReason.trechoMedio));

      final activePoint = const MetricPoint(2.5, 4.5);
      for (final s in suggestions) {
        final p = MetricPoint(s.x, s.y);
        // Nenhuma sugestao a menos de 2,5 m da Ancora ativa
        expect(p.distanceTo(activePoint), greaterThanOrEqualTo(2.5 - 1e-6));
        // Todas em grade de 0,25 m
        expect(s.x, PlantaEngine.snapScalar(s.x));
        expect(s.y, PlantaEngine.snapScalar(s.y));
        // Nenhuma dentro da gondola [3..17] x [4..5]
        final insideGondola =
            s.x >= 3.0 && s.x <= 17.0 && s.y >= 4.0 && s.y <= 5.0;
        expect(insideGondola, isFalse);
      }

      // Ignorar sugestoes nao bloqueia publicacao quando o documento ja e valido.
      expect(PlantaValidator.validate(doc).canPublish, isTrue);
    });

    test('suporta cabeceiras para gondola vertical (90 graus) e mantem espacamento >= 2,5 m entre sugestoes', () {
      const doc = PlantaDocument(
        schemaVersion: 1,
        blocks: [
          WalkableBoundaryBlock(
            id: 'wb-1',
            x: 0,
            y: 0,
            width: 12,
            height: 16,
          ),
          GondolaRunBlock(
            id: 'gond-vert',
            x: 5,
            y: 3,
            length: 10,
            depth: 1,
            rotation: 90,
            corredor: 'C02',
            modulos: 5,
            lados: GondolaLados.ambos,
          ),
        ],
      );

      final suggestions = PlantaEngine.suggestAnchors(doc);
      expect(suggestions.length, greaterThanOrEqualTo(2));
      for (int i = 0; i < suggestions.length; i++) {
        for (int j = i + 1; j < suggestions.length; j++) {
          final d = MetricPoint(suggestions[i].x, suggestions[i].y)
              .distanceTo(MetricPoint(suggestions[j].x, suggestions[j].y));
          expect(d, greaterThanOrEqualTo(2.5 - 1e-6));
        }
      }
    });

    test('createAnchorFromSuggestion pula codigos aposentados e moveBlockBy/rotateBlock90 aplicam snap', () {
      const doc = PlantaDocument(
        schemaVersion: 1,
        blocks: [
          WalkableBoundaryBlock(
            id: 'wb-1',
            x: 0,
            y: 0,
            width: 12,
            height: 12,
          ),
          AnchorBlock(
            id: 'anc-1',
            codigo: 'ANC-01',
            x: 1,
            y: 1,
            rotation: 0,
            ativa: true,
            tagId: 1,
          ),
        ],
      );
      const suggestion = AnchorSuggestion(
        id: 'sug-1',
        x: 4.1,
        y: 5.2,
        rotation: 90,
        reason: AnchorSuggestionReason.extremidade,
        gondolaId: 'gond-1',
      );

      final anchor = PlantaEngine.createAnchorFromSuggestion(
        doc,
        suggestion,
        retiredCodes: {'ANC-02'},
      );
      expect(anchor.codigo, 'ANC-03');
      expect(anchor.tagId, 2);
      expect(anchor.x, 4.0);
      expect(anchor.y, 5.25);
      expect(anchor.rotation, 90);
      expect(anchor.tamanhoCm, 14.0);
      expect(anchor.familia, AnchorFamily.tagStandard41h12);

      final stepped = PlantaEngine.moveBlockBy(anchor, 0.25, -0.5) as AnchorBlock;
      expect(stepped.x, 4.25);
      expect(stepped.y, 4.75);

      final rotated = PlantaEngine.rotateBlock90(stepped) as AnchorBlock;
      expect(rotated.rotation, 180);

      expect(
        PlantaEngine.rotateBlock90(doc.blocks.first),
        isNull,
      );
    });
  });
}
