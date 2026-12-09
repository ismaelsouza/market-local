import 'package:flutter/material.dart';
import 'admin/admin_api_client.dart';
import 'admin/admin_panel_screen.dart';
import 'admin/admin_session_controller.dart';
import 'buyer/location_provider.dart';
import 'buyer/store_selection_screen.dart';
import 'campo/barcode_scanner.dart';
import 'design_system/wayfinder_theme.dart';
import 'design_system/wayfinder_tokens.dart';
import 'offline/buyer_sync_api_client.dart';
import 'offline/store_local_repository.dart';
import 'planta_editor/planta_api_client.dart';
import 'shared/api_http_client.dart';

void main() {
  runApp(const WayfinderApp());
}

/// Aplicacao base Wayfinder integrando fluxo do `Comprador` offline-first, `planta_core` e painel admin.
class WayfinderApp extends StatelessWidget {
  const WayfinderApp({
    super.key,
    this.adminApiClient,
    this.plantaApiClient,
    this.buyerApiClient,
    this.storeRepository,
    this.locationProvider,
    this.qrCodeScanner,
    this.barcodeScanner,
  });

  final AdminApiClient? adminApiClient;
  final PlantaApiClient? plantaApiClient;
  final BuyerSyncApiClient? buyerApiClient;
  final StoreLocalRepository? storeRepository;
  final LocationProvider? locationProvider;
  final QrCodeScanner? qrCodeScanner;
  final BarcodeScanner? barcodeScanner;

  Future<void> _openBuyerFlow(BuildContext context) async {
    final repo = storeRepository ?? await StoreLocalRepository.openPersistent();
    if (!context.mounted) return;
    final api = buyerApiClient ?? HttpBuyerSyncApiClient(baseUrl: appApiBaseUrl);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StoreSelectionScreen(
          apiClient: api,
          repository: repo,
          locationProvider: locationProvider,
          qrCodeScanner: qrCodeScanner,
          barcodeScanner: barcodeScanner,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wayfinder',
      theme: WayfinderTheme.light(),
      home: Builder(
        builder: (context) => Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(
                    'WAYFINDER',
                    style: WayfinderTypography.display(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        key: const Key('open-buyer-flow-btn'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: WayfinderTokens.ink950,
                          foregroundColor: WayfinderTokens.signalVolt,
                        ),
                        onPressed: () => _openBuyerFlow(context),
                        icon: const Icon(Icons.search),
                        label: const Text('Buscar Produtos (Sem Login)'),
                      ),
                      OutlinedButton(
                        onPressed: () {
                          final client = adminApiClient ??
                              HttpAdminApiClient(baseUrl: appApiBaseUrl);
                          final controller =
                              AdminSessionController(apiClient: client);
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AdminPanelScreen(
                                controller: controller,
                                plantaApiClient: plantaApiClient ??
                                    HttpPlantaApiClient(baseUrl: appApiBaseUrl),
                              ),
                            ),
                          );
                        },
                        child: const Text('Painel Administrativo'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
