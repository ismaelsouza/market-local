import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:planta_core/planta_core.dart';
import 'package:wayfinder_app/planta_editor/planta_api_client.dart';
import 'package:wayfinder_app/shared/api_http_client.dart';

Map<String, dynamic> _samplePlantaJson({int versaoPlanta = 1}) {
  return {
    'id': 'p1',
    'loja_id': 'l1',
    'nome': 'Terreo',
    'andar': 0,
    'ordem': 0,
    'ativa': true,
    'versao_planta': versaoPlanta,
    'georreferenciamento': {
      'latitude': -1.45,
      'longitude': -48.50,
      'azimute': 30.0,
    },
    'referencia_fundo': null,
    'rascunho': const PlantaDocument(
      schemaVersion: 1,
      blocks: [
        WalkableBoundaryBlock(id: 'wb-1', x: 0, y: 0, width: 12, height: 10),
        OpeningBlock(
          id: 'open-1',
          x: 4,
          y: 0,
          width: 2.5,
          rotation: 0,
          kind: OpeningKind.entradaPrincipal,
        ),
        AnchorBlock(
          id: 'anc-1',
          codigo: 'ANC-01',
          x: 5,
          y: 1.5,
          rotation: 0,
          ativa: true,
        ),
      ],
    ).toJson(),
    'updated_at': '2026-11-28T12:00:00.000Z',
    'created_at': '2026-11-28T11:00:00.000Z',
  };
}

