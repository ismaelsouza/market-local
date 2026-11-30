import 'package:flutter/material.dart';
import 'package:planta_core/planta_core.dart'
    show
        AnchorBlock,
        FixtureBlock,
        GeneratedPosicao,
        GondolaRunBlock,
        OpeningBlock,
        PlantaBlock,
        SectionBlock,
        WalkableBoundaryBlock;

import '../admin/admin_models.dart';
import '../admin/admin_session_controller.dart';
import '../alocacoes/alocacoes_api_client.dart';
import '../alocacoes/alocacoes_models.dart';
import '../design_system/wayfinder_theme.dart';
import '../design_system/wayfinder_tokens.dart';
import '../planta_editor/planta_api_client.dart';
import '../planta_editor/planta_canvas.dart';
import 'barcode_scanner.dart';
import 'modo_campo_controller.dart';

class ModoCampoScreen extends StatefulWidget {
  const ModoCampoScreen({
    super.key,
    required this.loja,
    required this.plantaApiClient,
    required this.alocacoesApiClient,
    required this.sessionController,
    this.barcodeScanner,
  });

  final LojaSummary loja;
  final PlantaApiClient plantaApiClient;
  final AlocacoesApiClient alocacoesApiClient;
  final AdminSessionController sessionController;
  final BarcodeScanner? barcodeScanner;

  @override
  State<ModoCampoScreen> createState() => _ModoCampoScreenState();
}

class _ModoCampoScreenState extends State<ModoCampoScreen> {
  late final ModoCampoController _controller;
  final _dicaCtrl = TextEditingController();
  AlocacaoTipo _alocacaoTipo = AlocacaoTipo.principal;

  @override
  void initState() {
    super.initState();
    _controller = ModoCampoController(
      loja: widget.loja,
      plantaApiClient: widget.plantaApiClient,
      alocacoesApiClient: widget.alocacoesApiClient,
      sessionController: widget.sessionController,
    );
    _controller.loadAll();
  }

