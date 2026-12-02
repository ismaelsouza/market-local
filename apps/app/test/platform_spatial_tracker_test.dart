import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planta_core/planta_core.dart';
import 'package:wayfinder_app/navigation/native_ar_camera_view.dart';
import 'package:wayfinder_app/navigation/navigation_2d_screen.dart';
import 'package:wayfinder_app/navigation/platform_spatial_tracker.dart';
import 'package:wayfinder_app/offline/buyer_models.dart';
import 'package:wayfinder_app/offline/buyer_sync_api_client.dart';
import 'package:wayfinder_app/offline/store_local_repository.dart';

class _ChannelTestApiStub implements BuyerSyncApiClient {
  @override
  Future<List<PublicStoreSummary>> listStores({
    double? lat,
    double? lon,
    String? query,
  }) async =>
      const [];

  @override
  Future<StoreManifest> getManifest({required String lojaId}) async =>
      StoreManifest(
        lojaId: lojaId,
        redeId: 'rede-1',
        redeNome: 'Rede Horizonte',
        redeSlug: 'rede-horizonte',
        lojaCodigo: 'LJ-01',
        lojaNome: 'Centro',
        versaoPlanta: 1,
        versaoCatalogo: 1,
        hashPlanta: 'h_pc'.padRight(64, '0'),
        updatedAt: '2026-11-30T15:00:00.000Z',
      );

  @override
  Future<PlantaSnapshotPayload> getPlantaSnapshot({
    required String lojaId,
  }) async =>
      const PlantaSnapshotPayload(
        lojaId: 'loja-pc',
        redeId: 'rede-1',
        versaoPlanta: 1,
        hashPlanta: 'h_pc000000000000000000000000000000000000000000000000000000000000',
        documento: PlantaDocument(
          blocks: [
            WalkableBoundaryBlock(id: 'wb-1', x: 0, y: 0, width: 16, height: 10),
            OpeningBlock(
              id: 'open-ent',
              x: 1,
              y: 0,
              width: 2,
              rotation: 0,
              kind: OpeningKind.entradaPrincipal,
            ),
            AnchorBlock(
              id: 'anc-1',
              codigo: 'ANC-01',
              x: 2,
              y: 2,
              rotation: 0,
              ativa: true,
              tagId: 1,
            ),
          ],
        ),
        posicoes: [
          PublicPosicao(
            id: 'pos-1',
            gondolaId: 'g-1',
            codigo: 'C01-E01',
            corredor: 'C01',
            lado: 'esquerda',
            x: 10,
            y: 4,
            paradaX: 10,
            paradaY: 2.5,
          ),
        ],
      );

  @override
  Future<CatalogoSnapshotPayload> getCatalogoSnapshot({
    required String lojaId,
  }) async =>
      CatalogoSnapshotPayload(
        lojaId: lojaId,
        redeId: 'rede-1',
        versaoCatalogo: 1,
        versaoPlanta: 1,
        produtos: const [],
      );

  @override
  Future<({Uint8List bytes, String contentType})> downloadMedia({
    required String relativeOrAbsoluteUrl,
  }) async =>
      throw Exception('sem midia');

