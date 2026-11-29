import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:planta_core/planta_core.dart';

class PlantaApiException implements Exception {
  const PlantaApiException(
    this.statusCode,
    this.message, {
    this.code,
    this.impactedProdutosCount,
  });

  final int statusCode;
  final String message;
  final String? code;
  final int? impactedProdutosCount;

  @override
  String toString() => 'PlantaApiException($statusCode): $message';
}

class PlantaRecord {
  const PlantaRecord({
    required this.id,
    required this.lojaId,
    required this.nome,
    required this.andar,
    required this.ordem,
    required this.ativa,
    required this.versaoPlanta,
    required this.rascunho,
    this.georreferenciamento,
    this.referenciaFundo,
  });

  factory PlantaRecord.fromJson(Map<String, dynamic> json) {
    final rawGeoref = json['georreferenciamento'] as Map<String, dynamic>?;
    final rawRef = json['referencia_fundo'] as Map<String, dynamic>?;
    return PlantaRecord(
      id: json['id'] as String,
      lojaId: json['loja_id'] as String,
      nome: json['nome'] as String,
      andar: (json['andar'] as num).toInt(),
      ordem: (json['ordem'] as num).toInt(),
      ativa: json['ativa'] as bool,
      versaoPlanta: (json['versao_planta'] as num).toInt(),
      rascunho: PlantaDocument.fromJson(json['rascunho'] as Map<String, dynamic>),
      georreferenciamento: rawGeoref == null
          ? null
          : GeorreferenciamentoAfim.fromJson(rawGeoref),
      referenciaFundo: rawRef == null
          ? null
          : ReferenciaFundoCalibracao.fromJson(rawRef),
    );
  }

  final String id;
  final String lojaId;
  final String nome;
  final int andar;
  final int ordem;
  final bool ativa;
  final int versaoPlanta;
  final PlantaDocument rascunho;
  final GeorreferenciamentoAfim? georreferenciamento;
  final ReferenciaFundoCalibracao? referenciaFundo;
}

class PlantaVersaoSummary {
  const PlantaVersaoSummary({
    required this.id,
    required this.plantaId,
    required this.versaoPlanta,
    this.publicadaPor,
    required this.publicadaEm,
  });

  factory PlantaVersaoSummary.fromJson(Map<String, dynamic> json) {
    return PlantaVersaoSummary(
      id: json['id'] as String,
      plantaId: json['planta_id'] as String,
      versaoPlanta: (json['versao_planta'] as num).toInt(),
      publicadaPor: json['publicada_por'] as String?,
      publicadaEm: json['publicada_em'] as String,
    );
  }

  final String id;
  final String plantaId;
  final int versaoPlanta;
  final String? publicadaPor;
  final String publicadaEm;
}

class PlantaWorkspace {
  const PlantaWorkspace({
    required this.planta,
    required this.versoes,
    this.retiredAnchorCodes = const [],
  });

  factory PlantaWorkspace.fromJson(Map<String, dynamic> json) {
    final rawPlanta = json['planta'] as Map<String, dynamic>?;
    final rawVersoes = json['versoes'] as List<dynamic>? ?? const [];
    final rawRetired =
        json['retired_anchor_codes'] as List<dynamic>? ?? const [];
    return PlantaWorkspace(
      planta: rawPlanta == null ? null : PlantaRecord.fromJson(rawPlanta),
      versoes: rawVersoes
          .map((e) => PlantaVersaoSummary.fromJson(e as Map<String, dynamic>))
          .toList(),
      retiredAnchorCodes: rawRetired.map((e) => e as String).toList(),
    );
  }

  final PlantaRecord? planta;
  final List<PlantaVersaoSummary> versoes;
  final List<String> retiredAnchorCodes;
}

class AnchorDeactivateResult {
  const AnchorDeactivateResult({
    required this.planta,
    required this.retiredAnchorCodes,
  });

  factory AnchorDeactivateResult.fromJson(Map<String, dynamic> json) {
    final rawRetired =
        json['retired_anchor_codes'] as List<dynamic>? ?? const [];
    return AnchorDeactivateResult(
      planta: PlantaRecord.fromJson(json['planta'] as Map<String, dynamic>),
      retiredAnchorCodes: rawRetired.map((e) => e as String).toList(),
    );
  }

  final PlantaRecord planta;
  final List<String> retiredAnchorCodes;
}

class PlantaDraftSaveResult {
  const PlantaDraftSaveResult({
    required this.planta,
    this.retiredAnchorCodes = const [],
  });

  factory PlantaDraftSaveResult.fromJson(Map<String, dynamic> json) {
    final rawRetired =
        json['retired_anchor_codes'] as List<dynamic>? ?? const [];
    return PlantaDraftSaveResult(
      planta: PlantaRecord.fromJson(json['planta'] as Map<String, dynamic>),
      retiredAnchorCodes: rawRetired.map((e) => e as String).toList(),
    );
  }

