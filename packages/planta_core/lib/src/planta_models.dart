import 'domain_vocabulary.dart';
import 'metric_point.dart';

/// Parametros opcionais de georreferenciamento afim da `Planta`.
class GeorreferenciamentoAfim {
  const GeorreferenciamentoAfim({
    required this.latitude,
    required this.longitude,
    required this.azimute,
  });

  factory GeorreferenciamentoAfim.fromJson(Map<String, dynamic> json) {
    final lat = (json['latitude'] as num).toDouble();
    final lon = (json['longitude'] as num).toDouble();
    final azimute = (json['azimute'] as num).toDouble();
    if (lat < -90 || lat > 90) {
      throw ArgumentError.value(lat, 'latitude', 'Latitude fora de [-90, 90]');
    }
    if (lon < -180 || lon > 180) {
      throw ArgumentError.value(lon, 'longitude', 'Longitude fora de [-180, 180]');
    }
    if (azimute < 0 || azimute >= 360) {
      throw ArgumentError.value(azimute, 'azimute', 'Azimute fora de [0, 360)');
    }
    return GeorreferenciamentoAfim(
      latitude: lat,
      longitude: lon,
      azimute: azimute,
    );
  }

  final double latitude;
  final double longitude;
  final double azimute;

  Map<String, dynamic> toJson() => {
        'latitude': latitude,
        'longitude': longitude,
        'azimute': azimute,
      };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is GeorreferenciamentoAfim &&
            other.latitude == latitude &&
            other.longitude == longitude &&
            other.azimute == azimute;
  }

  @override
  int get hashCode => Object.hash(latitude, longitude, azimute);
}

/// Camada auxiliar de imagem ou PDF calibrada em dois pontos (apenas editor).
class ReferenciaFundoCalibracao {
  const ReferenciaFundoCalibracao({
    this.storageKey,
    required this.fileName,
    required this.contentType,
    this.opacity = 0.45,
    required this.pontoAPx,
    required this.pontoBPx,
    required this.distanciaMetros,
    required this.metrosPorPixel,
  });

  factory ReferenciaFundoCalibracao.fromJson(Map<String, dynamic> json) {
    final pontoA = json['ponto_a_px'] as Map<String, dynamic>;
    final pontoB = json['ponto_b_px'] as Map<String, dynamic>;
    return ReferenciaFundoCalibracao(
      storageKey: json['storage_key'] as String?,
      fileName: json['file_name'] as String,
      contentType: json['content_type'] as String,
      opacity: (json['opacity'] as num?)?.toDouble() ?? 0.45,
      pontoAPx: MetricPoint(
        (pontoA['x'] as num).toDouble(),
        (pontoA['y'] as num).toDouble(),
      ),
      pontoBPx: MetricPoint(
        (pontoB['x'] as num).toDouble(),
        (pontoB['y'] as num).toDouble(),
      ),
      distanciaMetros: (json['distancia_metros'] as num).toDouble(),
      metrosPorPixel: (json['metros_por_pixel'] as num).toDouble(),
    );
  }

  final String? storageKey;
  final String fileName;
  final String contentType;
  final double opacity;
  final MetricPoint pontoAPx;
  final MetricPoint pontoBPx;
  final double distanciaMetros;
  final double metrosPorPixel;

  Map<String, dynamic> toJson() => {
        if (storageKey != null) 'storage_key': storageKey,
        'file_name': fileName,
        'content_type': contentType,
        'opacity': opacity,
        'ponto_a_px': {'x': pontoAPx.x, 'y': pontoAPx.y},
        'ponto_b_px': {'x': pontoBPx.x, 'y': pontoBPx.y},
        'distancia_metros': distanciaMetros,
        'metros_por_pixel': metrosPorPixel,
      };
}

