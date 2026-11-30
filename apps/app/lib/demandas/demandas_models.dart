class DemandaSemLocalizacaoItem {
  const DemandaSemLocalizacaoItem({
    required this.produtoId,
    required this.codigoInterno,
    required this.nome,
    this.marca,
    this.categoria,
    required this.avisarLojaCount,
    required this.buscaSemAlocacaoCount,
    required this.totalDemandas,
    required this.ultimaDemandaEm,
  });

  final String produtoId;
  final String codigoInterno;
  final String nome;
  final String? marca;
  final String? categoria;
  final int avisarLojaCount;
  final int buscaSemAlocacaoCount;
  final int totalDemandas;
  final DateTime ultimaDemandaEm;

  factory DemandaSemLocalizacaoItem.fromJson(Map<String, dynamic> json) {
    return DemandaSemLocalizacaoItem(
      produtoId: json['produto_id'] as String,
      codigoInterno: json['codigo_interno'] as String,
      nome: json['nome'] as String,
      marca: json['marca'] as String?,
      categoria: json['categoria'] as String?,
      avisarLojaCount: (json['avisar_loja_count'] as num).toInt(),
      buscaSemAlocacaoCount: (json['busca_sem_alocacao_count'] as num).toInt(),
      totalDemandas: (json['total_demandas'] as num).toInt(),
      ultimaDemandaEm: DateTime.parse(json['ultima_demanda_em'] as String),
    );
  }
}
