import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:planta_core/planta_core.dart';

import '../campo/barcode_scanner.dart';
import '../design_system/wayfinder_theme.dart';
import '../design_system/wayfinder_tokens.dart';
import '../design_system/widgets/posicao_signage_pill.dart';
import '../design_system/widgets/rede_loja_badge.dart';
import '../navigation/navigation_2d_screen.dart';
import '../offline/buyer_models.dart';
import '../offline/buyer_sync_api_client.dart';
import '../offline/store_local_repository.dart';
import 'buyer_search_controller.dart';
import 'location_provider.dart';

class BuyerSearchScreen extends StatefulWidget {
  const BuyerSearchScreen({
    super.key,
    required this.storeOutcome,
    required this.repository,
    required this.apiClient,
    this.barcodeScanner,
    this.locationProvider,
    this.spatialTracker,
  });

  final StoreSyncOutcome storeOutcome;
  final StoreLocalRepository repository;
  final BuyerSyncApiClient apiClient;
  final BarcodeScanner? barcodeScanner;
  final LocationProvider? locationProvider;
  final SpatialTracker? spatialTracker;

  @override
  State<BuyerSearchScreen> createState() => _BuyerSearchScreenState();
}

class _BuyerSearchScreenState extends State<BuyerSearchScreen> {
  late final BuyerSearchController _controller;
  final _searchCtrl = TextEditingController();
  CalibrationCarryover? _activeCalibration;

  @override
  void initState() {
    super.initState();
    _controller = BuyerSearchController(
      storeOutcome: widget.storeOutcome,
      repository: widget.repository,
      apiClient: widget.apiClient,
    );
    _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleScanEan() async {
    final scanner = widget.barcodeScanner ?? scanBarcodeEan;
    final raw = await scanner(context);
    if (!mounted || raw == null || raw.trim().isEmpty) return;
    _searchCtrl.text = raw.trim();
    await _controller.filterByEan(raw.trim());
  }

  Future<void> _openNavigation(BuyerProduto produto) async {
    final nextCalibration = await Navigator.of(context).push<CalibrationCarryover?>(
      MaterialPageRoute<CalibrationCarryover?>(
        builder: (_) => Navigation2dScreen(
          storeData: _controller.store,
          produto: produto,
          repository: widget.repository,
          apiClient: widget.apiClient,
          spatialTracker: widget.spatialTracker,
          locationProvider: widget.locationProvider,
          initialCalibration: _activeCalibration,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _activeCalibration = nextCalibration;
    });
  }

  Future<void> _openProductDetail(BuyerProduto produto) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: WayfinderTokens.paper0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => _BuyerProductDetailSheet(
        produto: produto,
        loadOriginalPhoto: () => _controller.loadOriginalPhoto(produto),
      ),
    );
  }