/// Retangulo alinhado aos eixos em coordenadas metricas locais.
class MetricRect {
  const MetricRect({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final double x;
  final double y;
  final double width;
  final double height;

  double get left => x;
  double get top => y;
  double get right => x + width;
  double get bottom => y + height;

  bool overlaps(MetricRect other, {double epsilon = 1e-6}) {
    final overlapX = _min(right, other.right) - _max(left, other.left);
    final overlapY = _min(bottom, other.bottom) - _max(top, other.top);
    return overlapX > epsilon && overlapY > epsilon;
  }

  bool containsPoint(MetricPoint point, {double epsilon = 1e-6}) {
    return point.x >= left - epsilon &&
        point.x <= right + epsilon &&
        point.y >= top - epsilon &&
        point.y <= bottom + epsilon;
  }

  static double _min(double a, double b) => a < b ? a : b;
  static double _max(double a, double b) => a > b ? a : b;
}

enum OpeningKind {
  entradaPrincipal('entrada_principal'),
  saida('saida'),
  passagem('passagem');

  const OpeningKind(this.wireName);

  final String wireName;

  static OpeningKind fromWire(String raw) {
    return OpeningKind.values.firstWhere(
      (k) => k.wireName == raw,
      orElse: () => throw ArgumentError.value(raw, 'kind', 'OpeningKind invalido'),
    );
  }
}

enum GondolaLados {
  ambos('ambos'),
  esquerda('esquerda'),
  direita('direita');

  const GondolaLados(this.wireName);

  final String wireName;

  static GondolaLados fromWire(String raw) {
    return GondolaLados.values.firstWhere(
      (l) => l.wireName == raw,
      orElse: () => throw ArgumentError.value(raw, 'lados', 'GondolaLados invalido'),
    );
  }
}

enum FixtureKind {
  caixa('caixa'),
  balcao('balcao'),
  ilha('ilha'),
  pilar('pilar'),
  paredeInterna('parede_interna');

  const FixtureKind(this.wireName);

  final String wireName;

  static FixtureKind fromWire(String raw) {
    return FixtureKind.values.firstWhere(
      (k) => k.wireName == raw,
      orElse: () => throw ArgumentError.value(raw, 'kind', 'FixtureKind invalido'),
    );
  }
}

enum AnchorFamily {
  tagStandard41h12('tagStandard41h12'),
  tag36h11('tag36h11');

  const AnchorFamily(this.wireName);

  final String wireName;

  static AnchorFamily fromWire(String raw) {
    return AnchorFamily.values.firstWhere(
      (f) => f.wireName == raw,
      orElse: () =>
          throw ArgumentError.value(raw, 'familia', 'AnchorFamily invalida'),
    );
  }
}

enum AnchorSuggestionReason {
  extremidade('extremidade'),
  cabeceira('cabeceira'),
  trechoMedio('trecho_medio');

  const AnchorSuggestionReason(this.wireName);

  final String wireName;
}

class AnchorSuggestion {
  const AnchorSuggestion({
    required this.id,
    required this.x,
    required this.y,
    required this.rotation,
    required this.reason,
    required this.gondolaId,
  });

  final String id;
  final double x;
  final double y;
  final int rotation;
  final AnchorSuggestionReason reason;
  final String gondolaId;
}

sealed class PlantaBlock {
  const PlantaBlock({required this.id});

  factory PlantaBlock.fromJson(Map<String, dynamic> json) {
    final rawType = json['type'] as String;
    switch (rawType) {
      case 'walkable_boundary':
        return WalkableBoundaryBlock(
          id: json['id'] as String,
          x: (json['x'] as num).toDouble(),
          y: (json['y'] as num).toDouble(),
          width: (json['width'] as num).toDouble(),
          height: (json['height'] as num).toDouble(),
          label: json['label'] as String?,
        );
      case 'opening':
        return OpeningBlock(
          id: json['id'] as String,
          x: (json['x'] as num).toDouble(),
          y: (json['y'] as num).toDouble(),
          width: (json['width'] as num).toDouble(),
          rotation: (json['rotation'] as num?)?.toInt() ?? 0,
          kind: OpeningKind.fromWire(json['kind'] as String),
          label: json['label'] as String?,
        );
      case 'gondola_run':
        final rawRemoved = json['removed_posicao_ids'] as List<dynamic>? ?? const [];
        return GondolaRunBlock(
          id: json['id'] as String,
          x: (json['x'] as num).toDouble(),
          y: (json['y'] as num).toDouble(),
          length: (json['length'] as num).toDouble(),
          depth: (json['depth'] as num).toDouble(),
          rotation: (json['rotation'] as num?)?.toInt() ?? 0,
          corredor: json['corredor'] as String,
          modulos: (json['modulos'] as num).toInt(),
          lados: GondolaLados.fromWire(json['lados'] as String),
          secaoId: json['secao_id'] as String?,
          removedPosicaoIds: rawRemoved.map((e) => e as String).toSet(),
        );
      case 'fixture_block':
        return FixtureBlock(
          id: json['id'] as String,
          x: (json['x'] as num).toDouble(),
          y: (json['y'] as num).toDouble(),
          width: (json['width'] as num).toDouble(),
          height: (json['height'] as num).toDouble(),
          rotation: (json['rotation'] as num?)?.toInt() ?? 0,
          kind: FixtureKind.fromWire(json['kind'] as String),
          label: json['label'] as String?,
        );
      case 'section':
        return SectionBlock(
          id: json['id'] as String,
          x: (json['x'] as num).toDouble(),
          y: (json['y'] as num).toDouble(),
          width: (json['width'] as num).toDouble(),
          height: (json['height'] as num).toDouble(),
          nome: json['nome'] as String,
          corHex: json['cor_hex'] as String?,
        );
      case 'anchor':
        final double tamanhoCm =
            (json['tamanho_cm'] as num?)?.toDouble() ?? 14.0;
        if (tamanhoCm < 12.0 || tamanhoCm > 15.0) {
          throw ArgumentError.value(
            tamanhoCm,
            'tamanho_cm',
            'Tamanho fisico da Ancora deve estar entre 12 e 15 cm',
          );
        }
        final rawFamilia = json['familia'] as String?;
        return AnchorBlock(
          id: json['id'] as String,
          codigo: json['codigo'] as String,
          x: (json['x'] as num).toDouble(),
          y: (json['y'] as num).toDouble(),
          rotation: (json['rotation'] as num?)?.toInt() ?? 0,
          ativa: (json['ativa'] as bool?) ?? true,
          tamanhoCm: tamanhoCm,
          familia: rawFamilia == null
              ? AnchorFamily.tagStandard41h12
              : AnchorFamily.fromWire(rawFamilia),
          tagId: (json['tag_id'] as num?)?.toInt(),
          label: json['label'] as String?,
        );
      default:
        throw ArgumentError.value(rawType, 'type', 'Bloco parametrico desconhecido');
    }
  }

  final String id;

  PlantaBlockType get type;

  Map<String, dynamic> toJson();
}

class WalkableBoundaryBlock extends PlantaBlock {
  const WalkableBoundaryBlock({
    required super.id,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.label,
  });

  final double x;
  final double y;
  final double width;
  final double height;
  final String? label;

  @override
  PlantaBlockType get type => PlantaBlockType.walkableBoundary;

  WalkableBoundaryBlock copyWith({
    double? x,
    double? y,
    double? width,
    double? height,
    String? label,
    bool clearLabel = false,
  }) {
    return WalkableBoundaryBlock(
      id: id,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      label: clearLabel ? null : (label ?? this.label),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.wireName,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        if (label != null) 'label': label,
      };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is WalkableBoundaryBlock &&
            other.id == id &&
            other.x == x &&
            other.y == y &&
            other.width == width &&
            other.height == height &&
            other.label == label;
  }

  @override
  int get hashCode => Object.hash(id, x, y, width, height, label);
}

class OpeningBlock extends PlantaBlock {
  const OpeningBlock({
    required super.id,
    required this.x,
    required this.y,
    required this.width,
    required this.rotation,
    required this.kind,
    this.label,
  });

  final double x;
  final double y;
  final double width;
  final int rotation;
  final OpeningKind kind;
  final String? label;

  @override
  PlantaBlockType get type => PlantaBlockType.opening;

  OpeningBlock copyWith({
    double? x,
    double? y,
    double? width,
    int? rotation,
    OpeningKind? kind,
    String? label,
    bool clearLabel = false,
  }) {
    return OpeningBlock(
      id: id,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      rotation: rotation ?? this.rotation,
      kind: kind ?? this.kind,
      label: clearLabel ? null : (label ?? this.label),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.wireName,
        'x': x,
        'y': y,
        'width': width,
        'rotation': rotation,
        'kind': kind.wireName,
        if (label != null) 'label': label,
      };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is OpeningBlock &&
            other.id == id &&
            other.x == x &&
            other.y == y &&
            other.width == width &&
            other.rotation == rotation &&
            other.kind == kind &&
            other.label == label;
  }

  @override
  int get hashCode => Object.hash(id, x, y, width, rotation, kind, label);
}

class GondolaRunBlock extends PlantaBlock {
  const GondolaRunBlock({
    required super.id,
    required this.x,
    required this.y,
    required this.length,
    required this.depth,
    required this.rotation,
    required this.corredor,
    required this.modulos,
    required this.lados,
    this.secaoId,
    this.removedPosicaoIds = const {},
  });

  final double x;
  final double y;
  final double length;
  final double depth;
  final int rotation;
  final String corredor;
  final int modulos;
  final GondolaLados lados;
  final String? secaoId;
  final Set<String> removedPosicaoIds;

  @override
  PlantaBlockType get type => PlantaBlockType.gondolaRun;

  GondolaRunBlock copyWith({
    double? x,
    double? y,
    double? length,
    double? depth,
    int? rotation,
    String? corredor,
    int? modulos,
    GondolaLados? lados,
    String? secaoId,
    bool clearSecaoId = false,
    Set<String>? removedPosicaoIds,
  }) {
    return GondolaRunBlock(
      id: id,
      x: x ?? this.x,
      y: y ?? this.y,
      length: length ?? this.length,
      depth: depth ?? this.depth,
      rotation: rotation ?? this.rotation,
      corredor: corredor ?? this.corredor,
      modulos: modulos ?? this.modulos,
      lados: lados ?? this.lados,
      secaoId: clearSecaoId ? null : (secaoId ?? this.secaoId),
      removedPosicaoIds: removedPosicaoIds ?? this.removedPosicaoIds,
    );
  }

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.wireName,
        'x': x,
        'y': y,
        'length': length,
        'depth': depth,
        'rotation': rotation,
        'corredor': corredor,
        'modulos': modulos,
        'lados': lados.wireName,
        if (secaoId != null) 'secao_id': secaoId,
        if (removedPosicaoIds.isNotEmpty)
          'removed_posicao_ids': removedPosicaoIds.toList()..sort(),
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! GondolaRunBlock) return false;
    return other.id == id &&
        other.x == x &&
        other.y == y &&
        other.length == length &&
        other.depth == depth &&
        other.rotation == rotation &&
        other.corredor == corredor &&
        other.modulos == modulos &&
        other.lados == lados &&
        other.secaoId == secaoId &&
        other.removedPosicaoIds.length == removedPosicaoIds.length &&
        other.removedPosicaoIds.containsAll(removedPosicaoIds);
  }

