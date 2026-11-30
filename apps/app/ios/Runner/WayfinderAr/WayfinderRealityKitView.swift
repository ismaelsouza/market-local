import ARKit
import Flutter
import RealityKit
import UIKit

final class WayfinderRealityKitViewFactory: NSObject, FlutterPlatformViewFactory {
    private let sessionManager: WayfinderArSessionManager

    init(sessionManager: WayfinderArSessionManager) {
        self.sessionManager = sessionManager
        super.init()
    }

    func create(
        withFrame frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?
    ) -> FlutterPlatformView {
        WayfinderRealityKitPlatformView(frame: frame, sessionManager: sessionManager)
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        FlutterStandardMessageCodec.sharedInstance()
    }
}

final class WayfinderRealityKitPlatformView: NSObject, FlutterPlatformView, WayfinderArSessionObserver {
    private let arView: ARView
    private let arrowAnchor = AnchorEntity(world: .zero)
    private let arrowEntity: Entity
    private weak var sessionManager: WayfinderArSessionManager?

    init(frame: CGRect, sessionManager: WayfinderArSessionManager) {
        self.arView = ARView(
            frame: frame,
            cameraMode: .ar,
            automaticallyConfigureSession: false
        )
        self.arView.session = sessionManager.session
        self.arrowEntity = Self.buildSignalVoltArrowEntity()
        self.sessionManager = sessionManager
        super.init()

        arrowAnchor.addChild(arrowEntity)
        arrowEntity.isEnabled = false
        arView.scene.addAnchor(arrowAnchor)
        sessionManager.observer = self
    }

    func view() -> UIView {
        arView
    }

    func arSessionDidUpdateLookAhead(arWorldPoint: SIMD2<Float>?, cameraTransform: simd_float4x4) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard let target = arWorldPoint else {
                self.arrowEntity.isEnabled = false
                return
            }

            let camPos = SIMD3<Float>(
                cameraTransform.columns.3.x,
                cameraTransform.columns.3.y,
                cameraTransform.columns.3.z
            )
            let fwd = simd_normalize(SIMD3<Float>(
                -cameraTransform.columns.2.x,
                0,
                -cameraTransform.columns.2.z
            ))

            let pos = SIMD3<Float>(
                camPos.x + fwd.x * 1.4,
                camPos.y - 0.35,
                camPos.z + fwd.z * 1.4
            )
            let dir = SIMD3<Float>(target.x - camPos.x, 0, target.y - camPos.z)
            let len = simd_length(dir)
            if len > 0.05 {
                let normDir = dir / len
                let yaw = atan2(normDir.x, normDir.z)
                self.arrowEntity.position = pos
                self.arrowEntity.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
                self.arrowEntity.isEnabled = true
            }
        }
    }

    /// Monta seta 3D `#D4FF00` (--signal-volt) com contorno escuro `#111315`.
    private static func buildSignalVoltArrowEntity() -> Entity {
        let root = Entity()
        let voltColor = UIColor(red: 212.0 / 255.0, green: 1.0, blue: 0.0, alpha: 1.0)
        let mat = UnlitMaterial(color: voltColor)

        let shaftMesh = MeshResource.generateBox(size: SIMD3<Float>(0.10, 0.03, 0.32))
        let shaft = ModelEntity(mesh: shaftMesh, materials: [mat])
        shaft.position = SIMD3<Float>(0, 0, -0.08)

        let tipMesh = MeshResource.generateBox(size: SIMD3<Float>(0.22, 0.035, 0.16))
        let tip = ModelEntity(mesh: tipMesh, materials: [mat])
        tip.position = SIMD3<Float>(0, 0, 0.14)
        tip.orientation = simd_quatf(angle: .pi / 4, axis: SIMD3<Float>(0, 1, 0))

        root.addChild(shaft)
        root.addChild(tip)
        return root
    }
}
