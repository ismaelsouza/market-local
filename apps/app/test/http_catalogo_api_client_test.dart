import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wayfinder_app/catalogo/catalogo_api_client.dart';
import 'package:wayfinder_app/catalogo/catalogo_models.dart';
import 'package:wayfinder_app/shared/api_http_client.dart';

Map<String, dynamic> _sampleProdutoJson({
  String id = 'prod-1',
  String codigo = 'COD-001',
  String nome = 'Cafe 500g',
  String? fotoUrl,
  String? miniaturaUrl,
}) {
  return {
    'id': id,
    'rede_id': 'rede-1',
    'codigo_interno': codigo,
    'nome': nome,
    'marca': 'Pilao',
    'categoria': 'Mercearia',
    'sinonimos': ['cafe tradicional'],
    'eans': ['7891000100103'],
    'foto_url': fotoUrl,
    'miniatura_url': miniaturaUrl,
    'disponivel': true,
    'created_at': '2026-11-29T02:00:00.000Z',
    'updated_at': '2026-11-29T02:00:00.000Z',
  };
}

void main() {
  test('HttpCatalogoApiClient envia contratos REST de catalogo, foto e CSV', () async {
    final calls = <String>[];
    final mockHttp = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}${request.url.hasQuery ? '?${request.url.query}' : ''}');
      expect(request.headers['Authorization'], 'Bearer tok-cat');

      if (request.method == 'GET' && request.url.path == '/catalogo/produtos') {
        return http.Response(
          jsonEncode({
            'produtos': [_sampleProdutoJson()],
          }),
          200,
        );
      }

      if (request.method == 'POST' && request.url.path == '/catalogo/produtos') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['codigo_interno'] == 'DUP-1') {
          return http.Response(
            jsonEncode({
              'error': 'codigo_interno duplicado na Rede.',
              'code': 'DUPLICATE_CODIGO_INTERNO',
            }),
            409,
          );
        }
        return http.Response(
          jsonEncode(
            _sampleProdutoJson(
              codigo: body['codigo_interno'] as String,
              nome: body['nome'] as String,
            ),
          ),
          201,
        );
      }

      if (request.method == 'PUT' &&
          request.url.path == '/catalogo/produtos/prod-1') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode(
            _sampleProdutoJson(
              codigo: body['codigo_interno'] as String,
              nome: body['nome'] as String,
            ),
          ),
          200,
        );
      }

      if (request.method == 'POST' &&
          request.url.path == '/catalogo/produtos/prod-1/foto') {
        return http.Response(
          jsonEncode(
            _sampleProdutoJson(
              fotoUrl: '/catalogo/produtos/prod-1/foto/original',
              miniaturaUrl: '/catalogo/produtos/prod-1/foto/miniatura',
            ),
          ),
          200,
        );
      }

      if (request.method == 'GET' &&
          request.url.path == '/catalogo/produtos/csv/modelo') {
        return http.Response(
          'codigo_interno,nome,marca,categoria,eans,sinonimos\n',
          200,
          headers: {'content-type': 'text/csv; charset=utf-8'},
        );
      }

      if (request.method == 'POST' &&
          request.url.path == '/catalogo/produtos/csv/preview') {
        return http.Response(
          jsonEncode({
            'total_rows': 2,
            'valid_count': 1,
            'error_count': 1,
            'errors': [
              {'line': 3, 'reason': 'codigo_interno obrigatorio'},
            ],
            'preview_rows': [
              {
                'line': 2,
                'codigo_interno': 'COD-10',
                'nome': 'Arroz 5kg',
                'marca': 'Tio Joao',
                'categoria': 'Graos',
                'eans': ['7891234567895'],
                'sinonimos': ['arroz branco'],
              },
            ],
          }),
          200,
        );
      }

      if (request.method == 'POST' &&
          request.url.path == '/catalogo/produtos/csv/confirmar') {
        return http.Response(
          jsonEncode({
            'imported_count': 1,
            'created_count': 1,
            'updated_count': 0,
          }),
          200,
        );
      }

      return http.Response(jsonEncode({'error': 'Nao encontrado'}), 404);
    });

    final client = HttpCatalogoApiClient(
      baseUrl: 'http://127.0.0.1:3333',
      httpClient: mockHttp,
    );

    final list = await client.listProdutos(accessToken: 'tok-cat', query: 'cafe');
    expect(list.single.codigoInterno, 'COD-001');

    final created = await client.createProduto(
      accessToken: 'tok-cat',
      draft: const ProdutoDraftInput(
        codigoInterno: 'COD-002',
        nome: 'Acucar 1kg',
        eans: ['7891000200203'],
        sinonimos: ['acucar cristal'],
      ),
    );
    expect(created.codigoInterno, 'COD-002');

    await expectLater(
      client.createProduto(
        accessToken: 'tok-cat',
        draft: const ProdutoDraftInput(
          codigoInterno: 'DUP-1',
          nome: 'Duplicado',
          eans: [],
          sinonimos: [],
        ),
      ),
      throwsA(
        isA<ApiException>().having((e) => e.statusCode, 'statusCode', 409),
      ),
    );

    final updated = await client.updateProduto(
      accessToken: 'tok-cat',
      produtoId: 'prod-1',
      draft: const ProdutoDraftInput(
        codigoInterno: 'COD-001',
        nome: 'Cafe Extra Forte',
        eans: ['7891000100103'],
        sinonimos: ['cafe forte'],
      ),
    );
    expect(updated.nome, 'Cafe Extra Forte');

    final withPhoto = await client.uploadFoto(
      accessToken: 'tok-cat',
      produtoId: 'prod-1',
      fileName: 'cafe.png',
      contentType: 'image/png',
      bytes: Uint8List.fromList([1, 2, 3]),
    );
    expect(withPhoto.miniaturaUrl, '/catalogo/produtos/prod-1/foto/miniatura');

    final template = await client.downloadCsvTemplate(accessToken: 'tok-cat');
    expect(template.contentType, contains('text/csv'));

    final preview = await client.previewCsv(
      accessToken: 'tok-cat',
      csvContent: 'codigo_interno,nome\n',
    );
    expect(preview.errorCount, 1);
    expect(preview.errors.single.line, 3);

    final confirmed = await client.confirmCsv(
      accessToken: 'tok-cat',
      csvContent: 'codigo_interno,nome\nCOD-10,Arroz 5kg\n',
    );
    expect(confirmed.createdCount, 1);
    expect(calls, contains('GET /catalogo/produtos?q=cafe'));
  });
}
