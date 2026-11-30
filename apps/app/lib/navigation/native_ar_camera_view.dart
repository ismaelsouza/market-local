import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'platform_spatial_tracker.dart';

/// Hospeda o `UiKitView` nativo do RealityKit/ARKit abaixo do HUD fosco Flutter.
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

    return Stack(
      key: const Key('nav-native-ar-camera-host'),
      fit: StackFit.expand,
      children: [
        if (isIos)
          const UiKitView(
            viewType: PlatformSpatialTracker.arViewType,
            creationParamsCodec: StandardMessageCodec(),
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