  @override
  Future<OutboxFlushOutcome> sendOutboxEvents({
    required String lojaId,
    required List<OutboxEventRecord> events,
  }) async =>
      OutboxFlushOutcome(
        accepted: events.length,
        duplicates: 0,
        rejected: 0,
        processedKeys: [for (final e in events) e.idempotencyKey],
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PlatformSpatialTracker reports clean unavailability when native ARKit is absent', () async {
    final tracker = await PlatformSpatialTracker.create();
    expect(tracker.isArSupported, isFalse);
    await tracker.configureAnchors(const []);
    await tracker.setLookAheadTarget(const MetricPoint(4, 2));
    await tracker.start();
    await tracker.stop();
    await tracker.dispose();
  });

  test('PlatformSpatialTracker relays MethodChannel commands and EventChannel pose/anchor/vio events without pixel buffers', () async {
    final recordedCalls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    messenger.setMockMethodCallHandler(
      const MethodChannel(PlatformSpatialTracker.methodChannelName),
      (call) async {
        recordedCalls.add(call);
        if (call.method == 'checkAvailability') {
          return {'supported': true};
        }
        return null;
      },
    );

    messenger.setMockMethodCallHandler(
      const MethodChannel(PlatformSpatialTracker.eventChannelName),
      (call) async => null,
    );

    addTearDown(() {
      messenger.setMockMethodCallHandler(
        const MethodChannel(PlatformSpatialTracker.methodChannelName),
        null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel(PlatformSpatialTracker.eventChannelName),
        null,
      );
    });

    final tracker = await PlatformSpatialTracker.create();
    expect(tracker.isArSupported, isTrue);

    await tracker.configureAnchors(const [
      AnchorBlock(
        id: 'anc-1',
        codigo: 'ANC-01',
        x: 2,
        y: 2,
        rotation: 0,
        ativa: true,
        tagId: 1,
        tamanhoCm: 14,
      ),
    ]);
    await tracker.start();
    await tracker.setLookAheadTarget(const MetricPoint(8.5, 2.0));

    final received = <SpatialTrackingEvent>[];
    final sub = tracker.events.listen(received.add);

    const codec = StandardMethodCodec();
    for (final payload in [
      {
        'type': 'anchor',
        'anchor_id': 'anc-1',
        'x': 2.0,
        'y': 2.0,
        'heading_rad': 0.0,
        'consistent_frames': 2,
      },
      {
        'type': 'pose',
        'x': 4.0,
        'y': 2.0,
        'heading_rad': 0.1,
        'dt_seconds': 0.5,
      },
      {
        'type': 'vio',
        'quality': 'lost',
        'degraded_seconds': 3.2,
      },
    ]) {
      await messenger.handlePlatformMessage(
        PlatformSpatialTracker.eventChannelName,
        codec.encodeSuccessEnvelope(payload),
        (_) {},
      );
    }

    await Future<void>.delayed(Duration.zero);
    expect(received, hasLength(3));
    expect(received[0], isA<SpatialAnchorEvent>());
    expect((received[0] as SpatialAnchorEvent).consistentFrames, 2);
    expect(received[1], isA<SpatialPoseEvent>());
    expect((received[1] as SpatialPoseEvent).pose, const MetricPoint(4.0, 2.0));
    expect(received[2], isA<SpatialVioQualityEvent>());
    expect((received[2] as SpatialVioQualityEvent).quality, VioQuality.lost);

    expect(
      recordedCalls.map((c) => c.method),
      containsAll(['checkAvailability', 'configureAnchors', 'start', 'setLookAheadTarget']),
    );

    await sub.cancel();
    await tracker.stop();
    await tracker.dispose();
  });

  testWidgets('Navigation2dScreen degrades cleanly to 2D canvas when PlatformSpatialTracker is unavailable', (tester) async {
    final repo = StoreLocalRepository.inMemory();
    addTearDown(repo.close);
    final api = _ChannelTestApiStub();
    final outcome = await repo.syncStore(lojaId: 'loja-pc', apiClient: api);
    final tracker = (await tester.runAsync(PlatformSpatialTracker.create))!;
    addTearDown(() => tracker.dispose());

    const prod = BuyerProduto(
      id: 'prod-1',
      codigoInterno: 'COD-1',
      nome: 'Item Teste AR',
      alocacoes: [
        BuyerAlocacao(
          id: 'aloc-1',
          posicaoId: 'pos-1',
          posicaoCodigo: 'C01-E01',
          corredor: 'C01',
          lado: 'esquerda',
          tipo: AlocacaoTipo.principal,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Navigation2dScreen(
          storeData: outcome.store,
          produto: prod,
          repository: repo,
          apiClient: api,
          spatialTracker: tracker,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('nav-2d-canvas')), findsOneWidget);
    expect(find.byKey(const Key('nav-ar-camera-view')), findsNothing);
  });

  testWidgets('NativeArCameraHost mounts PlatformViewLink with AndroidViewSurface on Android without blur masks', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final platformViewCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (call) async {
        platformViewCalls.add(call);
        if (call.method == 'create') return 0;
        return null;
      },
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    });

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NativeArCameraHost(
              topHud: SizedBox(key: Key('test-top-hud'), height: 48),
              minimap: SizedBox(key: Key('test-minimap'), width: 80, height: 80),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final linkFinder = find.byType(PlatformViewLink);
      expect(linkFinder, findsOneWidget);
      final link = tester.widget<PlatformViewLink>(linkFinder);
      expect(link.viewType, PlatformSpatialTracker.arViewType);
      expect(find.byType(AndroidViewSurface), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ShaderMask), findsNothing);
      expect(platformViewCalls.map((c) => c.method), contains('create'));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Navigation2dScreen on Android uses PlatformSpatialTracker and degrades to 2D or activates AR host', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var arSupported = false;
    final recordedCalls = <MethodCall>[];

    messenger.setMockMethodCallHandler(
      const MethodChannel(PlatformSpatialTracker.methodChannelName),
      (call) async {
        recordedCalls.add(call);
        if (call.method == 'checkAvailability') {
          return {'supported': arSupported};
        }
        return null;
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel(PlatformSpatialTracker.eventChannelName),
      (call) async => null,
    );
    messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (call) async {
        if (call.method == 'create') return 0;
        return null;
      },
    );

    addTearDown(() {
      messenger.setMockMethodCallHandler(
        const MethodChannel(PlatformSpatialTracker.methodChannelName),
        null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel(PlatformSpatialTracker.eventChannelName),
        null,
      );
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    });

    final repo = StoreLocalRepository.inMemory();
    addTearDown(repo.close);
    final api = _ChannelTestApiStub();
    final outcome = (await tester.runAsync(
      () => repo.syncStore(lojaId: 'loja-pc', apiClient: api),
    ))!;

    const prod = BuyerProduto(
      id: 'prod-1',
      codigoInterno: 'COD-1',
      nome: 'Item Teste Android',
      alocacoes: [
        BuyerAlocacao(
          id: 'aloc-1',
          posicaoId: 'pos-1',
          posicaoCodigo: 'C01-E01',
          corredor: 'C01',
          lado: 'esquerda',
          tipo: AlocacaoTipo.principal,
        ),
      ],
    );

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      // Sem ARCore disponivel -> degrada para modo 2D continuo.
      await tester.pumpWidget(
        MaterialApp(
          home: Navigation2dScreen(
            storeData: outcome.store,
            produto: prod,
            repository: repo,
            apiClient: api,
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();

      expect(recordedCalls.map((c) => c.method), contains('checkAvailability'));
      expect(find.byKey(const Key('nav-2d-canvas')), findsOneWidget);
      expect(find.byKey(const Key('nav-native-ar-camera-host')), findsNothing);

      // Agora com ARCore disponivel e ancora recebida -> ativa PlatformViewLink nativo.
      arSupported = true;
      recordedCalls.clear();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          home: Navigation2dScreen(
            storeData: outcome.store,
            produto: prod,
            repository: repo,
            apiClient: api,
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();

      const codec = StandardMethodCodec();
      await messenger.handlePlatformMessage(
        PlatformSpatialTracker.eventChannelName,
        codec.encodeSuccessEnvelope({
          'type': 'anchor',
          'anchor_id': 'anc-1',
          'x': 2.0,
          'y': 2.0,
          'heading_rad': 0.0,
          'consistent_frames': 2,
        }),
        (_) {},
      );
      await tester.pumpAndSettle();

      expect(recordedCalls.map((c) => c.method), containsAll(['checkAvailability', 'configureAnchors', 'start']));
      expect(find.byKey(const Key('nav-native-ar-camera-host')), findsOneWidget);
      expect(find.byType(PlatformViewLink), findsOneWidget);
      expect(find.byType(AndroidViewSurface), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