  @override
  int get hashCode => Object.hash(
        id,
        x,
        y,
        length,
        depth,
        rotation,
        corredor,
        modulos,
        lados,
        secaoId,
        Object.hashAllUnordered(removedPosicaoIds),
      );
}

class FixtureBlock extends PlantaBlock {
  const FixtureBlock({
    required super.id,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.rotation,
    required this.kind,
    this.label,
  });

  final double x;
  final double y;
  final double width;
  final double height;
  final int rotation;
  final FixtureKind kind;
  final String? label;

  @override
  PlantaBlockType get type => PlantaBlockType.fixtureBlock;

  FixtureBlock copyWith({
    double? x,
    double? y,
    double? width,
    double? height,
    int? rotation,
    FixtureKind? kind,
    String? label,
    bool clearLabel = false,
  }) {
    return FixtureBlock(
      id: id,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      rotation: rotation ?? this.rotation,
      kind: kind ?? this.kind,
      label: clearLabel ? null : (label ?? this.label),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.wireName,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'rotation': rotation,
        'kind': kind.wireName,
        if (label != null) 'label': label,
      };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is FixtureBlock &&
            other.id == id &&
            other.x == x &&
            other.y == y &&
            other.width == width &&
            other.height == height &&
            other.rotation == rotation &&
            other.kind == kind &&
            other.label == label;
  }

