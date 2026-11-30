import 'dart:convert';

import 'package:flutter/material.dart';

import '../admin/admin_models.dart';
import '../admin/admin_session_controller.dart';
import '../design_system/wayfinder_theme.dart';
import '../design_system/wayfinder_tokens.dart';
import '../planta_editor/file_downloader.dart';
import '../planta_editor/reference_file_picker.dart';
import 'alocacoes_api_client.dart';
import 'alocacoes_controller.dart';
import 'alocacoes_models.dart';

class AlocacoesLojaScreen extends StatefulWidget {
  const AlocacoesLojaScreen({
    super.key,
    required this.loja,
    required this.apiClient,
    required this.sessionController,
    this.acceptedFilePicker,
    this.fileDownloader,
    this.initialProdutoId,
  });

  final LojaSummary loja;
  final AlocacoesApiClient apiClient;
  final AdminSessionController sessionController;
  final AcceptedFilePicker? acceptedFilePicker;
  final FileDownloader? fileDownloader;
  final String? initialProdutoId;

  @override
  State<AlocacoesLojaScreen> createState() => _AlocacoesLojaScreenState();
}

class _AlocacoesLojaScreenState extends State<AlocacoesLojaScreen> {
  late final AlocacoesController _controller;
  final _searchCtrl = TextEditingController();
  final _dicaCtrl = TextEditingController();
  final _csvCtrl = TextEditingController();

  String? _selectedPosicaoId;
  AlocacaoTipo _selectedTipo = AlocacaoTipo.principal;

  @override
  void initState() {
    super.initState();
    _controller = AlocacoesController(
      loja: widget.loja,
      apiClient: widget.apiClient,
      sessionController: widget.sessionController,
      initialProdutoId: widget.initialProdutoId,
    );
    _controller.addListener(_syncDefaults);
    _controller.loadWorkspace();
  }

