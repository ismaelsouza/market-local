import 'package:flutter/material.dart';

import '../campo/barcode_scanner.dart';
import '../design_system/wayfinder_theme.dart';
import '../design_system/wayfinder_tokens.dart';
import '../offline/buyer_models.dart';
import '../offline/buyer_sync_api_client.dart';
import '../offline/store_local_repository.dart';
import 'buyer_search_screen.dart';
import 'buyer_store_controller.dart';
import 'location_provider.dart';

typedef QrCodeScanner = Future<String?> Function(BuildContext context);

Future<String?> defaultQrCodeScanner(BuildContext context) async {
  final ctrl = TextEditingController();
  try {
    return await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Ler QR Code de entrada da Loja'),
        content: TextField(
          key: const Key('buyer-qr-manual-field'),
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Cole ou digite o codigo wayfinder://loja/...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = ctrl.text.trim();
              if (value.isEmpty) return;
              Navigator.of(dialogContext).pop(value);
            },
            child: const Text('Abrir Loja'),
          ),
        ],
      ),
    );
  } finally {
    ctrl.dispose();
  }
}

class StoreSelectionScreen extends StatefulWidget {
  const StoreSelectionScreen({
    super.key,
    required this.apiClient,
    required this.repository,
    this.locationProvider,
    this.qrCodeScanner,
    this.barcodeScanner,
  });

  final BuyerSyncApiClient apiClient;
  final StoreLocalRepository repository;
  final LocationProvider? locationProvider;
  final QrCodeScanner? qrCodeScanner;
  final BarcodeScanner? barcodeScanner;

  @override
  State<StoreSelectionScreen> createState() => _StoreSelectionScreenState();
}