  @override
  int get hashCode => Object.hash(id, x, y, width, height, rotation, kind, label);
}

class SectionBlock extends PlantaBlock {
  const SectionBlock({
    required super.id,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.nome,
    this.corHex,
  });

  final double x;
  final double y;
  final double width;
  final double height;
  final String nome;
  final String? corHex;

  @override
  PlantaBlockType get type => PlantaBlockType.section;

  SectionBlock copyWith({
    double? x,
    double? y,
    double? width,
    double? height,
    String? nome,
    String? corHex,
    bool clearCorHex = false,
  }) {
    return SectionBlock(
      id: id,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      nome: nome ?? this.nome,
      corHex: clearCorHex ? null : (corHex ?? this.corHex),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.wireName,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'nome': nome,
        if (corHex != null) 'cor_hex': corHex,
      };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is SectionBlock &&
            other.id == id &&
            other.x == x &&
            other.y == y &&
            other.width == width &&
            other.height == height &&
            other.nome == nome &&
            other.corHex == corHex;
  }

  @override
  int get hashCode => Object.hash(id, x, y, width, height, nome, corHex);
}

class AnchorBlock extends PlantaBlock {
  const AnchorBlock({
    required super.id,
    required this.codigo,
    required this.x,
    required this.y,
    required this.rotation,
    required this.ativa,
    this.tamanhoCm = 14.0,
    this.familia = AnchorFamily.tagStandard41h12,
    this.tagId,
    this.label,
  });

  final String codigo;
  final double x;
  final double y;
  final int rotation;
  final bool ativa;
  final double tamanhoCm;
  final AnchorFamily familia;
  final int? tagId;
  final String? label;

