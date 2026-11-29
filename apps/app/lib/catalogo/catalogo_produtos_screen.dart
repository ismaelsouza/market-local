import 'dart:convert';

import 'package:flutter/material.dart';

import '../admin/admin_session_controller.dart';
import '../design_system/wayfinder_theme.dart';
import '../design_system/wayfinder_tokens.dart';
import '../planta_editor/file_downloader.dart';
import '../planta_editor/reference_file_picker.dart';
import 'catalogo_api_client.dart';
import 'catalogo_controller.dart';
import 'catalogo_models.dart';

class CatalogoProdutosScreen extends StatefulWidget {
  const CatalogoProdutosScreen({
    super.key,
    required this.apiClient,
    required this.sessionController,
    this.acceptedFilePicker,
    this.fileDownloader,
  });

  final CatalogoApiClient apiClient;
  final AdminSessionController sessionController;
  final AcceptedFilePicker? acceptedFilePicker;
  final FileDownloader? fileDownloader;

  @override
  State<CatalogoProdutosScreen> createState() => _CatalogoProdutosScreenState();
}

class _CatalogoProdutosScreenState extends State<CatalogoProdutosScreen> {
  late final CatalogoController _controller;

  final _searchCtrl = TextEditingController();
  final _codigoCtrl = TextEditingController();
  final _nomeCtrl = TextEditingController();
  final _marcaCtrl = TextEditingController();
  final _categoriaCtrl = TextEditingController();
  final _eansCtrl = TextEditingController();
  final _sinonimosCtrl = TextEditingController();
  final _csvCtrl = TextEditingController();

  bool _disponivel = true;
  String? _localValidationError;
  String? _loadedProdutoId;

  @override
  void initState() {
    super.initState();
    _controller = CatalogoController(
      apiClient: widget.apiClient,
      sessionController: widget.sessionController,
    );
    _controller.addListener(_syncSelectedForm);
    _controller.loadProdutos();
  }

  void _syncSelectedForm() {
    final selected = _controller.selectedProduto;
    final selectedId = selected?.id;
    if (selectedId == _loadedProdutoId) return;
    _loadedProdutoId = selectedId;
    if (selected == null) {
      _codigoCtrl.clear();
      _nomeCtrl.clear();
      _marcaCtrl.clear();
      _categoriaCtrl.clear();
      _eansCtrl.clear();
      _sinonimosCtrl.clear();
      _disponivel = true;
    } else {
      _codigoCtrl.text = selected.codigoInterno;
      _nomeCtrl.text = selected.nome;
      _marcaCtrl.text = selected.marca ?? '';
      _categoriaCtrl.text = selected.categoria ?? '';
      _eansCtrl.text = selected.eans.join(', ');
      _sinonimosCtrl.text = selected.sinonimos.join(', ');
      _disponivel = selected.disponivel;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncSelectedForm);
    _controller.dispose();
    _searchCtrl.dispose();
    _codigoCtrl.dispose();
    _nomeCtrl.dispose();
    _marcaCtrl.dispose();
    _categoriaCtrl.dispose();
    _eansCtrl.dispose();
    _sinonimosCtrl.dispose();
    _csvCtrl.dispose();
    super.dispose();
  }

