import 'dart:typed_data';

class ProdutoCatalogo {
  const ProdutoCatalogo({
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
    this.disponivel = true,
  });

  factory ProdutoCatalogo.fromJson(Map<String, dynamic> json) {
    final rawSinonimos = json['sinonimos'] as List<dynamic>? ?? const [];
    final rawEans = json['eans'] as List<dynamic>? ?? const [];
    return ProdutoCatalogo(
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
      disponivel: (json['disponivel'] as bool?) ?? true,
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
  final bool disponivel;
}

class ProdutoDraftInput {
  const ProdutoDraftInput({
    required this.codigoInterno,
    required this.nome,
    this.marca,
    this.categoria,
    this.eans = const [],
    this.sinonimos = const [],
    this.disponivel = true,
  });

  final String codigoInterno;
  final String nome;
  final String? marca;
  final String? categoria;
  final List<String> eans;
  final List<String> sinonimos;
  final bool disponivel;

  Map<String, dynamic> toJson() => {
        'codigo_interno': codigoInterno,
        'nome': nome,
        if (marca != null) 'marca': marca,
        if (categoria != null) 'categoria': categoria,
        'eans': eans,
        'sinonimos': sinonimos,
        'disponivel': disponivel,
      };
}

class CsvLineError {
  const CsvLineError({
    required this.line,
    required this.reason,
  });

  factory CsvLineError.fromJson(Map<String, dynamic> json) {
    return CsvLineError(
      line: (json['line'] as num).toInt(),
      reason: json['reason'] as String,
    );
  }

  final int line;
  final String reason;
}

class CsvPreviewRowItem {
  const CsvPreviewRowItem({
    required this.line,
    required this.codigoInterno,
    required this.nome,
    this.marca,
    this.categoria,
    this.eans = const [],
    this.sinonimos = const [],
  });

  factory CsvPreviewRowItem.fromJson(Map<String, dynamic> json) {
    final rawEans = json['eans'] as List<dynamic>? ?? const [];
    final rawSinonimos = json['sinonimos'] as List<dynamic>? ?? const [];
    return CsvPreviewRowItem(
      line: (json['line'] as num).toInt(),
      codigoInterno: json['codigo_interno'] as String,
      nome: json['nome'] as String,
      marca: json['marca'] as String?,
      categoria: json['categoria'] as String?,
      eans: rawEans.map((e) => e as String).toList(),
      sinonimos: rawSinonimos.map((e) => e as String).toList(),
    );
  }

  final int line;
  final String codigoInterno;
  final String nome;
  final String? marca;
  final String? categoria;
  final List<String> eans;
  final List<String> sinonimos;
}

class CsvPreviewResult {
  const CsvPreviewResult({
    required this.totalRows,
    required this.validCount,
    required this.errorCount,
    required this.errors,
    required this.previewRows,
  });

  factory CsvPreviewResult.fromJson(Map<String, dynamic> json) {
    final rawErrors = json['errors'] as List<dynamic>? ?? const [];
    final rawRows = json['preview_rows'] as List<dynamic>? ?? const [];
    return CsvPreviewResult(
      totalRows: (json['total_rows'] as num).toInt(),
      validCount: (json['valid_count'] as num).toInt(),
      errorCount: (json['error_count'] as num).toInt(),
      errors: rawErrors
          .map((e) => CsvLineError.fromJson(e as Map<String, dynamic>))
          .toList(),
      previewRows: rawRows
          .map((e) => CsvPreviewRowItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  final int totalRows;
  final int validCount;
  final int errorCount;
  final List<CsvLineError> errors;
  final List<CsvPreviewRowItem> previewRows;
}

class CsvConfirmResult {
  const CsvConfirmResult({
    required this.importedCount,
    required this.createdCount,
    required this.updatedCount,
  });

  factory CsvConfirmResult.fromJson(Map<String, dynamic> json) {
    return CsvConfirmResult(
      importedCount: (json['imported_count'] as num).toInt(),
      createdCount: (json['created_count'] as num).toInt(),
      updatedCount: (json['updated_count'] as num).toInt(),
    );
  }

  final int importedCount;
  final int createdCount;
  final int updatedCount;
}

class CatalogoDownloadedFile {
  const CatalogoDownloadedFile({
    required this.bytes,
    required this.contentType,
  });

  final Uint8List bytes;
  final String contentType;
}