  @override
  PlantaBlockType get type => PlantaBlockType.anchor;

  AnchorBlock copyWith({
    String? codigo,
    double? x,
    double? y,
    int? rotation,
    bool? ativa,
    double? tamanhoCm,
    AnchorFamily? familia,
    int? tagId,
    bool clearTagId = false,
    String? label,
    bool clearLabel = false,
  }) {
    return AnchorBlock(
      id: id,
      codigo: codigo ?? this.codigo,
      x: x ?? this.x,
      y: y ?? this.y,
      rotation: rotation ?? this.rotation,
      ativa: ativa ?? this.ativa,
      tamanhoCm: tamanhoCm ?? this.tamanhoCm,
      familia: familia ?? this.familia,
      tagId: clearTagId ? null : (tagId ?? this.tagId),
      label: clearLabel ? null : (label ?? this.label),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.wireName,
        'codigo': codigo,
        'x': x,
        'y': y,
        'rotation': rotation,
        'ativa': ativa,
        'tamanho_cm': tamanhoCm,
        'familia': familia.wireName,
        if (tagId != null) 'tag_id': tagId,
        if (label != null) 'label': label,
      };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AnchorBlock &&
            other.id == id &&
            other.codigo == codigo &&
            other.x == x &&
            other.y == y &&
            other.rotation == rotation &&
            other.ativa == ativa &&
            other.tamanhoCm == tamanhoCm &&
            other.familia == familia &&
            other.tagId == tagId &&
            other.label == label;
  }

  @override
  int get hashCode => Object.hash(
        id,
        codigo,
        x,
        y,
        rotation,
        ativa,
        tamanhoCm,
        familia,
        tagId,
        label,
      );
}

/// Posicao comercial gerada automaticamente por um `gondola_run`.
class GeneratedPosicao {
  const GeneratedPosicao({
    required this.id,
    required this.gondolaId,
    required this.codigo,
    required this.corredor,
    required this.lado,
    this.secaoId,
    required this.ponto,
    required this.parada,
  });

  final String id;
  final String gondolaId;
  final String codigo;
  final String corredor;
  final String lado;
  final String? secaoId;
  final MetricPoint ponto;
  final MetricPoint parada;

  Map<String, dynamic> toJson() => {
        'id': id,
        'gondola_id': gondolaId,
        'codigo': codigo,
        'corredor': corredor,
        'lado': lado,
        if (secaoId != null) 'secao_id': secaoId,
        'ponto': {'x': ponto.x, 'y': ponto.y},
        'parada': {'x': parada.x, 'y': parada.y},
      };
}

/// Documento metrico canonico da `Planta`.
class PlantaDocument {
  const PlantaDocument({
    this.schemaVersion = 1,
    required this.blocks,
    this.georreferenciamento,
  });

  factory PlantaDocument.fromJson(Map<String, dynamic> json) {
    final rawBlocks = json['blocks'] as List<dynamic>? ?? const [];
    final rawGeoref = json['georreferenciamento'] as Map<String, dynamic>?;
    return PlantaDocument(
      schemaVersion: (json['schema_version'] as num?)?.toInt() ?? 1,
      blocks: rawBlocks
          .map((e) => PlantaBlock.fromJson(e as Map<String, dynamic>))
          .toList(),
      georreferenciamento: rawGeoref == null
          ? null
          : GeorreferenciamentoAfim.fromJson(rawGeoref),
    );
  }

  final int schemaVersion;
  final List<PlantaBlock> blocks;
  final GeorreferenciamentoAfim? georreferenciamento;

  PlantaDocument copyWith({
    int? schemaVersion,
    List<PlantaBlock>? blocks,
    GeorreferenciamentoAfim? georreferenciamento,
    bool clearGeorreferenciamento = false,
  }) {
    return PlantaDocument(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      blocks: blocks ?? this.blocks,
      georreferenciamento: clearGeorreferenciamento
          ? null
          : (georreferenciamento ?? this.georreferenciamento),
    );
  }

  Map<String, dynamic> toJson() => {
        'schema_version': schemaVersion,
        'blocks': blocks.map((b) => b.toJson()).toList(),
        if (georreferenciamento != null)
          'georreferenciamento': georreferenciamento!.toJson(),
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PlantaDocument) return false;
    if (other.schemaVersion != schemaVersion ||
        other.georreferenciamento != georreferenciamento ||
        other.blocks.length != blocks.length) {
      return false;
    }
    for (int i = 0; i < blocks.length; i++) {
      if (other.blocks[i] != blocks[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        georreferenciamento,
        Object.hashAll(blocks),
      );
}