  Future<void> _openSettingsDialog() async {
    final cachedCount = _controller.cachedStoresCount;
    final pendingOutbox = _controller.pendingOutboxCount;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Configuracoes Offline'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Lojas armazenadas em cache local (LRU): $cachedCount / $maxLruCachedStores',
                style: WayfinderTypography.body(fontSize: 14),
              ),
              const SizedBox(height: 8),
              Text(
                'Fila offline pendente: $pendingOutbox evento(s)',
                style: WayfinderTypography.body(fontSize: 14),
              ),
              const SizedBox(height: 8),
              Text(
                'Limpar o cache remove Plantas, catalogos e miniaturas salvos neste aparelho.',
                style: WayfinderTypography.body(
                  fontSize: 13,
                  color: WayfinderTokens.ink600,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Fechar'),
            ),
            OutlinedButton(
              key: const Key('buyer-flush-outbox-btn'),
              onPressed: () async {
                try {
                  final outcome = await _controller.flushPendingOutbox();
                  if (!dialogContext.mounted) return;
                  Navigator.of(dialogContext).pop();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Fila sincronizada (${outcome.accepted + outcome.duplicates} enviados).',
                      ),
                    ),
                  );
                } catch (_) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Nao foi possivel sincronizar agora; tente com internet.',
                      ),
                    ),
                  );
                }
              },
              child: const Text('Sincronizar fila offline'),
            ),
            ElevatedButton(
              key: const Key('buyer-clear-cache-btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: WayfinderTokens.statusError,
                foregroundColor: WayfinderTokens.paper0,
              ),
              onPressed: () async {
                await _controller.clearOfflineCache();
                if (!dialogContext.mounted) return;
                Navigator.of(dialogContext).pop();
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Cache offline limpo com sucesso.'),
                  ),
                );
              },
              child: const Text('Limpar cache offline'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openSectionGuidanceSheet(
    BuyerProduto produto,
    SectionFallbackMatch section,
  ) async {
    await _controller.recordSectionFallbackOpened(produto, section);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: Padding(
          key: const Key('buyer-section-guidance-sheet'),
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Secao ${section.sectionNome}',
                style: WayfinderTypography.display(fontSize: 18),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: WayfinderTokens.statusWarnTint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Posicao exata nao cadastrada para ${produto.nome}. Use esta secao como referencia na Loja.',
                  style: WayfinderTypography.body(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: WayfinderTokens.statusWarn,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Centro aproximado da secao na Planta: (${section.center.x.toStringAsFixed(1)}m, ${section.center.y.toStringAsFixed(1)}m).',
                style: WayfinderTypography.body(
                  fontSize: 13,
                  color: WayfinderTokens.ink600,
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Entendi'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final manifest = widget.storeOutcome.store.manifest;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            backgroundColor: WayfinderTokens.ink950,
            foregroundColor: WayfinderTokens.paper0,
            title: Text(
              'BUSCAR PRODUTOS',
              style: WayfinderTypography.display(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: WayfinderTokens.paper0,
              ),
            ),
            actions: [
              IconButton(
                key: const Key('buyer-settings-btn'),
                tooltip: 'Configuracoes offline',
                onPressed: _openSettingsDialog,
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    RedeLojaBadge(
                      redeNome: manifest.redeNome,
                      lojaNome: manifest.lojaNome,
                      versaoPlanta: manifest.versaoPlanta,
                      siglaRede: manifest.siglaRede,
                    ),
                    if (widget.storeOutcome.fromOfflineCache) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Aberto via cache SQLite offline (sem resposta da rede em 3 s).',
                        style: WayfinderTypography.telemetry(
                          fontSize: 11,
                          color: WayfinderTokens.statusWarn,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('buyer-search-field'),
                            controller: _searchCtrl,
                            onChanged: _controller.setQuery,
                            decoration: InputDecoration(
                              hintText: 'Buscar por nome, marca, categoria...',
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: _searchCtrl.text.isNotEmpty
                                  ? IconButton(
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        _controller.clearFilters();
                                      },
                                      icon: const Icon(Icons.close),
                                    )
                                  : null,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 48,
                          child: ElevatedButton.icon(
                            key: const Key('buyer-scan-ean-btn'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: WayfinderTokens.ink950,
                              foregroundColor: WayfinderTokens.signalVolt,
                            ),
                            onPressed: _handleScanEan,
                            icon: const Icon(Icons.qr_code_scanner),
                            label: const Text('EAN'),
                          ),
                        ),
                      ],
                    ),
                    if (_controller.categories.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final cat in _controller.categories)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: FilterChip(
                                  label: Text(cat),
                                  selected: _controller.selectedCategoria == cat,
                                  selectedColor: WayfinderTokens.signalVolt,
                                  onSelected: (_) =>
                                      _controller.toggleCategory(cat),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _controller.results.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Nenhum Produto encontrado para esta busca.',
                            style: WayfinderTypography.body(
                              fontSize: 14,
                              color: WayfinderTokens.ink600,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: _controller.results.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final prod = _controller.results[index];
                          final sectionFallback =
                              _controller.sectionFallbackFor(prod.id);
                          final similarMapped =
                              _controller.similarMappedFor(prod.id);
                          return _BuyerProductCard(
                            produto: prod,
                            loadThumbnail: () => _controller.loadThumbnail(prod),
                            sectionFallback: sectionFallback,
                            similarMapped: similarMapped,
                            notified: _controller.isNotified(prod.id),
                            onOpenSectionShortcut: sectionFallback == null
                                ? null
                                : () => _openSectionGuidanceSheet(
                                      prod,
                                      sectionFallback,
                                    ),
                            onNotifyStore: () =>
                                _controller.notifyStoreToMap(prod),
                            onNavigate: prod.alocacoes.isEmpty
                                ? null
                                : () => _openNavigation(prod),
                            onTap: () => _openProductDetail(prod),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BuyerProductCard extends StatelessWidget {
  const _BuyerProductCard({
    required this.produto,
    required this.loadThumbnail,
    this.sectionFallback,
    this.similarMapped = const [],
    this.notified = false,
    this.onOpenSectionShortcut,
    this.onNotifyStore,
    this.onNavigate,
    required this.onTap,
  });

  final BuyerProduto produto;
  final Future<CachedMediaPayload?> Function() loadThumbnail;
  final SectionFallbackMatch? sectionFallback;
  final List<BuyerProduto> similarMapped;
  final bool notified;
  final VoidCallback? onOpenSectionShortcut;
  final VoidCallback? onNotifyStore;
  final VoidCallback? onNavigate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: WayfinderTokens.paper0,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        key: Key('buyer-product-card-${produto.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: WayfinderTokens.paper200),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _BuyerProductThumbnail(
            produtoId: produto.id,
            hasUrl: produto.miniaturaUrl != null,
            loadThumbnail: loadThumbnail,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  produto.nome,
                  style: WayfinderTypography.display(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (produto.marca != null || produto.categoria != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      [
                        if (produto.marca != null) produto.marca!,
                        if (produto.categoria != null) produto.categoria!,
                      ].join(' · '),
                      style: WayfinderTypography.body(
                        fontSize: 12,
                        color: WayfinderTokens.ink600,
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                if (produto.alocacoes.isEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: WayfinderTokens.statusWarnTint,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      sectionFallback != null
                          ? 'Sem Posicao exata mapeada; guie-se pela secao.'
                          : 'Disponivel nesta Loja, sem Posicao mapeada',
                      style: WayfinderTypography.body(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: WayfinderTokens.statusWarn,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (sectionFallback != null)
                    ElevatedButton.icon(
                      key: Key('buyer-section-shortcut-${produto.id}'),
                      onPressed: onOpenSectionShortcut,
                      icon: const Icon(Icons.directions_walk, size: 18),
                      label: Text(
                        'Ir ate a secao ${sectionFallback!.sectionNome}',
                      ),
                    )
                  else ...[
                    if (similarMapped.isNotEmpty) ...[
                      Text(
                        'Produtos similares ja mapeados:',
                        style: WayfinderTypography.body(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: WayfinderTokens.ink800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final sim in similarMapped) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                sim.nome,
                                style: WayfinderTypography.body(
                                  fontSize: 12,
                                  color: WayfinderTokens.ink800,
                                ),
                              ),
                              if (sim.alocacoes.isNotEmpty)
                                PosicaoSignagePill(
                                  corredorCode: sim.alocacoes.first.corredor,
                                  detalhe: sim.alocacoes.first.detalhePlaca,
                                  highlightVolt: false,
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                    ],
                    ElevatedButton.icon(
                      key: Key('buyer-notify-store-${produto.id}'),
                      onPressed: notified ? null : onNotifyStore,
                      icon: const Icon(Icons.notifications_active_outlined, size: 18),
                      label: Text(
                        notified
                            ? 'Aviso enviado para a loja'
                            : 'Avisar a loja para mapear',
                      ),
                    ),
                  ],
                ] else ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final aloc in produto.alocacoes) ...[
                        PosicaoSignagePill(
                          corredorCode: aloc.corredor,
                          detalhe: aloc.detalhePlaca,
                          highlightVolt: aloc.tipo == AlocacaoTipo.principal,
                        ),
                        if (aloc.dica != null && aloc.dica!.trim().isNotEmpty)
                          Text(
                            aloc.dica!,
                            style: WayfinderTypography.body(
                              fontSize: 12,
                              color: WayfinderTokens.ink800,
                            ),
                          ),
                      ],
                    ],
                  ),
                  if (onNavigate != null) ...[
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      key: Key('buyer-navigate-${produto.id}'),
                      onPressed: onNavigate,
                      icon: const Icon(Icons.near_me_outlined, size: 18),
                      label: const Text('Navegar 2D'),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
        ),
      ),
    );
  }
}

class _BuyerProductDetailSheet extends StatefulWidget {
  const _BuyerProductDetailSheet({
    required this.produto,
    required this.loadOriginalPhoto,
  });

  final BuyerProduto produto;
  final Future<CachedMediaPayload?> Function() loadOriginalPhoto;

  @override
  State<_BuyerProductDetailSheet> createState() =>
      _BuyerProductDetailSheetState();
}

class _BuyerProductDetailSheetState extends State<_BuyerProductDetailSheet> {
  Uint8List? _photoBytes;
  bool _loadingPhoto = false;

  @override
  void initState() {
    super.initState();
    _fetchPhoto();
  }

  Future<void> _fetchPhoto() async {
    if (widget.produto.fotoUrl == null) return;
    setState(() => _loadingPhoto = true);
    final payload = await widget.loadOriginalPhoto();
    if (!mounted) return;
    setState(() {
      _loadingPhoto = false;
      _photoBytes = payload?.bytes;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.produto;
    return SafeArea(
      child: Padding(
        key: const Key('buyer-product-detail-sheet'),
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.nome,
                      style: WayfinderTypography.display(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if (p.marca != null || p.categoria != null)
                Text(
                  [
                    if (p.marca != null) p.marca!,
                    if (p.categoria != null) p.categoria!,
                  ].join(' · '),
                  style: WayfinderTypography.body(
                    fontSize: 13,
                    color: WayfinderTokens.ink600,
                  ),
                ),
              const SizedBox(height: 14),
              Container(
                height: 180,
                decoration: BoxDecoration(
                  color: WayfinderTokens.paper100,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: WayfinderTokens.paper200),
                ),
                clipBehavior: Clip.antiAlias,
                child: _photoBytes != null
                    ? Image.memory(
                        _photoBytes!,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Center(
                          child: Icon(
                            Icons.inventory_2_outlined,
                            size: 48,
                            color: WayfinderTokens.ink400,
                          ),
                        ),
                      )
                    : Center(
                        child: _loadingPhoto
                            ? const CircularProgressIndicator()
                            : const Icon(
                                Icons.inventory_2_outlined,
                                size: 48,
                                color: WayfinderTokens.ink400,
                              ),
                      ),
              ),
              const SizedBox(height: 14),
              if (p.alocacoes.isEmpty)
                Text(
                  'Disponivel nesta Loja, sem Posicao mapeada.',
                  style: WayfinderTypography.body(
                    fontSize: 14,
                    color: WayfinderTokens.statusWarn,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final aloc in p.alocacoes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            PosicaoSignagePill(
                              corredorCode: aloc.corredor,
                              detalhe: aloc.detalhePlaca,
                              highlightVolt:
                                  aloc.tipo == AlocacaoTipo.principal,
                            ),
                            if (aloc.dica != null &&
                                aloc.dica!.trim().isNotEmpty)
                              Text(
                                aloc.dica!,
                                style: WayfinderTypography.body(fontSize: 13),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BuyerProductThumbnail extends StatefulWidget {
  const _BuyerProductThumbnail({
    required this.produtoId,
    required this.hasUrl,
    required this.loadThumbnail,
  });

  final String produtoId;
  final bool hasUrl;
  final Future<CachedMediaPayload?> Function() loadThumbnail;

  @override
  State<_BuyerProductThumbnail> createState() => _BuyerProductThumbnailState();
}

class _BuyerProductThumbnailState extends State<_BuyerProductThumbnail> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _fetchIfAvailable();
  }

  @override
  void didUpdateWidget(covariant _BuyerProductThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.produtoId != widget.produtoId) {
      _bytes = null;
      _fetchIfAvailable();
    }
  }

  Future<void> _fetchIfAvailable() async {
    if (!widget.hasUrl) return;
    final payload = await widget.loadThumbnail();
    if (!mounted || payload == null) return;
    setState(() {
      _bytes = payload.bytes;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: WayfinderTokens.paper100,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: WayfinderTokens.paper200),
      ),
      clipBehavior: Clip.antiAlias,
      child: _bytes != null
          ? Image.memory(
              _bytes!,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const Icon(
                Icons.inventory_2_outlined,
                color: WayfinderTokens.ink400,
              ),
            )
          : const Icon(
              Icons.inventory_2_outlined,
              color: WayfinderTokens.ink400,
            ),
    );
  }
}
