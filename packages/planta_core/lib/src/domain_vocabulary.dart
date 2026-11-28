/// Os 6 blocos parametricos fechados permitidos na `Planta`.
enum PlantaBlockType {
  walkableBoundary('walkable_boundary'),
  opening('opening'),
  gondolaRun('gondola_run'),
  fixtureBlock('fixture_block'),
  section('section'),
  anchor('anchor');

  const PlantaBlockType(this.wireName);

  final String wireName;
}

/// Niveis de confianca indoor exibidos ao `Comprador`.
enum ConfiancaIndoor {
  semCalibracao,
  alta,
  media,
  perdida,
}

/// Classificacao da `Alocacao` de um `Produto` em uma `Posicao`.
enum AlocacaoTipo {
  principal,
  secundaria,
}

/// Contadores inteiros independentes de versao publicada por `Loja`.
class PlantaVersionRef {
  const PlantaVersionRef({
    required this.versaoPlanta,
    required this.versaoCatalogo,
  });

  final int versaoPlanta;
  final int versaoCatalogo;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is PlantaVersionRef &&
            other.versaoPlanta == versaoPlanta &&
            other.versaoCatalogo == versaoCatalogo;
  }

  @override
  int get hashCode => Object.hash(versaoPlanta, versaoCatalogo);
}