  final PlantaRecord planta;
  final List<String> retiredAnchorCodes;
}

class PosicaoRemovalImpact {
  const PosicaoRemovalImpact({
    required this.impactedProdutosCount,
    required this.posicaoIds,
  });

  factory PosicaoRemovalImpact.fromJson(Map<String, dynamic> json) {
    return PosicaoRemovalImpact(
      impactedProdutosCount: (json['impacted_produtos_count'] as num).toInt(),
      posicaoIds: (json['posicao_ids'] as List<dynamic>)
          .map((e) => e as String)
          .toList(),
    );
  }

  final int impactedProdutosCount;
  final List<String> posicaoIds;
}

class ReferenceUploadResult {
  const ReferenceUploadResult({
    required this.storageKey,
    required this.fileName,
    required this.contentType,
    required this.sizeBytes,
  });

  factory ReferenceUploadResult.fromJson(Map<String, dynamic> json) {
    return ReferenceUploadResult(
      storageKey: json['storage_key'] as String,
      fileName: json['file_name'] as String,
      contentType: json['content_type'] as String,
      sizeBytes: (json['size_bytes'] as num).toInt(),
    );
  }

  final String storageKey;
  final String fileName;
  final String contentType;
  final int sizeBytes;
}

class DownloadedReferenceFile {
  const DownloadedReferenceFile({
    required this.bytes,
    required this.contentType,
  });

  final Uint8List bytes;
  final String contentType;
}

abstract interface class PlantaApiClient {
  Future<PlantaWorkspace> getActivePlanta({
    required String accessToken,
    required String lojaId,
  });

  Future<PlantaDraftSaveResult> saveDraft({
    required String accessToken,
    required String lojaId,
    required PlantaDocument rascunho,
    ReferenciaFundoCalibracao? referenciaFundo,
    bool confirmarRemocaoPosicoes = false,
  });

  Future<PosicaoRemovalImpact> checkPosicoesImpact({
    required String accessToken,
    required String lojaId,
    required List<String> posicaoIds,
  });

  Future<ReferenceUploadResult> uploadReferenceBackground({
    required String accessToken,
    required String lojaId,
    required String fileName,
    required String contentType,
    required Uint8List bytes,
  });

  Future<DownloadedReferenceFile?> downloadReferenceBackground({
    required String accessToken,
    required String lojaId,
  });

  Future<PlantaWorkspace> publishPlanta({
    required String accessToken,
    required String lojaId,
  });

  Future<PlantaWorkspace> rollbackToVersion({
    required String accessToken,
    required String lojaId,
    required int versao,
  });

  Future<AnchorDeactivateResult> deactivateAnchor({
    required String accessToken,
    required String lojaId,
    required String anchorId,
  });

  Future<DownloadedReferenceFile> downloadAnchorsPdf({
    required String accessToken,
    required String lojaId,
    List<String>? anchorIds,
  });

  Future<DownloadedReferenceFile> downloadEntryPosterPdf({
    required String accessToken,
    required String lojaId,
  });
}

class HttpPlantaApiClient implements PlantaApiClient {
  HttpPlantaApiClient({
    required String baseUrl,
    http.Client? httpClient,
  })  : _baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl,
        _client = httpClient ?? http.Client();

  final String _baseUrl;
  final http.Client _client;

  Future<Map<String, dynamic>> _sendJson(
    String method,
    String path, {
    required String accessToken,
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $accessToken',
    };
    final encoded = body != null ? jsonEncode(body) : null;

    final http.Response response;
    switch (method) {
      case 'GET':
        response = await _client.get(uri, headers: headers);
      case 'POST':
        response = await _client.post(uri, headers: headers, body: encoded);
      case 'PUT':
        response = await _client.put(uri, headers: headers, body: encoded);
      default:
        throw UnsupportedError('Metodo HTTP nao suportado: $method');
    }

    final decoded =
        response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    final map = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = map['error'] is String
          ? map['error'] as String
          : 'Erro HTTP ${response.statusCode}';
      throw PlantaApiException(
        response.statusCode,
        message,
        code: map['code'] as String?,
        impactedProdutosCount: (map['impacted_produtos_count'] as num?)?.toInt(),
      );
    }

