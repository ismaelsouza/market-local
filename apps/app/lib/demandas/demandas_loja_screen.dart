import 'package:flutter/material.dart';

import '../admin/admin_models.dart';
import '../admin/admin_session_controller.dart';
import '../alocacoes/alocacoes_api_client.dart';
import '../alocacoes/alocacoes_loja_screen.dart';
import '../design_system/wayfinder_theme.dart';
import '../design_system/wayfinder_tokens.dart';
import '../planta_editor/file_downloader.dart';
import '../planta_editor/reference_file_picker.dart';
import 'demandas_api_client.dart';
import 'demandas_models.dart';

class DemandasLojaScreen extends StatefulWidget {
  const DemandasLojaScreen({
    super.key,
    required this.loja,
    required this.demandasApiClient,
    required this.alocacoesApiClient,
    required this.sessionController,
    this.acceptedFilePicker,
    this.fileDownloader,
  });

  final LojaSummary loja;
  final DemandasApiClient demandasApiClient;
  final AlocacoesApiClient alocacoesApiClient;
  final AdminSessionController sessionController;
  final AcceptedFilePicker? acceptedFilePicker;
  final FileDownloader? fileDownloader;

  @override
  State<DemandasLojaScreen> createState() => _DemandasLojaScreenState();
}

class _DemandasLojaScreenState extends State<DemandasLojaScreen> {
  List<DemandaSemLocalizacaoItem> _items = const [];
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final list = await widget.sessionController.runAuthenticated(
        (token) => widget.demandasApiClient.listMaisProcuradosSemLocalizacao(
          accessToken: token,
          lojaId: widget.loja.id,
        ),
        isUnauthorized: (err) =>
            (err is DemandasApiException && err.statusCode == 401) ||
            (err is AdminApiException && err.statusCode == 401),
      );
      if (!mounted) return;
      setState(() {
        _items = list;
        _isLoading = false;
      });
    } on DemandasApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    } on AdminApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    }
  }

  Future<void> _openAlocacaoForProduto(DemandaSemLocalizacaoItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AlocacoesLojaScreen(
          loja: widget.loja,
          apiClient: widget.alocacoesApiClient,
          sessionController: widget.sessionController,
          acceptedFilePicker: widget.acceptedFilePicker,
          fileDownloader: widget.fileDownloader,
          initialProdutoId: item.produtoId,
        ),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: WayfinderTokens.ink950,
        foregroundColor: WayfinderTokens.paper0,
        title: Text(
          'DEMANDAS · ${widget.loja.codigo} ${widget.loja.nome}',
          style: WayfinderTypography.display(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: WayfinderTokens.paper0,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            onPressed: _isLoading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Mais procurados sem localizacao',
              style: WayfinderTypography.display(
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Lista ordenada pelos pedidos enviados pelos Compradores desta Loja. Ao alocar em uma Posicao, o Produto sai desta fila.',
              style: WayfinderTypography.body(
                fontSize: 13,
                color: WayfinderTokens.ink600,
              ),
            ),
            const SizedBox(height: 12),
            if (_errorMessage != null)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: WayfinderTokens.statusErrorTint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _errorMessage!,
                  style: WayfinderTypography.body(
                    fontSize: 13,
                    color: WayfinderTokens.statusError,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _items.isEmpty
                      ? Center(
                          child: Text(
                            'Nenhum Produto sem localizacao com demanda pendente nesta Loja.',
                            style: WayfinderTypography.body(
                              fontSize: 14,
                              color: WayfinderTokens.ink600,
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _items.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final item = _items[index];
                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: WayfinderTokens.ink950,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            '${item.totalDemandas}',
                                            style: WayfinderTypography.telemetry(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700,
                                              color: WayfinderTokens.signalVolt,
                                            ),
                                          ),
                                          Text(
                                            '${item.avisarLojaCount} avisos',
                                            style: WayfinderTypography.telemetry(
                                              fontSize: 10,
                                              color: WayfinderTokens.paper0,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${item.codigoInterno} · ${item.nome}',
                                            style: WayfinderTypography.display(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          if (item.categoria != null ||
                                              item.marca != null)
                                            Text(
                                              [
                                                if (item.marca != null)
                                                  item.marca!,
                                                if (item.categoria != null)
                                                  item.categoria!,
                                              ].join(' · '),
                                              style: WayfinderTypography.body(
                                                fontSize: 12,
                                                color: WayfinderTokens.ink600,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    ElevatedButton(
                                      key: Key('demanda-mapear-${item.produtoId}'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: WayfinderTokens.ink950,
                                        foregroundColor:
                                            WayfinderTokens.signalVolt,
                                      ),
                                      onPressed: () =>
                                          _openAlocacaoForProduto(item),
                                      child: const Text('Cadastrar Posicao'),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
