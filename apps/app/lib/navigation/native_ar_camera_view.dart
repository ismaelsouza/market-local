import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'platform_spatial_tracker.dart';

/// Hospeda a view nativa AR (ARKit/RealityKit no iOS; ARCore/SceneView no Android) abaixo do HUD Flutter.
class NativeArCameraHost extends StatelessWidget {
  const NativeArCameraHost({
    super.key,
    required this.topHud,
    required this.minimap,
    this.arrivalCard,
  });

  final Widget topHud;
  final Widget minimap;
  final Widget? arrivalCard;

  @override
  Widget build(BuildContext context) {
    final bool isIos =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final bool isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

    return Stack(
      key: const Key('nav-native-ar-camera-host'),
      fit: StackFit.expand,
      children: [
        if (isIos)
          const UiKitView(
            viewType: PlatformSpatialTracker.arViewType,
            creationParamsCodec: StandardMessageCodec(),
          )
        else if (isAndroid)
          PlatformViewLink(
            viewType: PlatformSpatialTracker.arViewType,
            surfaceFactory: (context, controller) {
              return AndroidViewSurface(
                controller: controller as AndroidViewController,
                gestureRecognizers:
                    const <Factory<OneSequenceGestureRecognizer>>{},
                hitTestBehavior: PlatformViewHitTestBehavior.opaque,
              );
            },
            onCreatePlatformView: (params) {
              return PlatformViewsService.initExpensiveAndroidView(
                id: params.id,
                viewType: PlatformSpatialTracker.arViewType,
                layoutDirection: TextDirection.ltr,
                creationParamsCodec: const StandardMessageCodec(),
              )
                ..addOnPlatformViewCreatedListener(
                  params.onPlatformViewCreated,
                )
                ..create();
            },
          )
        else
          const ColoredBox(color: Color(0xFF14181D)),
        Positioned(
          top: 12,
          left: 12,
          right: 12,
          child: topHud,
        ),
        Positioned(
          right: 12,
          bottom: arrivalCard != null ? 210 : 12,
          child: minimap,
        ),
        if (arrivalCard != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: arrivalCard!,
          ),
      ],
    );
  }
}