    return map;
  }

  @override
  Future<PlantaWorkspace> getActivePlanta({
    required String accessToken,
    required String lojaId,
  }) async {
    final data = await _sendJson(
      'GET',
      '/lojas/$lojaId/planta',
      accessToken: accessToken,
    );
    return PlantaWorkspace.fromJson(data);
  }

  @override
  Future<PlantaDraftSaveResult> saveDraft({
    required String accessToken,
    required String lojaId,
    required PlantaDocument rascunho,
    ReferenciaFundoCalibracao? referenciaFundo,
    bool confirmarRemocaoPosicoes = false,
  }) async {
    final data = await _sendJson(
      'PUT',
      '/lojas/$lojaId/planta/rascunho',
      accessToken: accessToken,
      body: {
        'rascunho': rascunho.toJson(),
        if (referenciaFundo != null)
          'referencia_fundo': referenciaFundo.toJson(),
        if (confirmarRemocaoPosicoes) 'confirmar_remocao_posicoes': true,
      },
    );
    return PlantaDraftSaveResult.fromJson(data);
  }

  @override
  Future<PosicaoRemovalImpact> checkPosicoesImpact({
    required String accessToken,
    required String lojaId,
    required List<String> posicaoIds,
  }) async {
    final data = await _sendJson(
      'POST',
      '/lojas/$lojaId/planta/posicoes/impacto',
      accessToken: accessToken,
      body: {'posicao_ids': posicaoIds},
    );
    return PosicaoRemovalImpact.fromJson(data);
  }

  @override
  Future<ReferenceUploadResult> uploadReferenceBackground({
    required String accessToken,
    required String lojaId,
    required String fileName,
    required String contentType,
    required Uint8List bytes,
  }) async {
    final data = await _sendJson(
      'POST',
      '/lojas/$lojaId/planta/referencia-fundo',
      accessToken: accessToken,
      body: {
        'file_name': fileName,
        'content_type': contentType,
        'content_base64': base64Encode(bytes),
      },
    );
    return ReferenceUploadResult.fromJson(data);
  }

  Future<DownloadedReferenceFile?> _downloadBytes({
    required String path,
    required String accessToken,
    bool returnNullOn404 = false,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    final response = await _client.get(
      uri,
      headers: {'Authorization': 'Bearer $accessToken'},
    );
    if (returnNullOn404 && response.statusCode == 404) {
      return null;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String message = 'Erro HTTP ${response.statusCode}';
      if (response.body.isNotEmpty) {
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic> && decoded['error'] is String) {
            message = decoded['error'] as String;
          }
        } on FormatException catch (_) {
          message = 'Erro HTTP ${response.statusCode}';
        }
      }
      throw PlantaApiException(response.statusCode, message);
    }
    final contentType =
        response.headers['content-type'] ?? 'application/octet-stream';
    return DownloadedReferenceFile(
      bytes: response.bodyBytes,
      contentType: contentType,
    );
  }

  @override
  Future<DownloadedReferenceFile?> downloadReferenceBackground({
    required String accessToken,
    required String lojaId,
  }) =>
      _downloadBytes(
        path: '/lojas/$lojaId/planta/referencia-fundo',
        accessToken: accessToken,
        returnNullOn404: true,
      );

  @override
  Future<PlantaWorkspace> publishPlanta({
    required String accessToken,
    required String lojaId,
  }) async {
    final data = await _sendJson(
      'POST',
      '/lojas/$lojaId/planta/publicar',
      accessToken: accessToken,
    );
    return PlantaWorkspace.fromJson(data);
  }

  @override
  Future<PlantaWorkspace> rollbackToVersion({
    required String accessToken,
    required String lojaId,
    required int versao,
  }) async {
    final data = await _sendJson(
      'POST',
      '/lojas/$lojaId/planta/rollback/$versao',
      accessToken: accessToken,
    );
    return PlantaWorkspace.fromJson(data);
  }

  @override
  Future<AnchorDeactivateResult> deactivateAnchor({
    required String accessToken,
    required String lojaId,
    required String anchorId,
  }) async {
    final data = await _sendJson(
      'POST',
      '/lojas/$lojaId/planta/ancoras/$anchorId/desativar',
      accessToken: accessToken,
    );
    return AnchorDeactivateResult.fromJson(data);
  }

  @override
  Future<DownloadedReferenceFile> downloadAnchorsPdf({
    required String accessToken,
    required String lojaId,
    List<String>? anchorIds,
  }) async {
    final query = (anchorIds != null && anchorIds.isNotEmpty)
        ? '?anchor_ids=${anchorIds.map(Uri.encodeQueryComponent).join(',')}'
        : '';
    final file = await _downloadBytes(
      path: '/lojas/$lojaId/planta/ancoras/pdf$query',
      accessToken: accessToken,
    );
    return file!;
  }

  @override
  Future<DownloadedReferenceFile> downloadEntryPosterPdf({
    required String accessToken,
    required String lojaId,
  }) async {
    final file = await _downloadBytes(
      path: '/lojas/$lojaId/cartaz-entrada/pdf',
      accessToken: accessToken,
    );
    return file!;
  }
}