class _StoreSelectionScreenState extends State<StoreSelectionScreen> {
  late final BuyerStoreController _controller;
  final _filterCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller = BuyerStoreController(
      apiClient: widget.apiClient,
      repository: widget.repository,
      locationProvider: widget.locationProvider,
    );
    _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    _filterCtrl.dispose();
    super.dispose();
  }

  Future<void> _navigateToSearch(StoreSyncOutcome? outcome) async {
    if (!mounted || outcome == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BuyerSearchScreen(
          storeOutcome: outcome,
          repository: widget.repository,
          apiClient: widget.apiClient,
          barcodeScanner: widget.barcodeScanner,
          locationProvider: widget.locationProvider,
        ),
      ),
    );
    if (mounted) {
      await _controller.refreshCachedStores();
    }
  }

  Future<void> _handleScanQr() async {
    final scanner = widget.qrCodeScanner ?? defaultQrCodeScanner;
    final payload = await scanner(context);
    if (!mounted || payload == null || payload.trim().isEmpty) return;
    final outcome = await _controller.openFromEntryQr(payload);
    await _navigateToSearch(outcome);
  }

  String _formatDistance(double meters) {
    if (meters < 1000) {
      return '${meters.round()} m';
    }
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final suggested = _controller.suggestedNearestStore;

        return Scaffold(
          appBar: AppBar(
            backgroundColor: WayfinderTokens.ink950,
            foregroundColor: WayfinderTokens.paper0,
            title: Text(
              'ESCOLHER LOJA',
              style: WayfinderTypography.display(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: WayfinderTokens.paper0,
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Entre sem login: selecione a Loja por proximidade, QR Code da entrada ou lista abaixo.',
                style: WayfinderTypography.body(
                  fontSize: 13,
                  color: WayfinderTokens.ink600,
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                key: const Key('buyer-scan-qr-btn'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  backgroundColor: WayfinderTokens.ink950,
                  foregroundColor: WayfinderTokens.signalVolt,
                ),
                onPressed: _controller.isSyncing ? null : _handleScanQr,
                icon: const Icon(Icons.qr_code_2),
                label: const Text('Ler QR Code da entrada'),
              ),
              if (_controller.isSyncing) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(),
              ],
              if (_controller.errorMessage != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: WayfinderTokens.statusErrorTint,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _controller.errorMessage!,
                    style: WayfinderTypography.body(
                      fontSize: 13,
                      color: WayfinderTokens.statusError,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              if (suggested != null) ...[
                const SizedBox(height: 16),
                Container(
                  key: const Key('buyer-gps-suggestion-card'),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: WayfinderTokens.signalVoltTint,
                    border: Border.all(color: WayfinderTokens.ink950, width: 1.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.near_me, color: WayfinderTokens.ink950),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'LOJA MAIS PROXIMA VIA GPS',
                              style: WayfinderTypography.telemetry(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: WayfinderTokens.ink800,
                              ),
                            ),
                            Text(
                              '${suggested.redeNome} · ${suggested.lojaNome}',
                              style: WayfinderTypography.display(fontSize: 15),
                            ),
                            if (suggested.distanceMeters != null)
                              Text(
                                'Distancia aproximada: ${_formatDistance(suggested.distanceMeters!)}',
                                style: WayfinderTypography.telemetry(
                                  fontSize: 12,
                                  color: WayfinderTokens.ink600,
                                ),
                              ),
                          ],
                        ),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: WayfinderTokens.ink950,
                          foregroundColor: WayfinderTokens.signalVolt,
                        ),
                        onPressed: _controller.isSyncing
                            ? null
                            : () async => _navigateToSearch(
                                  await _controller.openStoreById(
                                    suggested.lojaId,
                                  ),
                                ),
                        child: const Text('Entrar'),
                      ),
                    ],
                  ),
                ),
              ],
              if (_controller.cachedStores.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  'LOJAS SALVAS OFFLINE (${_controller.cachedStores.length}/$maxLruCachedStores)',
                  style: WayfinderTypography.telemetry(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: WayfinderTokens.ink600,
                  ),
                ),
                const SizedBox(height: 8),
                for (final cached in _controller.cachedStores)
                  Card(
                    child: ListTile(
                      key: Key('buyer-cached-store-${cached.manifest.lojaId}'),
                      leading: const Icon(
                        Icons.offline_pin,
                        color: WayfinderTokens.statusOk,
                      ),
                      title: Text(
                        '${cached.manifest.redeNome} · ${cached.manifest.lojaNome}',
                      ),
                      subtitle: Text(
                        'Planta v${cached.manifest.versaoPlanta} · ${cached.produtosCount} produtos em cache',
                        style: WayfinderTypography.telemetry(fontSize: 11),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _controller.isSyncing
                          ? null
                          : () async => _navigateToSearch(
                                await _controller.openStoreById(
                                  cached.manifest.lojaId,
                                ),
                              ),
                    ),
                  ),
              ],
              const SizedBox(height: 20),
              TextField(
                controller: _filterCtrl,
                decoration: InputDecoration(
                  labelText: 'Filtrar lista de Lojas',
                  prefixIcon: const Icon(Icons.storefront),
                  suffixIcon: IconButton(
                    onPressed: () =>
                        _controller.initialize(query: _filterCtrl.text),
                    icon: const Icon(Icons.refresh),
                  ),
                ),
                onSubmitted: (q) => _controller.initialize(query: q),
              ),
              const SizedBox(height: 10),
              if (_controller.isLoading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(),
                  ),
                )
              else
                for (final store in _controller.remoteStores)
                  Card(
                    child: ListTile(
                      key: Key('buyer-remote-store-${store.lojaId}'),
                      title: Text('${store.redeNome} · ${store.lojaNome}'),
                      subtitle: Text(
                        store.distanceMeters != null
                            ? '${store.lojaCodigo} · ${_formatDistance(store.distanceMeters!)}'
                            : store.lojaCodigo,
                      ),
                      trailing: const Icon(Icons.download_for_offline_outlined),
                      onTap: _controller.isSyncing
                          ? null
                          : () async => _navigateToSearch(
                                await _controller.openStoreById(store.lojaId),
                              ),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}
