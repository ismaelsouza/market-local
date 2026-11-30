import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wayfinder_app/alocacoes/alocacoes_api_client.dart';
import 'package:wayfinder_app/alocacoes/alocacoes_models.dart';

Map<String, dynamic> _sampleAlocacaoJson({
  String id = 'aloc-1',
  String tipo = 'principal',
  String? dica = 'altura dos olhos',
}) {
  return {
    'id': id,
    'planta_id': 'p1',
    'posicao_id': 'gond-1:esquerda:1',
    'posicao_codigo': 'C01-E01',
    'corredor': 'C01',
    'lado': 'esquerda',
    'produto_id': 'prod-1',
    'tipo': tipo,
    'dica': dica,
    'updated_at': '2026-11-29T08:00:00.000Z',
  };
}

Map<String, dynamic> _sampleWorkspaceJson({
  int versaoCatalogo = 1,
  bool disponivel = true,
  List<Map<String, dynamic>>? alocacoes,
}) {
  return {
    'loja_id': 'l1',
    'versao_catalogo': versaoCatalogo,
    'versao_planta': 2,
    'posicoes': [
      {
        'id': 'gond-1:esquerda:1',
        'codigo': 'C01-E01',
        'corredor': 'C01',
        'lado': 'esquerda',
        'secao_id': null,
      },
    ],
    'produtos': [
      {
        'id': 'prod-1',
        'rede_id': 'rede-1',
        'codigo_interno': 'COD-01',
        'nome': 'Cafe 500g',
        'marca': 'Pilao',
        'categoria': 'Mercearia',
        'sinonimos': ['cafe em po'],
        'eans': ['7891000100103'],
        'foto_url': null,
        'miniatura_url': null,
        'disponivel_na_loja': disponivel,
        'alocacoes': alocacoes ?? [_sampleAlocacaoJson()],
      },
    ],
    'versoes': [
      {
        'id': 'cv-1',
        'loja_id': 'l1',
        'versao_catalogo': versaoCatalogo,
        'publicada_por': 'u1',
        'publicada_em': '2026-11-29T08:00:00.000Z',
      },
    ],
  };
}