  List<String> _splitListField(String raw) {
    return raw
        .split(RegExp(r'[,;|]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  Future<void> _handleSaveProduto() async {
    final codigo = _codigoCtrl.text.trim();
    final nome = _nomeCtrl.text.trim();
    if (codigo.isEmpty || nome.isEmpty) {
      setState(() {
        _localValidationError = 'Informe codigo_interno e nome do Produto.';
      });
      return;
    }
    setState(() => _localValidationError = null);

    final marca = _marcaCtrl.text.trim();
    final categoria = _categoriaCtrl.text.trim();
    await _controller.saveProduto(
      produtoId: _controller.selectedProduto?.id,
      draft: ProdutoDraftInput(
        codigoInterno: codigo,
        nome: nome,
        marca: marca.isEmpty ? null : marca,
        categoria: categoria.isEmpty ? null : categoria,
        eans: _splitListField(_eansCtrl.text),
        sinonimos: _splitListField(_sinonimosCtrl.text),
        disponivel: _disponivel,
      ),
    );
  }

  Future<void> _handleUploadFoto() async {
    if (_controller.selectedProduto == null) return;
    final picker = widget.acceptedFilePicker ?? pickFileWithAccept;
    final picked = await picker(accept: 'image/png,image/jpeg,image/webp');
    if (!mounted || picked == null) return;
    await _controller.uploadFotoForSelected(
      fileName: picked.fileName,
      contentType: picked.contentType,
      bytes: picked.bytes,
    );
  }

  Future<void> _handleDownloadCsvTemplate() async {
    final file = await _controller.fetchCsvTemplate();
    if (file == null) return;
    final downloader = widget.fileDownloader ?? downloadBytesFile;
    await downloader(
      fileName: 'modelo-catalogo-produtos.csv',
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
        final error = _localValidationError ?? _controller.errorMessage;
        return Scaffold(
          appBar: AppBar(
            backgroundColor: WayfinderTokens.ink950,
            foregroundColor: WayfinderTokens.paper0,
            title: Text(
              'CATALOGO DE PRODUTOS DA REDE',
              style: WayfinderTypography.display(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: WayfinderTokens.paper0,
              ),
            ),
          ),
          body: Column(
            children: [
              if (error != null)
                Container(
                  width: double.infinity,
                  color: WayfinderTokens.statusErrorTint,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Text(
                    error,
                    style: WayfinderTypography.body(
                      color: WayfinderTokens.statusError,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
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
                      color: WayfinderTokens.statusOk,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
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
                        width: 420,
                        child: _buildProdutosListPanel(),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildProdutoFormCard(),
                              const SizedBox(height: 14),
                              _buildCsvImportCard(),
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

  Widget _buildProdutosListPanel() {
    final produtos = _controller.produtos;
    final selectedId = _controller.selectedProduto?.id;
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
                    key: const Key('catalogo-search-field'),
                    controller: _searchCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Buscar por codigo, nome, EAN ou sinonimo',
                      isDense: true,
                    ),
                    onSubmitted: (q) => _controller.loadProdutos(query: q),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  key: const Key('catalogo-search-btn'),
                  onPressed: _controller.isBusy
                      ? null
                      : () => _controller.loadProdutos(query: _searchCtrl.text),
                  child: const Text('Buscar'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Produtos (${produtos.length})',
                  style: WayfinderTypography.display(fontSize: 14),
                ),
                TextButton(
                  key: const Key('catalogo-new-btn'),
                  onPressed: () {
                    setState(() => _localValidationError = null);
                    _controller.selectProduto(null);
                  },
                  child: const Text('+ Novo Produto'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: produtos.isEmpty
                  ? const Center(
                      child: Text('Nenhum Produto encontrado nesta Rede.'),
                    )
                  : ListView.builder(
                      itemCount: produtos.length,
                      itemBuilder: (context, index) {
                        final item = produtos[index];
                        final isSelected = item.id == selectedId;
                        return InkWell(
                          key: Key('catalogo-item-${item.codigoInterno}'),
                          onTap: () => _controller.selectProduto(item),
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
                                      item.codigoInterno,
                                      style: WayfinderTypography.telemetry(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const Spacer(),
                                    if (item.miniaturaUrl != null)
                                      Text(
                                        'Foto WebP',
                                        style: WayfinderTypography.telemetry(
                                          fontSize: 11,
                                          color: WayfinderTokens.statusOk,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.nome,
                                  style: WayfinderTypography.body(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  'EANs: ${item.eans.isEmpty ? 'nenhum' : item.eans.join(', ')}',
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

  Widget _buildProdutoFormCard() {
    final selected = _controller.selectedProduto;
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
              selected == null
                  ? 'Cadastrar Produto na Rede'
                  : 'Editar Produto · ${selected.codigoInterno}',
              style: WayfinderTypography.display(fontSize: 16),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: const Key('catalogo-codigo-field'),
                    controller: _codigoCtrl,
                    decoration: const InputDecoration(
                      labelText: 'codigo_interno',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 4,
                  child: TextField(
                    key: const Key('catalogo-nome-field'),
                    controller: _nomeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nome do Produto',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('catalogo-marca-field'),
                    controller: _marcaCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Marca',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('catalogo-categoria-field'),
                    controller: _categoriaCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Categoria',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('catalogo-eans-field'),
              controller: _eansCtrl,
              decoration: const InputDecoration(
                labelText: 'Codigos EAN (0..N separados por virgula ou |)',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('catalogo-sinonimos-field'),
              controller: _sinonimosCtrl,
              decoration: const InputDecoration(
                labelText: 'Sinonimos de busca (separados por virgula)',
                isDense: true,
              ),
            ),
            SwitchListTile(
              key: const Key('catalogo-disponivel-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Produto disponivel'),
              value: _disponivel,
              onChanged: (v) => setState(() => _disponivel = v),
            ),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton(
                  key: const Key('catalogo-save-btn'),
                  onPressed: _controller.isBusy ? null : _handleSaveProduto,
                  child: Text(
                    selected == null ? 'Cadastrar Produto' : 'Atualizar Produto',
                  ),
                ),
                OutlinedButton(
                  key: const Key('catalogo-upload-foto-btn'),
                  onPressed:
                      _controller.isBusy || selected == null
                          ? null
                          : _handleUploadFoto,
                  child: const Text('Subir Foto (S3/WebP)'),
                ),
                if (selected?.miniaturaUrl != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: WayfinderTokens.statusOkTint,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: WayfinderTokens.statusOk),
                    ),
                    child: Text(
                      'Miniatura WebP ativa',
                      style: WayfinderTypography.telemetry(
                        fontSize: 11,
                        color: WayfinderTokens.statusOk,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCsvImportCard() {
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
              'Importacao em Lote via Planilha CSV',
              style: WayfinderTypography.display(fontSize: 16),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const Key('catalogo-csv-modelo-btn'),
                  onPressed:
                      _controller.isBusy ? null : _handleDownloadCsvTemplate,
                  child: const Text('Baixar Planilha Modelo'),
                ),
                OutlinedButton(
                  key: const Key('catalogo-csv-pick-btn'),
                  onPressed: _controller.isBusy ? null : _handlePickCsv,
                  child: const Text('Selecionar CSV'),
                ),
                OutlinedButton(
                  key: const Key('catalogo-csv-preview-btn'),
                  onPressed:
                      _controller.isBusy ? null : _controller.previewCsv,
                  child: const Text('Pre-visualizar Validacao'),
                ),
                ElevatedButton(
                  key: const Key('catalogo-csv-confirm-btn'),
                  onPressed:
                      _controller.canConfirmCsv ? _controller.confirmCsv : null,
                  child: const Text('Confirmar Importacao'),
                ),
              ],
            ),
            if (_controller.pendingCsvFileName != null) ...[
              const SizedBox(height: 6),
              Text(
                'Arquivo: ${_controller.pendingCsvFileName}',
                style: WayfinderTypography.telemetry(fontSize: 11),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              key: const Key('catalogo-csv-text-field'),
              controller: _csvCtrl,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Conteudo CSV (ou use Selecionar CSV)',
                isDense: true,
              ),
              onChanged: (value) => _controller.setPendingCsv(content: value),
            ),
            if (preview != null) ...[
              const SizedBox(height: 10),
              Text(
                'Resumo: ${preview.totalRows} linha(s) · ${preview.validCount} valida(s) · ${preview.errorCount} erro(s)',
                style: WayfinderTypography.telemetry(
                  fontSize: 12,
                  color: preview.errorCount > 0
                      ? WayfinderTokens.statusError
                      : WayfinderTokens.statusOk,
                ),
              ),
              const SizedBox(height: 6),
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
}
