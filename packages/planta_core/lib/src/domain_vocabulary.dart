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

/// Classificacao da `Alocacao` de um `Produto` em uma `Posicao`.
enum AlocacaoTipo {
  principal,
  secundaria,
}
