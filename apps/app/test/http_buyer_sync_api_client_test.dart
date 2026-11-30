import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wayfinder_app/offline/buyer_models.dart';
import 'package:wayfinder_app/offline/buyer_sync_api_client.dart';

void main() {
  test('HttpBuyerSyncApiClient consulta /stores, /manifest e decodifica snapshots gzip de /planta e /catalogo', () async {
    final seenRequests = <String>[];
    final plantaPayload = {
      'loja_id': 'loja-1',
      'rede_id': 'rede-1',
      'versao_planta': 2,
      'hash_planta': 'a' * 64,
      'georreferenciamento': {
        'latitude': -23.55,
        'longitude': -46.63,
        'azimute': 90.0,
      },
      'documento': {
        'schema_version': 1,
        'blocks': [
          {
            'id': 'wb-1',
            'type': 'walkable_boundary',
            'x': 0.0,
            'y': 0.0,
            'width': 12.0,
            'height': 10.0,
          },
        ],
      },
      'posicoes': [
        {
          'id': 'gond-1:esquerda:1',
          'gondola_id': 'gond-1',
          'codigo': 'C01-E01',
          'corredor': 'C01',
          'lado': 'esquerda',
          'secao_id': 'sec-1',
          'secao_nome': 'Mercearia',
          'x': 3.0,
          'y': 3.5,
          'parada_x': 2.5,
          'parada_y': 3.5,
        },
      ],
    };

    final catalogoPayload = {
      'loja_id': 'loja-1',
      'rede_id': 'rede-1',
      'versao_catalogo': 4,
      'versao_planta': 2,
      'produtos': [
        {
          'id': 'prod-1',
          'codigo_interno': 'COD-01',
          'nome': 'Café Torrado 500g',
          'marca': 'Pilão',
          'categoria': 'Mercearia',
          'sinonimos': ['cafe em po'],
          'eans': ['7891000100103'],
          'foto_url': '/stores/loja-1/produtos/prod-1/foto/original',
          'miniatura_url': '/stores/loja-1/produtos/prod-1/foto/miniatura',
          'alocacoes': [
            {
              'id': 'aloc-1',
              'posicao_id': 'gond-1:esquerda:1',
              'posicao_codigo': 'C01-E01',
              'corredor': 'C01',
              'lado': 'esquerda',
              'secao_id': 'sec-1',
              'secao_nome': 'Mercearia',
              'tipo': 'principal',
              'dica': 'altura dos olhos',
            },
          ],
        },
      ],
    };

    final mockClient = MockClient((request) async {
      seenRequests.add(
        '${request.method} ${request.url.path}${request.url.hasQuery ? '?${request.url.query}' : ''}',
      );

      if (request.url.path == '/stores') {
        return http.Response(
          jsonEncode({
            'stores': [
              {
                'loja_id': 'loja-1',
                'rede_id': 'rede-1',
                'rede_nome': 'Rede Horizonte',
                'rede_slug': 'rede-horizonte',
                'loja_codigo': 'LJ-01',
                'loja_nome': 'Centro',
                'latitude': -23.55,
                'longitude': -46.63,
                'versao_planta': 2,
                'versao_catalogo': 4,
                'distance_meters': 18.4,
              },
            ],
          }),
          200,
        );
      }

      if (request.url.path == '/stores/loja-1/manifest') {
        return http.Response(
          jsonEncode({
            'loja_id': 'loja-1',
            'rede_id': 'rede-1',
            'rede_nome': 'Rede Horizonte',
            'rede_slug': 'rede-horizonte',
            'loja_codigo': 'LJ-01',
            'loja_nome': 'Centro',
            'latitude': -23.55,
            'longitude': -46.63,
            'versao_planta': 2,
            'versao_catalogo': 4,
            'hash_planta': 'a' * 64,
            'updated_at': '2026-11-30T02:00:00.000Z',
          }),
          200,
        );
      }

      if (request.url.path == '/stores/loja-1/planta') {
        expect(request.headers['Accept-Encoding'], contains('gzip'));
        final gz = gzip.encode(utf8.encode(jsonEncode(plantaPayload)));
        return http.Response.bytes(
          gz,
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'content-encoding': 'gzip',
          },
        );
      }

      if (request.url.path == '/stores/loja-1/catalogo') {
        expect(request.headers['Accept-Encoding'], contains('gzip'));
        final gz = gzip.encode(utf8.encode(jsonEncode(catalogoPayload)));
        return http.Response.bytes(
          gz,
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'content-encoding': 'gzip',
          },
        );
      }

      if (request.url.path == '/stores/loja-1/produtos/prod-1/foto/miniatura') {
        return http.Response.bytes(
          Uint8List.fromList([82, 73, 70, 70, 1, 2, 3, 4]),
          200,
          headers: {'content-type': 'image/webp'},
        );
      }

      if (request.method == 'POST' && request.url.path == '/stores/loja-1/events') {
        final decoded = jsonDecode(request.body) as Map<String, dynamic>;
        final events = decoded['events'] as List<dynamic>;
        expect(events, hasLength(1));
        return http.Response(
          jsonEncode({
            'accepted': 1,
            'duplicates': 0,
            'rejected': 0,
            'processed_keys': ['k-1'],
          }),
          200,
        );
      }

      return http.Response('not found', 404);
    });

    final client = HttpBuyerSyncApiClient(
      baseUrl: 'http://127.0.0.1:3333',
      httpClient: mockClient,
    );

    final stores = await client.listStores(lat: -23.55, lon: -46.63, query: 'Centro');
    expect(stores, hasLength(1));
    expect(stores.single.distanceMeters, closeTo(18.4, 0.01));

    final manifest = await client.getManifest(lojaId: 'loja-1');
    expect(manifest.versaoPlanta, 2);
    expect(manifest.versaoCatalogo, 4);

    final planta = await client.getPlantaSnapshot(lojaId: 'loja-1');
    expect(planta.posicoes.single.secaoNome, 'Mercearia');

    final catalogo = await client.getCatalogoSnapshot(lojaId: 'loja-1');
    expect(catalogo.produtos.single.nome, 'Café Torrado 500g');
    expect(catalogo.produtos.single.alocacoes.single.dica, 'altura dos olhos');

    final media = await client.downloadMedia(
      relativeOrAbsoluteUrl: '/stores/loja-1/produtos/prod-1/foto/miniatura',
    );
    expect(media.contentType, 'image/webp');
    expect(media.bytes, hasLength(8));

    final outboxRes = await client.sendOutboxEvents(
      lojaId: 'loja-1',
      events: [
        OutboxEventRecord(
          idempotencyKey: 'k-1',
          lojaId: 'loja-1',
          tipo: OutboxEventType.avisarLojaMapear,
          produtoId: 'prod-1',
          occurredAt: DateTime.utc(2026, 11, 30, 3, 0, 0),
        ),
      ],
    );
    expect(outboxRes.accepted, 1);
    expect(outboxRes.processedKeys, ['k-1']);
    expect(seenRequests.first, contains('/stores?'));
  });
}
