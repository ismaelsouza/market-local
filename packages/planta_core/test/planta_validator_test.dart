import 'dart:math' as math;

import 'package:planta_core/planta_core.dart';
import 'package:test/test.dart';

PlantaDocument _buildValidBaseDocument() {
  return const PlantaDocument(
    schemaVersion: 1,
    blocks: [
      WalkableBoundaryBlock(
        id: 'wb-1',
        x: 0,
        y: 0,
        width: 12,
        height: 10,
      ),
      OpeningBlock(
        id: 'open-main',
        x: 4.5,
        y: 0,
        width: 3,
        rotation: 0,
        kind: OpeningKind.entradaPrincipal,
        label: 'Entrada Principal',
      ),
      GondolaRunBlock(
        id: 'gond-1',
        x: 3,
        y: 3,
        length: 6,
        depth: 1,
        rotation: 0,
        corredor: 'C01',
        modulos: 3,
        lados: GondolaLados.ambos,
      ),
      AnchorBlock(
        id: 'anc-1',
        codigo: 'ANC-01',
        x: 6,
        y: 1.5,
        rotation: 0,
        ativa: true,
      ),
    ],
  );
}

void main() {
  group('Propriedades deterministicas do PlantaEngine', () {
    test('snapping e idempotente e alinha a multiplos exatos de 0,25 m (property)', () {
      final rng = math.Random(42);
      for (int i = 0; i < 250; i++) {
        final rawX = (rng.nextDouble() * 100) - 50;
        final rawY = (rng.nextDouble() * 100) - 50;
        final snapped = PlantaEngine.snapPoint(MetricPoint(rawX, rawY));

        // Idempotencia
        expect(PlantaEngine.snapPoint(snapped), snapped);

        // Multiplo exato de 0,25 m
        final stepRatioX = snapped.x / PlantaEngine.gridStepMeters;
        final stepRatioY = snapped.y / PlantaEngine.gridStepMeters;
        expect(stepRatioX, equals(stepRatioX.roundToDouble()));
        expect(stepRatioY, equals(stepRatioY.roundToDouble()));

        // Erro maximo de arredondamento <= metade do passo (0,125 m)
        expect((snapped.x - rawX).abs(), lessThanOrEqualTo(0.125 + 1e-9));
        expect((snapped.y - rawY).abs(), lessThanOrEqualTo(0.125 + 1e-9));
      }
    });

    test('snapBlock normaliza dimensoes minimas de 0,25 m e angulos de 90 graus', () {
      const raw = GondolaRunBlock(
        id: 'g1',
        x: 2.13,
        y: 3.88,
        length: 0.05,
        depth: 0.92,
        rotation: 450,
        corredor: 'C02',
        modulos: 2,
        lados: GondolaLados.ambos,
      );
      final snapped = PlantaEngine.snapBlock(raw) as GondolaRunBlock;
      expect(snapped.x, 2.25);
      expect(snapped.y, 4.0);
      expect(snapped.length, 0.25);
      expect(snapped.depth, 1.0);
      expect(snapped.rotation, 90);
    });

    test('calibra escala em dois pontos da referencia e converte pixels para metros', () {
      final metersPerPixel = PlantaEngine.calibrateReferenceScale(
        pontoAPx: const MetricPoint(100, 200),
        pontoBPx: const MetricPoint(500, 200),
        distanciaMetros: 10.0,
      );
      expect(metersPerPixel, closeTo(0.025, 1e-9));

      final metric = PlantaEngine.pixelToMetric(
        const MetricPoint(260, 320),
        originPx: const MetricPoint(100, 200),
        metrosPerPixel: metersPerPixel,
      );
      expect(metric, const MetricPoint(4.0, 3.0));

      expect(
        () => PlantaEngine.calibrateReferenceScale(
          pontoAPx: const MetricPoint(10, 10),
          pontoBPx: const MetricPoint(10, 10),
          distanciaMetros: 5,
        ),
        throwsArgumentError,
      );
    });
  });

  group('Assistente de corredores e geracao automatica de Posicaos', () {
    test('gera Planta valida com N corredores paralelos e Posicaos com paradas', () {
      final doc = PlantaEngine.generateParallelAisles(
        larguraLoja: 18,
        profundidadeLoja: 14,
        quantidadeCorredores: 3,
        larguraCorredor: 2.0,
        profundidadeGondola: 1.0,
        modulosPorGondola: 4,
      );

      final report = PlantaValidator.validate(doc);
      expect(report.canPublish, isTrue);
      expect(report.errors, isEmpty);

      final gondolas = doc.blocks.whereType<GondolaRunBlock>().toList();
      expect(gondolas.length, 4);

      final posicoes = PlantaEngine.generatePosicoes(doc);
      expect(posicoes.length, 32); // 4 gondolas * 2 lados * 4 modulos
      for (final pos in posicoes) {
        expect(pos.ponto.distanceTo(pos.parada), closeTo(0.5, 1e-6));
      }
    });

    test('respeita removedPosicaoIds e rotacao de 90 graus ao gerar Posicaos', () {
      const gondola = GondolaRunBlock(
        id: 'g-rot',
        x: 4,
        y: 2,
        length: 4,
        depth: 1,
        rotation: 90,
        corredor: 'C03',
        modulos: 2,
        lados: GondolaLados.esquerda,
        removedPosicaoIds: {'g-rot:esquerda:1'},
      );
      const doc = PlantaDocument(schemaVersion: 1, blocks: [gondola]);
      final posicoes = PlantaEngine.generatePosicoes(doc);

      expect(posicoes.length, 1);
      expect(posicoes.first.id, 'g-rot:esquerda:2');
      expect(posicoes.first.codigo, 'C03-E02');
      // Rotacionada 90 graus: length vai para Y (2..6), depth para X (4..5).
      // Direcao +Y => face esquerda em X = 5.0, parada em X = 5.5.
      expect(posicoes.first.ponto.x, 5.0);
      expect(posicoes.first.parada.x, 5.5);
      expect(posicoes.first.ponto.y, 5.0);
    });

    test('serializa e desserializa PlantaDocument completo em JSON com georreferenciamento', () {
      final original = _buildValidBaseDocument().copyWith(
        georreferenciamento: const GeorreferenciamentoAfim(
          latitude: -1.4558,
          longitude: -48.5039,
          azimute: 32.5,
        ),
      );
      final roundTrip = PlantaDocument.fromJson(original.toJson());
      expect(roundTrip, original);
    });
  });

  group('Validador topologico PlantaValidator', () {
    test('aprova Planta valida sem erros nem alertas', () {
      final report = PlantaValidator.validate(_buildValidBaseDocument());
      expect(report.canPublish, isTrue);
      expect(report.errors, isEmpty);
      expect(report.warnings, isEmpty);
    });

    test('bloqueia quando ha sobreposicao de obstaculos', () {
      final doc = _buildValidBaseDocument();
      final bad = doc.copyWith(
        blocks: [
          ...doc.blocks,
          const FixtureBlock(
            id: 'fix-overlap',
            x: 4,
            y: 3.5,
            width: 2,
            height: 1,
            rotation: 0,
            kind: FixtureKind.ilha,
          ),
        ],
      );

      final report = PlantaValidator.validate(bad);
      expect(report.canPublish, isFalse);
      expect(
        report.errors.map((e) => e.code),
        contains(ValidationIssueCode.obstacleOverlap),
      );
    });

    test('bloqueia quando entrada principal esta bloqueada por obstaculo', () {
      final doc = _buildValidBaseDocument();
      final bad = doc.copyWith(
        blocks: [
          ...doc.blocks,
          const FixtureBlock(
            id: 'fix-door',
            x: 4.5,
            y: 0,
            width: 3,
            height: 0.75,
            rotation: 0,
            kind: FixtureKind.caixa,
          ),
        ],
      );

      final report = PlantaValidator.validate(bad);
      expect(report.canPublish, isFalse);
      expect(
        report.errors.map((e) => e.code),
        contains(ValidationIssueCode.entranceBlocked),
      );
    });

    test('bloqueia quando passagem livre entre obstaculos e menor que 0,90 m', () {
      final doc = _buildValidBaseDocument();
      final bad = doc.copyWith(
        blocks: [
          ...doc.blocks,
          const GondolaRunBlock(
            id: 'gond-narrow',
            x: 3,
            y: 4.75, // gap = 4.75 - (3 + 1) = 0.75 m < 0.90 m
            length: 6,
            depth: 1,
            rotation: 0,
            corredor: 'C02',
            modulos: 3,
            lados: GondolaLados.ambos,
          ),
        ],
      );

      final report = PlantaValidator.validate(bad);
      expect(report.canPublish, isFalse);
      expect(
        report.errors.map((e) => e.code),
        contains(ValidationIssueCode.narrowCorridorBlocking),
      );
    });

    test('bloqueia quando ha zero Ancoras ativas', () {
      final doc = _buildValidBaseDocument();
      final bad = doc.copyWith(
        blocks: doc.blocks
            .map(
              (b) => b is AnchorBlock
                  ? b.copyWith(ativa: false)
                  : b,
            )
            .toList(),
      );

      final report = PlantaValidator.validate(bad);
      expect(report.canPublish, isFalse);
      expect(
        report.errors.map((e) => e.code),
        contains(ValidationIssueCode.zeroActiveAnchors),
      );
    });

    test('bloqueia quando Posicao ou Ancora fica inacessivel a partir da entrada principal (BFS)', () {
      // Caixa fechado de paredes internas isolando uma Gondola e uma Ancora.
      const sealed = PlantaDocument(
        schemaVersion: 1,
        blocks: [
          WalkableBoundaryBlock(
            id: 'wb-1',
            x: 0,
            y: 0,
            width: 14,
            height: 12,
          ),
          OpeningBlock(
            id: 'open-1',
            x: 2,
            y: 0,
            width: 2,
            rotation: 0,
            kind: OpeningKind.entradaPrincipal,
          ),
          AnchorBlock(
            id: 'anc-main',
            codigo: 'ANC-01',
            x: 3,
            y: 1.5,
            rotation: 0,
            ativa: true,
          ),
          // Paredes internas fechando completamente [6, 12] x [2, 10]
          FixtureBlock(
            id: 'wall-top',
            x: 6,
            y: 2,
            width: 6,
            height: 0.25,
            rotation: 0,
            kind: FixtureKind.paredeInterna,
          ),
          FixtureBlock(
            id: 'wall-bottom',
            x: 6,
            y: 9.75,
            width: 6,
            height: 0.25,
            rotation: 0,
            kind: FixtureKind.paredeInterna,
          ),
          FixtureBlock(
            id: 'wall-left',
            x: 6,
            y: 2.25,
            width: 0.25,
            height: 7.5,
            rotation: 0,
            kind: FixtureKind.paredeInterna,
          ),
          FixtureBlock(
            id: 'wall-right',
            x: 11.75,
            y: 2.25,
            width: 0.25,
            height: 7.5,
            rotation: 0,
            kind: FixtureKind.paredeInterna,
          ),
          GondolaRunBlock(
            id: 'gond-trapped',
            x: 8,
            y: 5.5,
            length: 2,
            depth: 1,
            rotation: 0,
            corredor: 'C99',
            modulos: 2,
            lados: GondolaLados.esquerda,
          ),
          AnchorBlock(
            id: 'anc-trapped',
            codigo: 'ANC-99',
            x: 9,
            y: 4,
            rotation: 0,
            ativa: true,
          ),
        ],
      );

      final report = PlantaValidator.validate(sealed);
      expect(report.canPublish, isFalse);
      final codes = report.errors.map((e) => e.code).toSet();
      expect(codes, contains(ValidationIssueCode.unreachablePosicao));
      expect(codes, contains(ValidationIssueCode.unreachableAnchor));
    });

    test('emite alerta nao-bloqueante em ambar para corredores entre 0,90 m e 1,40 m', () {
      final doc = _buildValidBaseDocument();
      final tightButAllowed = doc.copyWith(
        blocks: [
          ...doc.blocks,
          const GondolaRunBlock(
            id: 'gond-tight',
            x: 3,
            y: 5.25, // gap = 5.25 - (3 + 1) = 1.25 m (entre 0.90 e 1.40)
            length: 6,
            depth: 1,
            rotation: 0,
            corredor: 'C02',
            modulos: 3,
            lados: GondolaLados.ambos,
          ),
        ],
      );

      final report = PlantaValidator.validate(tightButAllowed);
      expect(report.canPublish, isTrue);
      expect(report.errors, isEmpty);
      expect(
        report.warnings.map((w) => w.code),
        contains(ValidationIssueCode.narrowCorridorWarning),
      );
    });

    test('emite alerta nao-bloqueante em ambar para trecho acima de 15 m sem Ancora', () {
      const longStore = PlantaDocument(
        schemaVersion: 1,
        blocks: [
          WalkableBoundaryBlock(
            id: 'wb-long',
            x: 0,
            y: 0,
            width: 22,
            height: 4,
          ),
          OpeningBlock(
            id: 'open-long',
            x: 0.5,
            y: 0,
            width: 2,
            rotation: 0,
            kind: OpeningKind.entradaPrincipal,
          ),
          AnchorBlock(
            id: 'anc-start',
            codigo: 'ANC-01',
            x: 1,
            y: 2,
            rotation: 0,
            ativa: true,
          ),
        ],
      );

      final report = PlantaValidator.validate(longStore);
      expect(report.canPublish, isTrue);
      expect(report.errors, isEmpty);
      expect(
        report.warnings.map((w) => w.code),
        contains(ValidationIssueCode.longStretchWithoutAnchor),
      );
    });

    test('generateParallelAisles evita colocar Ancora dentro de gondola_run (larguraCorredor 1.75)', () {
      final doc = PlantaEngine.generateParallelAisles(
        larguraLoja: 16,
        profundidadeLoja: 20,
        quantidadeCorredores: 4,
        larguraCorredor: 1.75,
        profundidadeGondola: 1.0,
        modulosPorGondola: 3,
      );

      final report = PlantaValidator.validate(doc);
      expect(report.canPublish, isTrue);
      expect(report.errors, isEmpty);
    });

    test('ignora costura interna entre multiplos WalkableBoundaryBlock ao medir folga de parede', () {
      const joinedBoundaries = PlantaDocument(
        schemaVersion: 1,
        blocks: [
          WalkableBoundaryBlock(
            id: 'wb-left',
            x: 0,
            y: 0,
            width: 8,
            height: 10,
          ),
          WalkableBoundaryBlock(
            id: 'wb-right',
            x: 8,
            y: 0,
            width: 8,
            height: 10,
          ),
          OpeningBlock(
            id: 'open-1',
            x: 2,
            y: 0,
            width: 2.5,
            rotation: 0,
            kind: OpeningKind.entradaPrincipal,
          ),
          AnchorBlock(
            id: 'anc-1',
            codigo: 'ANC-01',
            x: 2,
            y: 2,
            rotation: 0,
            ativa: true,
          ),
          AnchorBlock(
            id: 'anc-2',
            codigo: 'ANC-02',
            x: 14,
            y: 2,
            rotation: 0,
            ativa: true,
          ),
          // Gondola a 0,50 m da costura x=8, mas com amplo espaco livre atraves de wb-right.
          GondolaRunBlock(
            id: 'gond-seam',
            x: 4.5,
            y: 3,
            length: 3,
            depth: 1,
            rotation: 0,
            corredor: 'C01',
            modulos: 2,
            lados: GondolaLados.ambos,
          ),
        ],
      );

      final report = PlantaValidator.validate(joinedBoundaries);
      expect(report.canPublish, isTrue);
      expect(report.errors, isEmpty);
      expect(report.warnings, isEmpty);
    });

    test('bloqueia obstaculo fora do perimetro, ausencia de perimetro e ausencia de entrada principal', () {
      final base = _buildValidBaseDocument();
      final outside = base.copyWith(
        blocks: [
          ...base.blocks,
          const FixtureBlock(
            id: 'fix-out',
            x: 11.5,
            y: 2,
            width: 2,
            height: 1,
            rotation: 0,
            kind: FixtureKind.caixa,
          ),
        ],
      );
      expect(
        PlantaValidator.validate(outside).errors.map((e) => e.code),
        contains(ValidationIssueCode.obstacleOutsideBoundary),
      );

      final noOpening = base.copyWith(
        blocks: base.blocks.where((b) => b is! OpeningBlock).toList(),
      );
      expect(
        PlantaValidator.validate(noOpening).errors.map((e) => e.code),
        contains(ValidationIssueCode.missingMainEntrance),
      );

      final noBoundary = base.copyWith(
        blocks: base.blocks.where((b) => b is! WalkableBoundaryBlock).toList(),
      );
      expect(
        PlantaValidator.validate(noBoundary).errors.map((e) => e.code),
        contains(ValidationIssueCode.missingWalkableBoundary),
      );
    });

    test('gera Posicaos corretas para GondolaRunBlock em rotacoes 180 e 270 graus', () {
      const doc180 = PlantaDocument(
        schemaVersion: 1,
        blocks: [
          GondolaRunBlock(
            id: 'g180',
            x: 4,
            y: 4,
            length: 4,
            depth: 1,
            rotation: 180,
            corredor: 'C18',
            modulos: 2,
            lados: GondolaLados.esquerda,
          ),
          GondolaRunBlock(
            id: 'g270',
            x: 10,
            y: 2,
            length: 4,
            depth: 1,
            rotation: 270,
            corredor: 'C27',
            modulos: 2,
            lados: GondolaLados.direita,
          ),
        ],
      );
      final posicoes = PlantaEngine.generatePosicoes(doc180);
      final p180 = posicoes.firstWhere((p) => p.gondolaId == 'g180');
      // rot=180 (-X): esquerda = face inferior y = 5.0, parada y = 5.5
      expect(p180.ponto.x, 7.0);
      expect(p180.ponto.y, 5.0);
      expect(p180.parada.y, 5.5);

      final p270 = posicoes.firstWhere((p) => p.gondolaId == 'g270');
      // rot=270 (-Y): module 1 em [4..6] -> centro y=5, direita = face leste x = 11.0, parada x = 11.5
      expect(p270.ponto.x, 11.0);
      expect(p270.parada.x, 11.5);
      expect(p270.ponto.y, 5.0);
    });

    test('permite limpar campos opcionais label, secaoId e corHex via copyWith', () {
      const wb = WalkableBoundaryBlock(
        id: 'wb-c',
        x: 0,
        y: 0,
        width: 10,
        height: 8,
        label: 'Salao',
      );
      expect(wb.copyWith(clearLabel: true).label, isNull);

      const opening = OpeningBlock(
        id: 'op-c',
        x: 1,
        y: 0,
        width: 2,
        rotation: 0,
        kind: OpeningKind.entradaPrincipal,
        label: 'Porta',
      );
      expect(opening.copyWith(clearLabel: true).label, isNull);

      const gondola = GondolaRunBlock(
        id: 'g-c',
        x: 2,
        y: 2,
        length: 3,
        depth: 1,
        rotation: 0,
        corredor: 'C01',
        modulos: 2,
        lados: GondolaLados.ambos,
        secaoId: 'sec-1',
      );
      expect(gondola.copyWith(clearSecaoId: true).secaoId, isNull);

      const fix = FixtureBlock(
        id: 'f-c',
        x: 2,
        y: 5,
        width: 1,
        height: 1,
        rotation: 0,
        kind: FixtureKind.ilha,
        label: 'Ilha',
      );
      expect(fix.copyWith(clearLabel: true).label, isNull);

      const sec = SectionBlock(
        id: 's-c',
        x: 1,
        y: 1,
        width: 4,
        height: 4,
        nome: 'Secao',
        corHex: '#AABBCC',
      );
      expect(sec.copyWith(clearCorHex: true).corHex, isNull);
    });
  });
}
