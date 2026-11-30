import 'dart:typed_data';

import 'package:planta_core/planta_core.dart' show AlocacaoTipo;

export 'package:planta_core/planta_core.dart' show AlocacaoTipo;

extension AlocacaoTipoExt on AlocacaoTipo {
  String get wireName => switch (this) {
        AlocacaoTipo.principal => 'principal',
        AlocacaoTipo.secundaria => 'secundaria',
      };

  String get label => switch (this) {
        AlocacaoTipo.principal => 'Principal',
        AlocacaoTipo.secundaria => 'Secundaria',
      };
}

AlocacaoTipo alocacaoTipoFromWire(String raw) {
  return raw == 'secundaria'
      ? AlocacaoTipo.secundaria
      : AlocacaoTipo.principal;
}

class PosicaoResumo {
  const PosicaoResumo({
    required this.id,
    required this.codigo,
    required this.corredor,
    required this.lado,
    this.secaoId,
  });

  factory PosicaoResumo.fromJson(Map<String, dynamic> json) {
    return PosicaoResumo(
      id: json['id'] as String,
      codigo: json['codigo'] as String,
      corredor: json['corredor'] as String,
      lado: json['lado'] as String,
      secaoId: json['secao_id'] as String?,
    );
  }

  final String id;
  final String codigo;
  final String corredor;
  final String lado;
  final String? secaoId;
}

class AlocacaoRecord {
  const AlocacaoRecord({
    required this.id,
    required this.plantaId,
    required this.posicaoId,
    required this.posicaoCodigo,
    required this.corredor,
    required this.lado,
    required this.produtoId,
    required this.tipo,
    this.dica,
  });

  factory AlocacaoRecord.fromJson(Map<String, dynamic> json) {
    return AlocacaoRecord(
      id: json['id'] as String,
      plantaId: json['planta_id'] as String,
      posicaoId: json['posicao_id'] as String,
      posicaoCodigo: json['posicao_codigo'] as String,
      corredor: json['corredor'] as String,
      lado: json['lado'] as String,
      produtoId: json['produto_id'] as String,
      tipo: alocacaoTipoFromWire(json['tipo'] as String),
      dica: json['dica'] as String?,
    );
  }

  final String id;
  final String plantaId;
  final String posicaoId;
  final String posicaoCodigo;
  final String corredor;
  final String lado;
  final String produtoId;
  final AlocacaoTipo tipo;
  final String? dica;
}

class LojaProdutoCatalogo {
  const LojaProdutoCatalogo({
    required this.id,
    required this.redeId,
    required this.codigoInterno,
    required this.nome,
    this.marca,
    this.categoria,
    this.sinonimos = const [],
    this.eans = const [],
    this.fotoUrl,
    this.miniaturaUrl,
    required this.disponivelNaLoja,
    this.alocacoes = const [],
  });