void main() {
  test('HttpPlantaApiClient envia contratos REST de rascunho, impacto, upload, publicacao e rollback', () async {
    final calls = <String>[];
    final mockHttp = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      expect(request.headers['Authorization'], 'Bearer tok-1');

      if (request.method == 'GET' && request.url.path == '/lojas/l1/planta') {
        return http.Response(
          jsonEncode({
            'planta': _samplePlantaJson(versaoPlanta: 2),
            'versoes': [
              {
                'id': 'v2',
                'planta_id': 'p1',
                'versao_planta': 2,
                'publicada_por': 'u1',
                'publicada_em': '2026-11-28T12:00:00.000Z',
              },
            ],
          }),
          200,
        );
      }

      if (request.method == 'PUT' &&
          request.url.path == '/lojas/l1/planta/rascunho') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['confirmar_remocao_posicoes'] != true) {
          return http.Response(
            jsonEncode({
              'error': 'Confirmacao necessaria',
              'code': 'POSICAO_REMOVAL_CONFIRMATION_REQUIRED',
              'impacted_produtos_count': 4,
              'removed_posicao_ids': ['g1:esquerda:1'],
            }),
            409,
          );
        }
        return http.Response(
          jsonEncode({
            'planta': _samplePlantaJson(versaoPlanta: 2),
            'removed_alocacoes_produtos_count': 4,
            'retired_anchor_codes': ['ANC-08'],
          }),
          200,
        );
      }

      if (request.method == 'POST' &&
          request.url.path == '/lojas/l1/planta/posicoes/impacto') {
        return http.Response(
          jsonEncode({
            'impacted_produtos_count': 3,
            'posicao_ids': ['g1:esquerda:2'],
          }),
          200,
        );
      }

      if (request.method == 'POST' &&
          request.url.path == '/lojas/l1/planta/referencia-fundo') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['file_name'], 'planta.png');
        return http.Response(
          jsonEncode({
            'storage_key': 'lojas/l1/referencia-fundo/abc.png',
            'file_name': 'planta.png',
            'content_type': 'image/png',
            'size_bytes': 4,
          }),
          201,
        );
      }

      if (request.method == 'GET' &&
          request.url.path == '/lojas/l1/planta/referencia-fundo') {
        return http.Response.bytes(
          [137, 80, 78, 71],
          200,
          headers: {'content-type': 'image/png'},
        );
      }

      if (request.method == 'POST' &&
          request.url.path == '/lojas/l1/planta/publicar') {
        return http.Response(
          jsonEncode({
            'error': 'Bloqueios topologicos',
            'code': 'PLANTA_VALIDATION_FAILED',
          }),
          422,
        );
      }

      if (request.method == 'POST' &&
          request.url.path == '/lojas/l1/planta/rollback/2') {
        return http.Response(
          jsonEncode({
            'planta': _samplePlantaJson(versaoPlanta: 5),
            'versao_restaurada_de': 2,
            'versoes': [
              {
                'id': 'v5',
                'planta_id': 'p1',
                'versao_planta': 5,
                'publicada_por': 'u1',
                'publicada_em': '2026-11-28T13:00:00.000Z',
              },
            ],
            'retired_anchor_codes': ['ANC-09'],
          }),
          200,
        );
      }

      if (request.method == 'POST' &&
          request.url.path == '/lojas/l1/planta/ancoras/anc-1/desativar') {
        return http.Response(
          jsonEncode({
            'planta': _samplePlantaJson(versaoPlanta: 5),
            'retired_anchor_codes': ['ANC-01', 'ANC-09'],
          }),
          200,
        );
      }

      if (request.method == 'GET' &&
          request.url.path == '/lojas/l1/planta/ancoras/pdf') {
        return http.Response.bytes(
          Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
          200,
          headers: {'content-type': 'application/pdf'},
        );
      }

      if (request.method == 'GET' &&
          request.url.path == '/lojas/l1/cartaz-entrada/pdf') {
        return http.Response.bytes(
          Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D]),
          200,
          headers: {'content-type': 'application/pdf'},
        );
      }

      return http.Response(jsonEncode({'error': 'Nao encontrado'}), 404);
    });

    final client = HttpPlantaApiClient(
      baseUrl: 'http://127.0.0.1:3333',
      httpClient: mockHttp,
    );

    final workspace = await client.getActivePlanta(
      accessToken: 'tok-1',
      lojaId: 'l1',
    );
    expect(workspace.planta?.versaoPlanta, 2);
    expect(workspace.versoes.single.versaoPlanta, 2);

    final impact = await client.checkPosicoesImpact(
      accessToken: 'tok-1',
      lojaId: 'l1',
      posicaoIds: const ['g1:esquerda:2'],
    );
    expect(impact.impactedProdutosCount, 3);

    final doc = PlantaDocument.fromJson(
      _samplePlantaJson()['rascunho'] as Map<String, dynamic>,
    );

    await expectLater(
      client.saveDraft(
        accessToken: 'tok-1',
        lojaId: 'l1',
        rascunho: doc,
      ),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 409)
            .having((e) => e.impactedProdutosCount, 'impactedProdutosCount', 4),
      ),
    );

    final saved = await client.saveDraft(
      accessToken: 'tok-1',
      lojaId: 'l1',
      rascunho: doc,
      confirmarRemocaoPosicoes: true,
    );
    expect(saved.planta.versaoPlanta, 2);
    expect(saved.retiredAnchorCodes, ['ANC-08']);

    final uploaded = await client.uploadReferenceBackground(
      accessToken: 'tok-1',
      lojaId: 'l1',
      fileName: 'planta.png',
      contentType: 'image/png',
      bytes: Uint8List.fromList([1, 2, 3, 4]),
    );
    expect(uploaded.storageKey, 'lojas/l1/referencia-fundo/abc.png');

    final downloaded = await client.downloadReferenceBackground(
      accessToken: 'tok-1',
      lojaId: 'l1',
    );
    expect(downloaded?.contentType, 'image/png');
    expect(downloaded?.bytes, Uint8List.fromList([137, 80, 78, 71]));

    await expectLater(
      client.publishPlanta(accessToken: 'tok-1', lojaId: 'l1'),
      throwsA(
        isA<ApiException>().having((e) => e.statusCode, 'statusCode', 422),
      ),
    );

    final rolledBack = await client.rollbackToVersion(
      accessToken: 'tok-1',
      lojaId: 'l1',
      versao: 2,
    );
    expect(rolledBack.planta?.versaoPlanta, 5);
    expect(rolledBack.retiredAnchorCodes, ['ANC-09']);

    final deactivated = await client.deactivateAnchor(
      accessToken: 'tok-1',
      lojaId: 'l1',
      anchorId: 'anc-1',
    );
    expect(deactivated.planta.versaoPlanta, 5);
    expect(deactivated.retiredAnchorCodes, ['ANC-01', 'ANC-09']);

    final anchorsPdf = await client.downloadAnchorsPdf(
      accessToken: 'tok-1',
      lojaId: 'l1',
      anchorIds: const ['anc-1'],
    );
    expect(anchorsPdf.contentType, 'application/pdf');
    expect(anchorsPdf.bytes, Uint8List.fromList([0x25, 0x50, 0x44, 0x46]));

    final posterPdf = await client.downloadEntryPosterPdf(
      accessToken: 'tok-1',
      lojaId: 'l1',
    );
    expect(posterPdf.contentType, 'application/pdf');
    expect(posterPdf.bytes, Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D]));
    expect(calls.length, 11);
  });
}