  void _syncDefaults() {
    if (_controller.posicoes.isEmpty) {
      _selectedPosicaoId = null;
      return;
    }
    final stillExists = _controller.posicoes.any(
      (p) => p.id == _selectedPosicaoId,
    );
    if (!stillExists) {
      _selectedPosicaoId = _controller.posicoes.first.id;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncDefaults);
    _controller.dispose();
    _searchCtrl.dispose();
    _dicaCtrl.dispose();
    _csvCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleDownloadCsvTemplate() async {
    final file = await _controller.fetchCsvTemplate();
    if (file == null) return;
    final downloader = widget.fileDownloader ?? downloadBytesFile;
    await downloader(
      fileName: 'modelo-alocacoes-${widget.loja.codigo}.csv',
      contentType: file.contentType,
      bytes: file.bytes,
    );
  }

  Future<void> _handlePickCsv() async {
    final picker = widget.acceptedFilePicker ?? pickFileWithAccept;
    final picked = await picker(accept: '.csv,text/csv');
    if (!mounted || picked == null) return;
    final decoded = utf8.decode(picked.bytes, allowMalformed: true);
    _csvCtrl.text = decoded;
    _controller.setPendingCsv(content: decoded, fileName: picked.fileName);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final selected = _controller.selectedProduto;
        return Scaffold(
          appBar: AppBar(
            backgroundColor: WayfinderTokens.ink950,
            foregroundColor: WayfinderTokens.paper0,
            title: Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'ALOCACOES · ${widget.loja.codigo} ${widget.loja.nome}',
                  style: WayfinderTypography.display(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: WayfinderTokens.paper0,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: WayfinderTokens.signalVolt,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    'versao_catalogo ${_controller.versaoCatalogo}',
                    style: WayfinderTypography.telemetry(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: WayfinderTokens.ink950,
                    ),
                  ),
                ),
                Text(
                  'versao_planta ${_controller.versaoPlanta}',
                  style: WayfinderTypography.telemetry(
                    fontSize: 11,
                    color: WayfinderTokens.paper200,
                  ),
                ),
              ],
            ),
          ),
          body: Column(
            children: [
              if (_controller.errorMessage != null)
                Container(
                  width: double.infinity,
                  color: WayfinderTokens.statusErrorTint,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Text(
                    _controller.errorMessage!,
                    style: WayfinderTypography.body(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: WayfinderTokens.statusError,
                    ),
                  ),
                ),
              if (_controller.statusMessage != null)
                Container(
                  width: double.infinity,
                  color: WayfinderTokens.statusOkTint,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Text(
                    _controller.statusMessage!,
                    style: WayfinderTypography.body(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: WayfinderTokens.statusOk,
                    ),
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 400,
                        child: _buildProdutosPanel(selected),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildAlocacoesPanel(selected),
                              const SizedBox(height: 14),
                              _buildCsvCard(),
                              const SizedBox(height: 14),
                              _buildVersoesCard(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildProdutosPanel(LojaProdutoCatalogo? selected) {
    final produtos = _controller.produtos;
    return Material(
      color: WayfinderTokens.paper0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: WayfinderTokens.paper200, width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('alocacao-search-field'),
                    controller: _searchCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Buscar Produto',
                      isDense: true,
                    ),
                    onSubmitted: (q) => _controller.loadWorkspace(query: q),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  key: const Key('alocacao-search-btn'),
                  onPressed: _controller.isBusy
                      ? null
                      : () => _controller.loadWorkspace(query: _searchCtrl.text),
                  child: const Text('Buscar'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Produtos da Rede na Loja (${produtos.length})',
              style: WayfinderTypography.display(fontSize: 14),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: produtos.isEmpty
                  ? const Center(
                      child: Text('Nenhum Produto cadastrado na Rede.'),
                    )
                  : ListView.builder(
                      itemCount: produtos.length,
                      itemBuilder: (context, index) {
                        final produto = produtos[index];
                        final isSelected = produto.id == selected?.id;
                        return InkWell(
                          key: Key('alocacao-produto-${produto.codigoInterno}'),
                          onTap: () => _controller.selectProduto(produto),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? WayfinderTokens.signalVoltTint
                                  : WayfinderTokens.paper50,
                              border: Border.all(
                                color: isSelected
                                    ? WayfinderTokens.ink950
                                    : WayfinderTokens.paper200,
                                width: isSelected ? 1.8 : 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      produto.codigoInterno,
                                      style: WayfinderTypography.telemetry(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      produto.disponivelNaLoja
                                          ? 'Disponivel'
                                          : 'Indisponivel',
                                      style: WayfinderTypography.telemetry(
                                        fontSize: 11,
                                        color: produto.disponivelNaLoja
                                            ? WayfinderTokens.statusOk
                                            : WayfinderTokens.statusError,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  produto.nome,
                                  style: WayfinderTypography.body(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '${produto.alocacoes.length} Alocacao(oes)',
                                  style: WayfinderTypography.telemetry(
                                    fontSize: 11,
                                    color: WayfinderTokens.ink600,
                                  ),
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

  Widget _buildAlocacoesPanel(LojaProdutoCatalogo? selected) {
    if (selected == null) {
      return const Material(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Selecione um Produto para gerenciar disponibilidade e Alocacoes.'),
        ),
      );
    }

    final posicoes = _controller.posicoes;
    return Material(
      color: WayfinderTokens.paper0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: WayfinderTokens.paper200, width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${selected.codigoInterno} · ${selected.nome}',
              style: WayfinderTypography.display(fontSize: 16),
            ),
            SwitchListTile(
              key: const Key('alocacao-disponivel-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Produto disponivel nesta Loja'),
              value: selected.disponivelNaLoja,
              onChanged: _controller.isBusy
                  ? null
                  : (v) => _controller.toggleDisponibilidade(selected.id, v),
            ),
            const Divider(),
            Text(
              'Alocacoes na Planta ativa (${selected.alocacoes.length})',
              style: WayfinderTypography.display(fontSize: 14),
            ),
            const SizedBox(height: 6),
            if (selected.alocacoes.isEmpty)
              const Text('Nenhuma Alocacao cadastrada ainda.')
            else
              for (final aloc in selected.alocacoes)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: WayfinderTokens.paper50,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: WayfinderTokens.paper200),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${aloc.posicaoCodigo} (${aloc.tipo.label})${aloc.dica != null ? ' · ${aloc.dica}' : ''}',
                          style: WayfinderTypography.body(fontSize: 13),
                        ),
                      ),
                      TextButton(
                        key: Key('alocacao-delete-${aloc.id}'),
                        onPressed: _controller.isBusy
                            ? null
                            : () => _controller.deleteAlocacao(aloc.id),
                        child: const Text('Remover'),
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: 10),
            if (posicoes.isEmpty)
              const Text('Publique ou salve uma Planta com Posicoes para alocar Produtos.')
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          key: const Key('alocacao-posicao-dropdown'),
                          initialValue: _selectedPosicaoId,
                          items: [
                            for (final pos in posicoes)
                              DropdownMenuItem(
                                value: pos.id,
                                child: Text('${pos.codigo} (${pos.corredor})'),
                              ),
                          ],
                          onChanged: (v) => setState(() => _selectedPosicaoId = v),
                          decoration: const InputDecoration(
                            labelText: 'Posicao na Planta',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<AlocacaoTipo>(
                          key: const Key('alocacao-tipo-dropdown'),
                          initialValue: _selectedTipo,
                          items: [
                            for (final t in AlocacaoTipo.values)
                              DropdownMenuItem(value: t, child: Text(t.label)),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _selectedTipo = v);
                          },
                          decoration: const InputDecoration(
                            labelText: 'Tipo',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('alocacao-dica-field'),
                    controller: _dicaCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Dica opcional (ex.: altura dos olhos)',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ElevatedButton(
                      key: const Key('alocacao-save-btn'),
                      onPressed:
                          _controller.isBusy || _selectedPosicaoId == null
                              ? null
                              : () async {
                                  await _controller.saveAlocacao(
                                    produtoId: selected.id,
                                    posicaoId: _selectedPosicaoId!,
                                    tipo: _selectedTipo,
                                    dica: _dicaCtrl.text.trim().isEmpty
                                        ? null
                                        : _dicaCtrl.text.trim(),
                                  );
                                },
                      child: const Text('Salvar Alocacao'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCsvCard() {
    final preview = _controller.csvPreview;
    return Material(
      color: WayfinderTokens.paper0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: WayfinderTokens.paper200, width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Importacao CSV de Disponibilidade e Alocacoes',
              style: WayfinderTypography.display(fontSize: 15),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const Key('alocacao-csv-modelo-btn'),
                  onPressed:
                      _controller.isBusy ? null : _handleDownloadCsvTemplate,
                  child: const Text('Baixar Planilha Modelo'),
                ),
                OutlinedButton(
                  key: const Key('alocacao-csv-pick-btn'),
                  onPressed: _controller.isBusy ? null : _handlePickCsv,
                  child: const Text('Selecionar CSV'),
                ),
                OutlinedButton(
                  key: const Key('alocacao-csv-preview-btn'),
                  onPressed: _controller.isBusy ? null : _controller.previewCsv,
                  child: const Text('Pre-visualizar Validacao'),
                ),
                ElevatedButton(
                  key: const Key('alocacao-csv-confirm-btn'),
                  onPressed:
                      _controller.canConfirmCsv ? _controller.confirmCsv : null,
                  child: const Text('Confirmar Importacao'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('alocacao-csv-text-field'),
              controller: _csvCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Conteudo CSV da Loja',
                isDense: true,
              ),
              onChanged: (value) => _controller.setPendingCsv(content: value),
            ),
            if (preview != null) ...[
              const SizedBox(height: 8),
              Text(
                'Resumo: ${preview.totalRows} linha(s) · ${preview.validCount} valida(s) · ${preview.errorCount} erro(s)',
                style: WayfinderTypography.telemetry(
                  fontSize: 12,
                  color: preview.errorCount > 0
                      ? WayfinderTokens.statusError
                      : WayfinderTokens.statusOk,
                ),
              ),
              for (final err in preview.errors)
                Text(
                  'Linha ${err.line}: ${err.reason}',
                  style: WayfinderTypography.body(
                    fontSize: 12,
                    color: WayfinderTokens.statusError,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildVersoesCard() {
    final versoes = _controller.versoes;
    return Material(
      color: WayfinderTokens.paper0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: WayfinderTokens.paper200, width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Historico de versao_catalogo (ultimas 5)',
              style: WayfinderTypography.display(fontSize: 15),
            ),
            const SizedBox(height: 8),
            if (versoes.isEmpty)
              const Text('Nenhuma alteracao registrada ainda nesta Loja.')
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final v in versoes)
                    OutlinedButton(
                      key: Key('catalogo-rollback-versao-${v.versaoCatalogo}'),
                      onPressed: _controller.isBusy
                          ? null
                          : () => _controller.rollbackTo(v.versaoCatalogo),
                      child: Text('Reverter cat v${v.versaoCatalogo}'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
