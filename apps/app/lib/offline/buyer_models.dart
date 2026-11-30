import 'dart:typed_data';

import 'package:planta_core/planta_core.dart';

import '../alocacoes/alocacoes_models.dart';

class StoreSyncException implements Exception {
  const StoreSyncException({required this.statusCode, required this.message});

  final int statusCode;
  final String message;

  @override
  String toString() => 'StoreSyncException($statusCode): $message';
}

class PublicStoreSummary {
  const PublicStoreSummary({
    required this.lojaId,
    required this.redeId,
    required this.redeNome,
    required this.redeSlug,
    required this.lojaCodigo,
    required this.lojaNome,
    this.latitude,
    this.longitude,
    required this.versaoPlanta,
    required this.versaoCatalogo,
    this.distanceMeters,
  });

  final String lojaId;
  final String redeId;
  final String redeNome;
  final String redeSlug;
  final String lojaCodigo;
  final String lojaNome;
  final double? latitude;
  final double? longitude;
  final int versaoPlanta;
  final int versaoCatalogo;
  final double? distanceMeters;

  factory PublicStoreSummary.fromJson(Map<String, dynamic> json) {
    return PublicStoreSummary(
      lojaId: json['loja_id'] as String,
      redeId: json['rede_id'] as String,
      redeNome: json['rede_nome'] as String,
      redeSlug: json['rede_slug'] as String,
      lojaCodigo: json['loja_codigo'] as String,
      lojaNome: json['loja_nome'] as String,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      versaoPlanta: (json['versao_planta'] as num).toInt(),
      versaoCatalogo: (json['versao_catalogo'] as num).toInt(),
      distanceMeters: (json['distance_meters'] as num?)?.toDouble(),
    );
  }
}

class StoreManifest {
  const StoreManifest({
    required this.lojaId,
    required this.redeId,
    required this.redeNome,
    required this.redeSlug,
    required this.lojaCodigo,
    required this.lojaNome,
    this.latitude,
    this.longitude,
    required this.versaoPlanta,
    required this.versaoCatalogo,
    required this.hashPlanta,
    required this.updatedAt,
  });

  final String lojaId;
  final String redeId;
  final String redeNome;
  final String redeSlug;
  final String lojaCodigo;
  final String lojaNome;
  final double? latitude;
  final double? longitude;
  final int versaoPlanta;
  final int versaoCatalogo;
  final String hashPlanta;
  final String updatedAt;

