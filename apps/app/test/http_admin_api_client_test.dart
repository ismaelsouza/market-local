import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wayfinder_app/admin/admin_api_client.dart';
import 'package:wayfinder_app/admin/admin_models.dart';
import 'package:wayfinder_app/shared/api_http_client.dart';

void main() {
  test('HttpAdminApiClient envia payloads, Bearer token e decodifica respostas e erros', () async {
    final calls = <String>[];
    final mockHttp = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');

      if (request.method == 'POST' && request.url.path == '/auth/login') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['email'], 'admin@horizonte.dev');
        return http.Response(
          jsonEncode({
            'access_token': 'acc-jwt',
            'refresh_token': 'ref-jwt',
            'account': {
              'id': 'u1',
              'email': 'admin@horizonte.dev',
              'role': 'admin_rede',
              'rede_id': 'r1',
              'loja_ids': <String>[],
            },
          }),
          200,
        );
      }

      if (request.method == 'GET' && request.url.path == '/operadores') {
        expect(request.headers['Authorization'], 'Bearer acc-jwt');
        return http.Response(
          jsonEncode([
            {
              'id': 'op1',
              'email': 'op1@horizonte.dev',
              'role': 'operador_loja',
              'rede_id': 'r1',
              'loja_ids': ['l1'],
            },
          ]),
          200,
        );
      }

      if (request.method == 'PUT' && request.url.path == '/operadores/op1/lojas') {
        expect(request.headers['Authorization'], 'Bearer acc-jwt');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['loja_ids'], ['l1', 'l2']);
        return http.Response(
          jsonEncode({
            'id': 'op1',
            'email': 'op1@horizonte.dev',
            'role': 'operador_loja',
            'rede_id': 'r1',
            'loja_ids': ['l1', 'l2'],
          }),
          200,
        );
      }

      return http.Response(jsonEncode({'error': 'Nao autorizado'}), 403);
    });

    final client = HttpAdminApiClient(
      baseUrl: 'http://127.0.0.1:3333',
      httpClient: mockHttp,
    );

    final session = await client.login(
      email: 'admin@horizonte.dev',
      password: '123',
    );
    expect(session.accessToken, 'acc-jwt');
    expect(session.account.role, AdminRole.adminRede);

    final ops = await client.listOperadores(accessToken: session.accessToken);
    expect(ops.single.lojaIds, ['l1']);

    final updated = await client.reassignOperadorLojas(
      accessToken: session.accessToken,
      accountId: 'op1',
      lojaIds: const ['l1', 'l2'],
    );
    expect(updated.lojaIds, ['l1', 'l2']);

    await expectLater(
      () => client.listRedes(accessToken: session.accessToken),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 403)
            .having((e) => e.message, 'message', 'Nao autorizado'),
      ),
    );
    expect(calls, [
      'POST /auth/login',
      'GET /operadores',
      'PUT /operadores/op1/lojas',
      'GET /redes',
    ]);
  });

  test('HttpAdminApiClient decodifica UTF-8 mesmo quando charset=utf-8 nao vem no header', () async {
    final mockHttp = MockClient((request) async {
      if (request.url.path == '/redes') {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode([
              {'id': 'r1', 'nome': 'Café & Laticínios', 'slug': 'cafe'},
            ]),
          ),
          200,
          headers: const {'content-type': 'application/json'},
        );
      }
      return http.Response.bytes(
        utf8.encode(jsonEncode({'error': 'Não autorizado para operação'})),
        403,
        headers: const {'content-type': 'application/json'},
      );
    });

    final client = HttpAdminApiClient(
      baseUrl: 'http://127.0.0.1:3333',
      httpClient: mockHttp,
    );

    final redes = await client.listRedes(accessToken: 'acc-jwt');
    expect(redes.single.nome, 'Café & Laticínios');

    await expectLater(
      () => client.listLojas(accessToken: 'acc-jwt'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 403)
            .having((e) => e.message, 'message', 'Não autorizado para operação'),
      ),
    );
  });
}