  factory LojaProdutoCatalogo.fromJson(Map<String, dynamic> json) {
    final rawSinonimos = json['sinonimos'] as List<dynamic>? ?? const [];
    final rawEans = json['eans'] as List<dynamic>? ?? const [];
    final rawAlocacoes = json['alocacoes'] as List<dynamic>? ?? const [];
    return LojaProdutoCatalogo(
      id: json['id'] as String,
      redeId: json['rede_id'] as String,
      codigoInterno: json['codigo_interno'] as String,
      nome: json['nome'] as String,
      marca: json['marca'] as String?,
      categoria: json['categoria'] as String?,
      sinonimos: rawSinonimos.map((e) => e as String).toList(),
      eans: rawEans.map((e) => e as String).toList(),
      fotoUrl: json['foto_url'] as String?,
      miniaturaUrl: json['miniatura_url'] as String?,
      disponivelNaLoja: (json['disponivel_na_loja'] as bool?) ?? true,
      alocacoes: rawAlocacoes
          .map((e) => AlocacaoRecord.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  final String id;
  final String redeId;
  final String codigoInterno;
  final String nome;
  final String? marca;
  final String? categoria;
  final List<String> sinonimos;
  final List<String> eans;
  final String? fotoUrl;
  final String? miniaturaUrl;
  final bool disponivelNaLoja;
  final List<AlocacaoRecord> alocacoes;
}

class CatalogoVersaoSummary {
  const CatalogoVersaoSummary({
    required this.id,
    required this.lojaId,
    required this.versaoCatalogo,
    this.publicadaPor,
    required this.publicadaEm,
  });

  factory CatalogoVersaoSummary.fromJson(Map<String, dynamic> json) {
    return CatalogoVersaoSummary(
      id: json['id'] as String,
      lojaId: json['loja_id'] as String,
      versaoCatalogo: (json['versao_catalogo'] as num).toInt(),
      publicadaPor: json['publicada_por'] as String?,
      publicadaEm: json['publicada_em'] as String,
    );
  }

  final String id;
  final String lojaId;
  final int versaoCatalogo;
  final String? publicadaPor;
  final String publicadaEm;
}

class LojaCatalogoWorkspace {
  const LojaCatalogoWorkspace({
    required this.lojaId,
    required this.versaoCatalogo,
    required this.versaoPlanta,
    required this.posicoes,
    required this.produtos,
    required this.versoes,
  });

  factory LojaCatalogoWorkspace.fromJson(Map<String, dynamic> json) {
    final rawPosicoes = json['posicoes'] as List<dynamic>? ?? const [];
    final rawProdutos = json['produtos'] as List<dynamic>? ?? const [];
    final rawVersoes = json['versoes'] as List<dynamic>? ?? const [];
    return LojaCatalogoWorkspace(
      lojaId: json['loja_id'] as String,
      versaoCatalogo: (json['versao_catalogo'] as num).toInt(),
      versaoPlanta: (json['versao_planta'] as num).toInt(),
      posicoes: rawPosicoes
          .map((e) => PosicaoResumo.fromJson(e as Map<String, dynamic>))
          .toList(),
      produtos: rawProdutos
          .map(
            (e) => LojaProdutoCatalogo.fromJson(e as Map<String, dynamic>),
          )
          .toList(),
      versoes: rawVersoes
          .map(
            (e) => CatalogoVersaoSummary.fromJson(e as Map<String, dynamic>),
          )
          .toList(),
    );
  }

  final String lojaId;
  final int versaoCatalogo;
  final int versaoPlanta;
  final List<PosicaoResumo> posicoes;
  final List<LojaProdutoCatalogo> produtos;
  final List<CatalogoVersaoSummary> versoes;
}

class EanLookupOutcome {
  const EanLookupOutcome({
    required this.lojaId,
    required this.versaoCatalogo,
    required this.produto,
    required this.disponivelNaLoja,
    required this.alocacoes,
  });

  factory EanLookupOutcome.fromJson(Map<String, dynamic> json) {
    final rawAlocacoes = json['alocacoes'] as List<dynamic>? ?? const [];
    return EanLookupOutcome(
      lojaId: json['loja_id'] as String,
      versaoCatalogo: (json['versao_catalogo'] as num).toInt(),
      produto: LojaProdutoCatalogo.fromJson(
        json['produto'] as Map<String, dynamic>,
      ),
      disponivelNaLoja: (json['disponivel_na_loja'] as bool?) ?? true,
      alocacoes: rawAlocacoes
          .map((e) => AlocacaoRecord.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  final String lojaId;
  final int versaoCatalogo;
  final LojaProdutoCatalogo produto;
  final bool disponivelNaLoja;
  final List<AlocacaoRecord> alocacoes;
}

class DisponibilidadeUpdateOutcome {
  const DisponibilidadeUpdateOutcome({
    required this.lojaId,
    required this.produtoId,
    required this.disponivelNaLoja,
    required this.versaoCatalogo,
    required this.versaoPlanta,
    required this.versoes,
  });

  factory DisponibilidadeUpdateOutcome.fromJson(Map<String, dynamic> json) {
    final rawVersoes = json['versoes'] as List<dynamic>? ?? const [];
    return DisponibilidadeUpdateOutcome(
      lojaId: json['loja_id'] as String,
      produtoId: json['produto_id'] as String,
      disponivelNaLoja: (json['disponivel_na_loja'] as bool?) ?? true,
      versaoCatalogo: (json['versao_catalogo'] as num).toInt(),
      versaoPlanta: (json['versao_planta'] as num).toInt(),
      versoes: rawVersoes
          .map(
            (e) => CatalogoVersaoSummary.fromJson(e as Map<String, dynamic>),
          )
          .toList(),
    );
  }

  final String lojaId;
  final String produtoId;
  final bool disponivelNaLoja;
  final int versaoCatalogo;
  final int versaoPlanta;
  final List<CatalogoVersaoSummary> versoes;
}

class UpsertAlocacaoOutcome {
  const UpsertAlocacaoOutcome({
    required this.alocacao,
    required this.versaoCatalogo,
    required this.versaoPlanta,
    required this.versoes,
  });

  factory UpsertAlocacaoOutcome.fromJson(Map<String, dynamic> json) {
    final rawVersoes = json['versoes'] as List<dynamic>? ?? const [];
    return UpsertAlocacaoOutcome(
      alocacao: AlocacaoRecord.fromJson(
        json['alocacao'] as Map<String, dynamic>,
      ),
      versaoCatalogo: (json['versao_catalogo'] as num).toInt(),
      versaoPlanta: (json['versao_planta'] as num).toInt(),
      versoes: rawVersoes
          .map(
            (e) => CatalogoVersaoSummary.fromJson(e as Map<String, dynamic>),
          )
          .toList(),
    );
  }

  final AlocacaoRecord alocacao;
  final int versaoCatalogo;
  final int versaoPlanta;
  final List<CatalogoVersaoSummary> versoes;
}

class DeleteAlocacaoOutcome {
  const DeleteAlocacaoOutcome({
    required this.deletedId,
    required this.versaoCatalogo,
    required this.versaoPlanta,
    required this.versoes,
  });

  factory DeleteAlocacaoOutcome.fromJson(Map<String, dynamic> json) {
    final rawVersoes = json['versoes'] as List<dynamic>? ?? const [];
    return DeleteAlocacaoOutcome(
      deletedId: json['deleted_id'] as String,
      versaoCatalogo: (json['versao_catalogo'] as num).toInt(),
      versaoPlanta: (json['versao_planta'] as num).toInt(),
      versoes: rawVersoes
          .map(
            (e) => CatalogoVersaoSummary.fromJson(e as Map<String, dynamic>),
          )
          .toList(),
    );
  }

  final String deletedId;
  final int versaoCatalogo;
  final int versaoPlanta;
  final List<CatalogoVersaoSummary> versoes;
}

class AlocacaoCsvLineError {
  const AlocacaoCsvLineError({
    required this.line,
    required this.reason,
  });

  factory AlocacaoCsvLineError.fromJson(Map<String, dynamic> json) {
    return AlocacaoCsvLineError(
      line: (json['line'] as num).toInt(),
      reason: json['reason'] as String,
    );
  }

  final int line;
  final String reason;
}

class AlocacaoCsvPreviewResult {
  const AlocacaoCsvPreviewResult({
    required this.totalRows,
    required this.validCount,
    required this.errorCount,
    required this.errors,
  });

  factory AlocacaoCsvPreviewResult.fromJson(Map<String, dynamic> json) {
    final rawErrors = json['errors'] as List<dynamic>? ?? const [];
    return AlocacaoCsvPreviewResult(
      totalRows: (json['total_rows'] as num).toInt(),
      validCount: (json['valid_count'] as num).toInt(),
      errorCount: (json['error_count'] as num).toInt(),
      errors: rawErrors
          .map((e) => AlocacaoCsvLineError.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  final int totalRows;
  final int validCount;
  final int errorCount;
  final List<AlocacaoCsvLineError> errors;
}

class AlocacaoCsvConfirmResult {
  const AlocacaoCsvConfirmResult({
    required this.importedCount,
    required this.versaoCatalogo,
    required this.versaoPlanta,
    required this.versoes,
  });

  factory AlocacaoCsvConfirmResult.fromJson(Map<String, dynamic> json) {
    final rawVersoes = json['versoes'] as List<dynamic>? ?? const [];
    return AlocacaoCsvConfirmResult(
      importedCount: (json['imported_count'] as num).toInt(),
      versaoCatalogo: (json['versao_catalogo'] as num).toInt(),
      versaoPlanta: (json['versao_planta'] as num).toInt(),
      versoes: rawVersoes
          .map(
            (e) => CatalogoVersaoSummary.fromJson(e as Map<String, dynamic>),
          )
          .toList(),
    );
  }

  final int importedCount;
  final int versaoCatalogo;
  final int versaoPlanta;
  final List<CatalogoVersaoSummary> versoes;
}

class AlocacaoDownloadedFile {
  const AlocacaoDownloadedFile({
    required this.bytes,
    required this.contentType,
  });

  final Uint8List bytes;
  final String contentType;
}