  String get siglaRede {
    final parts = redeNome
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'ML';
    if (parts.length == 1) {
      final word = parts.first.toUpperCase();
      return word.length >= 2 ? word.substring(0, 2) : word;
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  factory StoreManifest.fromJson(Map<String, dynamic> json) {
    return StoreManifest(
      lojaId: json['loja_id'] as String,
      redeId: json['rede_id'] as String,
      redeNome: json['rede_nome'] as String,
      redeSlug: json['rede_slug'] as String,
      lojaCodigo: json['loja_codigo'] as String,
      lojaNome: json['loja_nome'] as String,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      versaoPlanta: (json['versao_planta'] as num).toInt(),
      versaoCatalogo: (json['versao_catalogo'] as num).toInt(),
      hashPlanta: json['hash_planta'] as String,
      updatedAt: json['updated_at'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
        'loja_id': lojaId,
        'rede_id': redeId,
        'rede_nome': redeNome,
        'rede_slug': redeSlug,
        'loja_codigo': lojaCodigo,
        'loja_nome': lojaNome,
        'latitude': latitude,
        'longitude': longitude,
        'versao_planta': versaoPlanta,
        'versao_catalogo': versaoCatalogo,
        'hash_planta': hashPlanta,
        'updated_at': updatedAt,
      };
}

class PublicPosicao {
  const PublicPosicao({
    required this.id,
    required this.gondolaId,
    required this.codigo,
    required this.corredor,
    required this.lado,
    this.secaoId,
    this.secaoNome,
    required this.x,
    required this.y,
    required this.paradaX,
    required this.paradaY,
  });

  final String id;
  final String gondolaId;
  final String codigo;
  final String corredor;
  final String lado;
  final String? secaoId;
  final String? secaoNome;
  final double x;
  final double y;
  final double paradaX;
  final double paradaY;

  factory PublicPosicao.fromJson(Map<String, dynamic> json) {
    return PublicPosicao(
      id: json['id'] as String,
      gondolaId: json['gondola_id'] as String,
      codigo: json['codigo'] as String,
      corredor: json['corredor'] as String,
      lado: json['lado'] as String,
      secaoId: json['secao_id'] as String?,
      secaoNome: json['secao_nome'] as String?,
      x: (json['x'] as num).toDouble(),
      y: (json['y'] as num).toDouble(),
      paradaX: (json['parada_x'] as num).toDouble(),
      paradaY: (json['parada_y'] as num).toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'gondola_id': gondolaId,
        'codigo': codigo,
        'corredor': corredor,
        'lado': lado,
        'secao_id': secaoId,
        'secao_nome': secaoNome,
        'x': x,
        'y': y,
        'parada_x': paradaX,
        'parada_y': paradaY,
      };
}

class PlantaSnapshotPayload {
  const PlantaSnapshotPayload({
    required this.lojaId,
    required this.redeId,
    required this.versaoPlanta,
    required this.hashPlanta,
    this.georreferenciamento,
    required this.documento,
    required this.posicoes,
  });

  final String lojaId;
  final String redeId;
  final int versaoPlanta;
  final String hashPlanta;
  final GeorreferenciamentoAfim? georreferenciamento;
  final PlantaDocument documento;
  final List<PublicPosicao> posicoes;

  factory PlantaSnapshotPayload.fromJson(Map<String, dynamic> json) {
    final georefRaw = json['georreferenciamento'];
    return PlantaSnapshotPayload(
      lojaId: json['loja_id'] as String,
      redeId: json['rede_id'] as String,
      versaoPlanta: (json['versao_planta'] as num).toInt(),
      hashPlanta: json['hash_planta'] as String,
      georreferenciamento: georefRaw is Map<String, dynamic>
          ? GeorreferenciamentoAfim.fromJson(georefRaw)
          : null,
      documento: PlantaDocument.fromJson(
        json['documento'] as Map<String, dynamic>,
      ),
      posicoes: [
        for (final p in (json['posicoes'] as List<dynamic>? ?? const []))
          PublicPosicao.fromJson(p as Map<String, dynamic>),
      ],
    );
  }
}

class BuyerAlocacao {
  const BuyerAlocacao({
    required this.id,
    required this.posicaoId,
    required this.posicaoCodigo,
    required this.corredor,
    required this.lado,
    this.secaoId,
    this.secaoNome,
    required this.tipo,
    this.dica,
  });

  final String id;
  final String posicaoId;
  final String posicaoCodigo;
  final String corredor;
  final String lado;
  final String? secaoId;
  final String? secaoNome;
  final AlocacaoTipo tipo;
  final String? dica;

  String get ladoLabel {
    final lower = lado.toLowerCase();
    if (lower.startsWith('esq')) return 'ESQ';
    if (lower.startsWith('dir')) return 'DIR';
    return lado.toUpperCase();
  }

  String get detalhePlaca {
    final sec = secaoNome?.trim();
    if (sec != null && sec.isNotEmpty) {
      return '$ladoLabel · ${sec.toUpperCase()}';
    }
    return '$ladoLabel · $posicaoCodigo';
  }

  factory BuyerAlocacao.fromJson(Map<String, dynamic> json) {
    return BuyerAlocacao(
      id: json['id'] as String,
      posicaoId: json['posicao_id'] as String,
      posicaoCodigo: json['posicao_codigo'] as String,
      corredor: json['corredor'] as String,
      lado: json['lado'] as String,
      secaoId: json['secao_id'] as String?,
      secaoNome: json['secao_nome'] as String?,
      tipo: alocacaoTipoFromWire(json['tipo'] as String? ?? 'principal'),
      dica: json['dica'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'posicao_id': posicaoId,
        'posicao_codigo': posicaoCodigo,
        'corredor': corredor,
        'lado': lado,
        'secao_id': secaoId,
        'secao_nome': secaoNome,
        'tipo': tipo.wireName,
        'dica': dica,
      };
}

class BuyerProduto {
  const BuyerProduto({
    required this.id,
    required this.codigoInterno,
    required this.nome,
    this.marca,
    this.categoria,
    this.sinonimos = const [],
    this.eans = const [],
    this.fotoUrl,
    this.miniaturaUrl,
    this.alocacoes = const [],
  });

  final String id;
  final String codigoInterno;
  final String nome;
  final String? marca;
  final String? categoria;
  final List<String> sinonimos;
  final List<String> eans;
  final String? fotoUrl;
  final String? miniaturaUrl;
  final List<BuyerAlocacao> alocacoes;

  BuyerAlocacao? get primaryAlocacao {
    if (alocacoes.isEmpty) return null;
    for (final a in alocacoes) {
      if (a.tipo == AlocacaoTipo.principal) return a;
    }
    return alocacoes.first;
  }

  factory BuyerProduto.fromJson(Map<String, dynamic> json) {
    return BuyerProduto(
      id: json['id'] as String,
      codigoInterno: json['codigo_interno'] as String,
      nome: json['nome'] as String,
      marca: json['marca'] as String?,
      categoria: json['categoria'] as String?,
      sinonimos: [
        for (final s in (json['sinonimos'] as List<dynamic>? ?? const []))
          s as String,
      ],
      eans: [
        for (final e in (json['eans'] as List<dynamic>? ?? const []))
          e as String,
      ],
      fotoUrl: json['foto_url'] as String?,
      miniaturaUrl: json['miniatura_url'] as String?,
      alocacoes: [
        for (final a in (json['alocacoes'] as List<dynamic>? ?? const []))
          BuyerAlocacao.fromJson(a as Map<String, dynamic>),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'codigo_interno': codigoInterno,
        'nome': nome,
        'marca': marca,
        'categoria': categoria,
        'sinonimos': sinonimos,
        'eans': eans,
        'foto_url': fotoUrl,
        'miniatura_url': miniaturaUrl,
        'alocacoes': [for (final a in alocacoes) a.toJson()],
      };
}

class CatalogoSnapshotPayload {
  const CatalogoSnapshotPayload({
    required this.lojaId,
    required this.redeId,
    required this.versaoCatalogo,
    required this.versaoPlanta,
    required this.produtos,
  });

  final String lojaId;
  final String redeId;
  final int versaoCatalogo;
  final int versaoPlanta;
  final List<BuyerProduto> produtos;

  factory CatalogoSnapshotPayload.fromJson(Map<String, dynamic> json) {
    return CatalogoSnapshotPayload(
      lojaId: json['loja_id'] as String,
      redeId: json['rede_id'] as String,
      versaoCatalogo: (json['versao_catalogo'] as num).toInt(),
      versaoPlanta: (json['versao_planta'] as num).toInt(),
      produtos: [
        for (final p in (json['produtos'] as List<dynamic>? ?? const []))
          BuyerProduto.fromJson(p as Map<String, dynamic>),
      ],
    );
  }
}

class CachedStoreData {
  const CachedStoreData({
    required this.manifest,
    required this.planta,
    required this.produtosCount,
    required this.lastAccessedAt,
  });

  final StoreManifest manifest;
  final PlantaSnapshotPayload planta;
  final int produtosCount;
  final DateTime lastAccessedAt;
}

class StoreSyncOutcome {
  const StoreSyncOutcome({
    required this.store,
    required this.fromOfflineCache,
    required this.updatedPlanta,
    required this.updatedCatalogo,
  });

  final CachedStoreData store;
  final bool fromOfflineCache;
  final bool updatedPlanta;
  final bool updatedCatalogo;
}

class CachedMediaPayload {
  const CachedMediaPayload({
    required this.bytes,
    required this.contentType,
    required this.fromCache,
  });

  final Uint8List bytes;
  final String contentType;
  final bool fromCache;
}

enum OutboxEventType {
  avisarLojaMapear('avisar_loja_mapear'),
  chegadaConfirmada('chegada_confirmada'),
  buscaSemAlocacao('busca_sem_alocacao'),
  navegacaoIniciada('navegacao_iniciada'),
  recalibracaoOuPerdaTracking('recalibracao_ou_perda_tracking');

  const OutboxEventType(this.wireName);

  final String wireName;

  static OutboxEventType fromWire(String raw) {
    for (final val in OutboxEventType.values) {
      if (val.wireName == raw) return val;
    }
    return OutboxEventType.buscaSemAlocacao;
  }
}

class OutboxEventRecord {
  const OutboxEventRecord({
    required this.idempotencyKey,
    required this.lojaId,
    required this.tipo,
    this.produtoId,
    this.termoBusca,
    this.payload = const {},
    required this.occurredAt,
  });

  final String idempotencyKey;
  final String lojaId;
  final OutboxEventType tipo;
  final String? produtoId;
  final String? termoBusca;
  final Map<String, dynamic> payload;
  final DateTime occurredAt;

  Map<String, dynamic> toApiJson() => {
        'idempotency_key': idempotencyKey,
        'tipo': tipo.wireName,
        if (produtoId != null) 'produto_id': produtoId,
        if (termoBusca != null) 'termo_busca': termoBusca,
        'payload': payload,
        'occurred_at': occurredAt.toUtc().toIso8601String(),
      };
}

class OutboxFlushOutcome {
  const OutboxFlushOutcome({
    required this.accepted,
    required this.duplicates,
    required this.rejected,
    required this.processedKeys,
  });

  final int accepted;
  final int duplicates;
  final int rejected;
  final List<String> processedKeys;

  factory OutboxFlushOutcome.fromJson(Map<String, dynamic> json) {
    return OutboxFlushOutcome(
      accepted: (json['accepted'] as num?)?.toInt() ?? 0,
      duplicates: (json['duplicates'] as num?)?.toInt() ?? 0,
      rejected: (json['rejected'] as num?)?.toInt() ?? 0,
      processedKeys: [
        for (final k in (json['processed_keys'] as List<dynamic>? ?? const []))
          k as String,
      ],
    );
  }
}

class SectionFallbackMatch {
  const SectionFallbackMatch({
    required this.sectionId,
    required this.sectionNome,
    required this.center,
    this.corHex,
  });

  final String sectionId;
  final String sectionNome;
  final MetricPoint center;
  final String? corHex;
}