void main() {
  test('HttpAlocacoesApiClient envia contratos REST de catalogo da Loja, EAN, Alocacoes, CSV e rollback', () async {
    final calls = <String>[];
    final mockHttp = MockClient((request) async {
      calls.add(
        '${request.method} ${request.url.path}${request.url.hasQuery ? '?${request.url.query}' : ''}',
      );
      expect(request.headers['Authorization'], 'Bearer tok-aloc');

      if (request.method == 'GET' && request.url.path == '/lojas/l1/catalogo') {
        return http.Response(jsonEncode(_sampleWorkspaceJson()), 200);
      }

      if (request.method == 'GET' &&
          request.url.path == '/lojas/l1/catalogo/por-ean/7891000100103') {
        return http.Response(
          jsonEncode({
            'loja_id': 'l1',
            'versao_catalogo': 1,
            'produto': (_sampleWorkspaceJson()['produtos'] as List<dynamic>).first,
            'disponivel_na_loja': true,
            'alocacoes': [_sampleAlocacaoJson()],
          }),
          200,
        );
      }

      if (request.method == 'GET' &&
          request.url.path == '/lojas/l1/catalogo/por-ean/0000000000000') {
        return http.Response(
          jsonEncode({'error': 'Nao encontrado'}),
          404,
        );
      }

      if (request.method == 'PUT' &&
          request.url.path ==
              '/lojas/l1/catalogo/produtos/prod-1/disponibilidade') {
        expect(jsonDecode(request.body), {'disponivel': false});
        return http.Response(
          jsonEncode({
            'loja_id': 'l1',
            'produto_id': 'prod-1',
            'disponivel_na_loja': false,
            'versao_catalogo': 2,
            'versao_planta': 2,
            'versoes': _sampleWorkspaceJson(versaoCatalogo: 2)['versoes'],
          }),
          200,
        );
      }

      if (request.method == 'POST' && request.url.path == '/lojas/l1/alocacoes') {
        expect(jsonDecode(request.body), {
          'produto_id': 'prod-1',
          'posicao_id': 'gond-1:esquerda:1',
          'tipo': 'secundaria',
          'dica': 'altura dos olhos',
        });
        return http.Response(
          jsonEncode({
            'alocacao': _sampleAlocacaoJson(tipo: 'secundaria'),
            'versao_catalogo': 3,
            'versao_planta': 2,
            'versoes': _sampleWorkspaceJson(versaoCatalogo: 3)['versoes'],
          }),
          201,
        );
      }

      if (request.method == 'PUT' &&
          request.url.path == '/lojas/l1/alocacoes/aloc-1') {
        expect(jsonDecode(request.body), {
          'tipo': 'principal',
          'dica': 'nova dica',
        });
        return http.Response(
          jsonEncode({
            'alocacao': _sampleAlocacaoJson(dica: 'nova dica'),
            'versao_catalogo': 4,
            'versao_planta': 2,
            'versoes': _sampleWorkspaceJson(versaoCatalogo: 4)['versoes'],
          }),
          200,
        );
      }

      if (request.method == 'DELETE' &&
          request.url.path == '/lojas/l1/alocacoes/aloc-1') {
        return http.Response(
          jsonEncode({
            'deleted_id': 'aloc-1',
            'versao_catalogo': 5,
            'versao_planta': 2,
            'versoes': _sampleWorkspaceJson(versaoCatalogo: 5)['versoes'],
          }),
          200,
        );
      }

      if (request.method == 'GET' &&
          request.url.path == '/lojas/l1/alocacoes/csv/modelo') {
        return http.Response(
          'codigo_interno,disponivel,posicao_codigo,tipo,dica\n',
          200,
          headers: {'content-type': 'text/csv; charset=utf-8'},
        );
      }

      if (request.method == 'POST' &&
          request.url.path == '/lojas/l1/alocacoes/csv/preview') {
        expect(jsonDecode(request.body), {
          'csv_content': 'codigo_interno,disponivel\n',
        });
        return http.Response(
          jsonEncode({
            'total_rows': 1,
            'valid_count': 0,
            'error_count': 1,
            'errors': [
              {'line': 2, 'reason': "Posicao 'C99-X99' nao existe"},
            ],
            'preview_rows': [],
          }),
          200,
        );
      }

      if (request.method == 'POST' &&
          request.url.path == '/lojas/l1/alocacoes/csv/confirmar') {
        expect(jsonDecode(request.body), {
          'csv_content': 'codigo_interno,disponivel\nCOD-01,true\n',
        });
        return http.Response(
          jsonEncode({
            'imported_count': 1,
            'versao_catalogo': 6,
            'versao_planta': 2,
            'versoes': _sampleWorkspaceJson(versaoCatalogo: 6)['versoes'],
          }),
          200,
        );
      }

      if (request.method == 'POST' &&
          request.url.path == '/lojas/l1/catalogo/rollback/3') {
        return http.Response(
          jsonEncode({
            ..._sampleWorkspaceJson(versaoCatalogo: 7),
            'versao_restaurada_de': 3,
          }),
          200,
        );
      }

      return http.Response(jsonEncode({'error': 'Nao encontrado'}), 404);
    });

    final client = HttpAlocacoesApiClient(
      baseUrl: 'http://127.0.0.1:3333',
      httpClient: mockHttp,
    );

    final ws = await client.getLojaCatalogo(
      accessToken: 'tok-aloc',
      lojaId: 'l1',
      query: 'cafe',
    );
    expect(ws.versaoCatalogo, 1);
    expect(ws.produtos.single.codigoInterno, 'COD-01');
    expect(ws.posicoes.single.codigo, 'C01-E01');

    final found = await client.findProdutoByEan(
      accessToken: 'tok-aloc',
      lojaId: 'l1',
      ean: '7891000100103',
    );
    expect(found?.produto.id, 'prod-1');
    expect(found?.alocacoes.length, 1);

    final missing = await client.findProdutoByEan(
      accessToken: 'tok-aloc',
      lojaId: 'l1',
      ean: '0000000000000',
    );
    expect(missing, isNull);

    final toggled = await client.setDisponibilidade(
      accessToken: 'tok-aloc',
      lojaId: 'l1',
      produtoId: 'prod-1',
      disponivel: false,
    );
    expect(toggled.versaoCatalogo, 2);
    expect(toggled.disponivelNaLoja, false);

    final created = await client.upsertAlocacao(
      accessToken: 'tok-aloc',
      lojaId: 'l1',
      produtoId: 'prod-1',
      posicaoId: 'gond-1:esquerda:1',
      tipo: AlocacaoTipo.secundaria,
      dica: 'altura dos olhos',
    );
    expect(created.versaoCatalogo, 3);

    final updated = await client.updateAlocacao(
      accessToken: 'tok-aloc',
      lojaId: 'l1',
      alocacaoId: 'aloc-1',
      tipo: AlocacaoTipo.principal,
      dica: 'nova dica',
    );
    expect(updated.alocacao.dica, 'nova dica');

    final deleted = await client.deleteAlocacao(
      accessToken: 'tok-aloc',
      lojaId: 'l1',
      alocacaoId: 'aloc-1',
    );
    expect(deleted.versaoCatalogo, 5);

    final template = await client.downloadCsvTemplate(
      accessToken: 'tok-aloc',
      lojaId: 'l1',
    );
    expect(template.contentType, contains('text/csv'));

    final preview = await client.previewCsv(
      accessToken: 'tok-aloc',
      lojaId: 'l1',
      csvContent: 'codigo_interno,disponivel\n',
    );
    expect(preview.errorCount, 1);

    final confirmed = await client.confirmCsv(
      accessToken: 'tok-aloc',
      lojaId: 'l1',
      csvContent: 'codigo_interno,disponivel\nCOD-01,true\n',
    );
    expect(confirmed.versaoCatalogo, 6);

    final rolledBack = await client.rollbackCatalogo(
      accessToken: 'tok-aloc',
      lojaId: 'l1',
      versao: 3,
    );
    expect(rolledBack.versaoCatalogo, 7);
    expect(calls, contains('GET /lojas/l1/catalogo?q=cafe'));
  });

  test('HttpAlocacoesApiClient propaga envelope 422 de erro CSV com line e reason', () async {
    final mockHttp = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'error': 'CSV contem erros de validacao.',
          'code': 'CSV_VALIDATION_FAILED',
          'errors': [
            {'line': 2, 'reason': "Posicao 'C99-X99' nao existe na Planta"},
          ],
        }),
        422,
      );
    });

    final client = HttpAlocacoesApiClient(
      baseUrl: 'http://127.0.0.1:3333',
      httpClient: mockHttp,
    );

    await expectLater(
      client.confirmCsv(
        accessToken: 'tok-aloc',
        lojaId: 'l1',
        csvContent: 'codigo_interno,disponivel,posicao_codigo,tipo,dica\nCOD-01,true,C99-X99,principal,\n',
      ),
      throwsA(
        isA<AlocacoesApiException>()
            .having((e) => e.statusCode, 'statusCode', 422)
            .having((e) => e.code, 'code', 'CSV_VALIDATION_FAILED')
            .having((e) => e.errors.length, 'errors.length', 1)
            .having((e) => e.errors.single.line, 'errors.single.line', 2)
            .having(
              (e) => e.errors.single.reason,
              'errors.single.reason',
              "Posicao 'C99-X99' nao existe na Planta",
            ),
      ),
    );
  });
}
