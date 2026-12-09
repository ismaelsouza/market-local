import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wayfinder_app/demandas/demandas_api_client.dart';
import 'package:wayfinder_app/shared/api_http_client.dart';

void main() {
  test('HttpDemandasApiClient consulta GET /lojas/:lojaId/demandas/sem-localizacao e propaga erros', () async {
    final mockHttp = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer tok-dem');
      if (request.method == 'GET' &&
          request.url.path == '/lojas/loja-1/demandas/sem-localizacao') {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'loja_id': 'loja-1',
              'demandas': [
                {
                  'produto_id': 'prod-pap',
                  'codigo_interno': 'COD-PAP',
                  'nome': 'Páprica Defumada 50g',
                  'marca': 'Kitano',
                  'categoria': 'Especiarias',
                  'avisar_loja_count': 4,
                  'busca_sem_alocacao_count': 2,
                  'total_demandas': 6,
                  'ultima_demanda_em': '2026-11-30T03:00:00.000Z',
                },
              ],
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response(jsonEncode({'error': 'Sem permissao'}), 403);
    });

    final client = HttpDemandasApiClient(
      baseUrl: 'http://127.0.0.1:3333',
      httpClient: mockHttp,
    );

    final list = await client.listMaisProcuradosSemLocalizacao(
      accessToken: 'tok-dem',
      lojaId: 'loja-1',
    );
    expect(list, hasLength(1));
    expect(list.single.produtoId, 'prod-pap');
    expect(list.single.avisarLojaCount, 4);
    expect(list.single.totalDemandas, 6);

    await expectLater(
      client.listMaisProcuradosSemLocalizacao(
        accessToken: 'tok-dem',
        lojaId: 'loja-outra',
      ),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 403),
      ),
    );
  });
}
