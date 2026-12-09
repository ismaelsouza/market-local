import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:planta_core/planta_core.dart';

import '../shared/api_http_client.dart';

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
    required this.publicadaEm,
  });

  factory PlantaVersaoSummary.fromJson(Map<String, dynamic> json) {
    return PlantaVersaoSummary(
      id: json['id'] as String,
      plantaId: json['planta_id'] as String,
      versaoPlanta: (json['versao_planta'] as num).toInt(),
      publicadaEm: json['publicada_em'] as String,
    );
  }

  final String id;
  final String plantaId;
  final int versaoPlanta;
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

class PlantaMutationResult {
  const PlantaMutationResult({
    required this.planta,
    this.retiredAnchorCodes = const [],
  });

  factory PlantaMutationResult.fromJson(Map<String, dynamic> json) {
    final rawRetired =
        json['retired_anchor_codes'] as List<dynamic>? ?? const [];
    return PlantaMutationResult(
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

abstract interface class PlantaApiClient {
  Future<PlantaWorkspace> getActivePlanta({
    required String accessToken,
    required String lojaId,
  });

  Future<PlantaMutationResult> saveDraft({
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

  Future<DownloadedFile?> downloadReferenceBackground({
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

  Future<PlantaMutationResult> deactivateAnchor({
    required String accessToken,
    required String lojaId,
    required String anchorId,
  });

  Future<DownloadedFile> downloadAnchorsPdf({
    required String accessToken,
    required String lojaId,
    List<String>? anchorIds,
  });

  Future<DownloadedFile> downloadEntryPosterPdf({
    required String accessToken,
    required String lojaId,
  });
}

class HttpPlantaApiClient implements PlantaApiClient {
  HttpPlantaApiClient({
    required String baseUrl,
    http.Client? httpClient,
  }) : _http = ApiHttpClient(baseUrl: baseUrl, httpClient: httpClient);

  final ApiHttpClient _http;

  @override
  Future<PlantaWorkspace> getActivePlanta({
    required String accessToken,
    required String lojaId,
  }) async {
    final data = await _http.sendJsonMap(
      'GET',
      '/lojas/$lojaId/planta',
      accessToken: accessToken,
    );
    return PlantaWorkspace.fromJson(data);
  }

  @override
  Future<PlantaMutationResult> saveDraft({
    required String accessToken,
    required String lojaId,
    required PlantaDocument rascunho,
    ReferenciaFundoCalibracao? referenciaFundo,
    bool confirmarRemocaoPosicoes = false,
  }) async {
    final data = await _http.sendJsonMap(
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
    return PlantaMutationResult.fromJson(data);
  }

  @override
  Future<PosicaoRemovalImpact> checkPosicoesImpact({
    required String accessToken,
    required String lojaId,
    required List<String> posicaoIds,
  }) async {
    final data = await _http.sendJsonMap(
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
    final data = await _http.sendJsonMap(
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

  @override
  Future<DownloadedFile?> downloadReferenceBackground({
    required String accessToken,
    required String lojaId,
  }) =>
      _http.downloadOptionalFile(
        '/lojas/$lojaId/planta/referencia-fundo',
        accessToken: accessToken,
      );

  @override
  Future<PlantaWorkspace> publishPlanta({
    required String accessToken,
    required String lojaId,
  }) async {
    final data = await _http.sendJsonMap(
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
    final data = await _http.sendJsonMap(
      'POST',
      '/lojas/$lojaId/planta/rollback/$versao',
      accessToken: accessToken,
    );
    return PlantaWorkspace.fromJson(data);
  }

  @override
  Future<PlantaMutationResult> deactivateAnchor({
    required String accessToken,
    required String lojaId,
    required String anchorId,
  }) async {
    final data = await _http.sendJsonMap(
      'POST',
      '/lojas/$lojaId/planta/ancoras/$anchorId/desativar',
      accessToken: accessToken,
    );
    return PlantaMutationResult.fromJson(data);
  }

  @override
  Future<DownloadedFile> downloadAnchorsPdf({
    required String accessToken,
    required String lojaId,
    List<String>? anchorIds,
  }) =>
      _http.downloadFile(
        '/lojas/$lojaId/planta/ancoras/pdf',
        accessToken: accessToken,
        query: (anchorIds != null && anchorIds.isNotEmpty)
            ? {'anchor_ids': anchorIds.join(',')}
            : null,
      );

  @override
  Future<DownloadedFile> downloadEntryPosterPdf({
    required String accessToken,
    required String lojaId,
  }) =>
      _http.downloadFile(
        '/lojas/$lojaId/cartaz-entrada/pdf',
        accessToken: accessToken,
      );
}