  @override
  void dispose() {
    _controller.dispose();
    _dicaCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleScanEan() async {
    final scanner = widget.barcodeScanner ?? scanBarcodeEan;
    final rawEan = await scanner(context);
    if (!mounted || rawEan == null || rawEan.trim().isEmpty) return;
    await _controller.lookupScannedEan(rawEan.trim());
  }

  ButtonStyle _minTapButtonStyle({Color? background, Color? foreground}) {
    return ElevatedButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      backgroundColor: background,
      foregroundColor: foreground,
      tapTargetSize: MaterialTapTargetSize.padded,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final layers = _controller.layers;
        final selectedBlock = _controller.selectedBlock;
        final selectedPosicao = _controller.selectedPosicao;

        return Scaffold(
          appBar: AppBar(
            backgroundColor: WayfinderTokens.ink950,
            foregroundColor: WayfinderTokens.paper0,
            title: Text(
              'CAMPO · ${widget.loja.codigo}',
              style: WayfinderTypography.display(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: WayfinderTokens.paper0,
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Center(
                  child: Text(
                    'vP ${_controller.versaoPlanta} · vC ${_controller.versaoCatalogo}',
                    style: WayfinderTypography.telemetry(
                      fontSize: 11,
                      color: WayfinderTokens.signalVolt,
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              _buildLayerBar(layers),
              if (_controller.errorMessage != null)
                Container(
                  width: double.infinity,
                  color: WayfinderTokens.statusErrorTint,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Text(
                    _controller.errorMessage!,
                    style: WayfinderTypography.body(
                      fontSize: 12,
                      color: WayfinderTokens.statusError,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (_controller.statusMessage != null)
                Container(
                  width: double.infinity,
                  color: WayfinderTokens.statusOkTint,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Text(
                    _controller.statusMessage!,
                    style: WayfinderTypography.body(
                      fontSize: 12,
                      color: WayfinderTokens.statusOk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: PlantaCanvas(
                    document: _controller.document,
                    posicoes: _controller.posicoes,
                    validation: _controller.validation,
                    layerVisibility: layers,
                    anchorSuggestions: _controller.suggestions,
                    selectedBlockId: _controller.selectedBlockId,
                    selectedPosicaoId: selectedPosicao?.id,
                    onAcceptSuggestion: _controller.acceptAnchorSuggestion,
                    onSelectBlock: _controller.selectBlock,
                    onSelectPosicao: _controller.selectPosicao,
                    onMoveBlock: null,
                  ),
                ),
              ),
              if (selectedBlock != null || selectedPosicao != null)
                _buildBottomPanel(selectedBlock, selectedPosicao),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLayerBar(PlantaLayerVisibility layers) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: const BoxDecoration(
        color: WayfinderTokens.paper0,
        border: Border(bottom: BorderSide(color: WayfinderTokens.paper200)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          _buildLayerToggleButton(
            buttonKey: const Key('campo-layer-gondolas'),
            label: 'Gondolas',
            active: layers.showGondolas,
            onPressed: _controller.toggleGondolas,
          ),
          _buildLayerToggleButton(
            buttonKey: const Key('campo-layer-posicoes'),
            label: 'Posicoes',
            active: layers.showPosicoes,
            onPressed: _controller.togglePosicoes,
          ),
          _buildLayerToggleButton(
            buttonKey: const Key('campo-layer-ancoras'),
            label: 'Ancoras',
            active: layers.showAnchors,
            onPressed: _controller.toggleAnchors,
          ),
          _buildLayerToggleButton(
            buttonKey: const Key('campo-layer-sugestoes'),
            label: 'Sugestoes',
            active: layers.showSuggestions,
            onPressed: _controller.toggleSuggestions,
          ),
        ],
      ),
    );
  }

  Widget _buildLayerToggleButton({
    required Key buttonKey,
    required String label,
    required bool active,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton(
      key: buttonKey,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        backgroundColor:
            active ? WayfinderTokens.ink950 : WayfinderTokens.paper50,
        foregroundColor:
            active ? WayfinderTokens.signalVolt : WayfinderTokens.ink800,
        side: BorderSide(
          color: active ? WayfinderTokens.ink950 : WayfinderTokens.paper200,
        ),
      ),
      child: Text('$label ${active ? "ON" : "OFF"}'),
    );
  }

  Widget _buildBottomPanel(
    PlantaBlock? selectedBlock,
    GeneratedPosicao? selectedPosicao,
  ) {
    return ConstrainedBox(
      key: const Key('campo-bottom-panel'),
      constraints: const BoxConstraints(maxHeight: 330),
      child: Material(
        color: WayfinderTokens.paper0,
        elevation: 6,
        shape: const RoundedRectangleBorder(
          side: BorderSide(color: WayfinderTokens.ink950, width: 1.5),
          borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: selectedPosicao != null
              ? _buildPosicaoPanel(selectedPosicao)
              : _buildBlockStepPanel(selectedBlock!),
        ),
      ),
    );
  }

  Widget _buildBlockStepPanel(PlantaBlock block) {
    final (double x, double y) = switch (block) {
      final WalkableBoundaryBlock b => (b.x, b.y),
      final OpeningBlock b => (b.x, b.y),
      final GondolaRunBlock b => (b.x, b.y),
      final FixtureBlock b => (b.x, b.y),
      final SectionBlock b => (b.x, b.y),
      final AnchorBlock b => (b.x, b.y),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Bloco ${block.id} · X=${x.toStringAsFixed(2)}m, Y=${y.toStringAsFixed(2)}m',
                style: WayfinderTypography.display(fontSize: 14),
              ),
            ),
            IconButton(
              onPressed: _controller.clearSelection,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ElevatedButton(
              key: const Key('campo-step-left'),
              style: _minTapButtonStyle(),
              onPressed: _controller.isBusy
                  ? null
                  : () => _controller.stepSelectedBlock(-0.25, 0),
              child: const Text('-0,25 m X'),
            ),
            ElevatedButton(
              key: const Key('campo-step-right'),
              style: _minTapButtonStyle(),
              onPressed: _controller.isBusy
                  ? null
                  : () => _controller.stepSelectedBlock(0.25, 0),
              child: const Text('+0,25 m X'),
            ),
            ElevatedButton(
              key: const Key('campo-step-up'),
              style: _minTapButtonStyle(),
              onPressed: _controller.isBusy
                  ? null
                  : () => _controller.stepSelectedBlock(0, -0.25),
              child: const Text('-0,25 m Y'),
            ),
            ElevatedButton(
              key: const Key('campo-step-down'),
              style: _minTapButtonStyle(),
              onPressed: _controller.isBusy
                  ? null
                  : () => _controller.stepSelectedBlock(0, 0.25),
              child: const Text('+0,25 m Y'),
            ),
            OutlinedButton(
              key: const Key('campo-rotate-btn'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed:
                  _controller.isBusy ? null : _controller.rotateSelectedBlock90,
              child: const Text('Girar 90°'),
            ),
            ElevatedButton(
              key: const Key('campo-save-planta-btn'),
              style: _minTapButtonStyle(
                background: WayfinderTokens.signalVolt,
                foreground: WayfinderTokens.ink950,
              ),
              onPressed: _controller.isBusy ? null : _controller.savePlantaDraft,
              child: const Text('Salvar Planta'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPosicaoPanel(GeneratedPosicao pos) {
    final lookup = _controller.scannedLookup;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Posicao ${pos.codigo} (${pos.corredor} · ${pos.lado})',
                style: WayfinderTypography.display(fontSize: 15),
              ),
            ),
            IconButton(
              onPressed: _controller.clearSelection,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ElevatedButton.icon(
          key: const Key('campo-scan-ean-btn'),
          style: _minTapButtonStyle(
            background: WayfinderTokens.ink950,
            foreground: WayfinderTokens.signalVolt,
          ),
          onPressed: _controller.isBusy ? null : _handleScanEan,
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Bipar Codigo EAN pela Camera'),
        ),
        if (lookup != null) ...[
          const SizedBox(height: 10),
          Text(
            '${lookup.produto.codigoInterno} · ${lookup.produto.nome}',
            style: WayfinderTypography.body(
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<AlocacaoTipo>(
            key: const Key('campo-alocacao-tipo-dropdown'),
            initialValue: _alocacaoTipo,
            items: [
              for (final t in AlocacaoTipo.values)
                DropdownMenuItem(value: t, child: Text(t.label)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _alocacaoTipo = v);
            },
            decoration: const InputDecoration(
              labelText: 'Tipo de Alocacao',
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('campo-alocacao-dica-field'),
            controller: _dicaCtrl,
            decoration: const InputDecoration(
              labelText: 'Dica opcional (ex.: altura dos olhos)',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          ElevatedButton(
            key: const Key('campo-save-alocacao-btn'),
            style: _minTapButtonStyle(
              background: WayfinderTokens.signalVolt,
              foreground: WayfinderTokens.ink950,
            ),
            onPressed: _controller.isBusy
                ? null
                : () async {
                    final dica = _dicaCtrl.text.trim();
                    await _controller.saveAlocacaoAtSelectedPosicao(
                      tipo: _alocacaoTipo,
                      dica: dica.isEmpty ? null : dica,
                    );
                  },
            child: const Text('Confirmar Alocacao nesta Posicao'),
          ),
        ],
      ],
    );
  }
}
