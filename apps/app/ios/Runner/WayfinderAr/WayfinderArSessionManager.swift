import ARKit
import Flutter
import Foundation
import simd

protocol WayfinderArSessionObserver: AnyObject {
    func arSessionDidUpdateLookAhead(arWorldPoint: SIMD2<Float>?, cameraTransform: simd_float4x4)
}

final class WayfinderArSessionManager: NSObject, ARSessionDelegate {
    let session = ARSession()
    weak var observer: WayfinderArSessionObserver?

    var isSupported: Bool {
        ARWorldTrackingConfiguration.isSupported
    }

    private let detectionQueue = DispatchQueue(
        label: "dev.wayfinder.apriltag.detector",
        qos: .userInitiated
    )
    private let stateLock = NSLock()

    private var ctx41h12: OpaquePointer?
    private var ctx36h11: OpaquePointer?
    private var anchorsByKey: [String: WayfinderAnchorPlacement] = [:]
    private var eventSink: FlutterEventSink?
    private var isRunning = false
    private var isCalibrated = false
    private var isProcessingFrame = false
    private var lastDetectionTimestamp: TimeInterval = 0
    private var lastPoseEmitTimestamp: TimeInterval = 0
    private var vioDegradedStartTimestamp: TimeInterval?

    private var calibrationOffset: (dx: Double, dy: Double, yawRad: Double)?
    private var lookAheadPlanta: (x: Double, y: Double)?

    override init() {
        super.init()
        session.delegate = self
    }

    deinit {
        stopSession()
        if let ctx41 = ctx41h12 {
            wf_apriltag_destroy(ctx41)
        }
        if let ctx36 = ctx36h11 {
            wf_apriltag_destroy(ctx36)
        }
    }

    func setEventSink(_ sink: FlutterEventSink?) {
        stateLock.lock()
        eventSink = sink
        stateLock.unlock()
    }

    func configureAnchors(_ rawAnchors: [[String: Any]]) {
        var mapped: [String: WayfinderAnchorPlacement] = [:]
        for raw in rawAnchors {
            if let anchor = WayfinderAnchorPlacement(dictionary: raw) {
                let key = Self.anchorKey(family: anchor.family, tagId: anchor.tagId)
                mapped[key] = anchor
            }
        }
        stateLock.lock()
        anchorsByKey = mapped
        stateLock.unlock()
    }

    func setLookAheadTarget(x: Double, y: Double) {
        stateLock.lock()
        lookAheadPlanta = (x, y)
        let offset = calibrationOffset
        stateLock.unlock()

        if let offset, let frame = session.currentFrame {
            let arPt = WayfinderPoseMath.arWorldPointFromPlanta(
                plantaX: x,
                plantaY: y,
                plantaOriginFromArOrigin: offset
            )
            observer?.arSessionDidUpdateLookAhead(
                arWorldPoint: arPt,
                cameraTransform: frame.camera.transform
            )
        }
    }

    func startSession() {
        guard isSupported else { return }
        ensureDetectorsCreated()

        stateLock.lock()
        isRunning = true
        isCalibrated = false
        calibrationOffset = nil
        lastDetectionTimestamp = 0
        lastPoseEmitTimestamp = 0
        vioDegradedStartTimestamp = nil
        stateLock.unlock()

        if let ctx41 = ctx41h12 { wf_apriltag_reset_consistency(ctx41) }
        if let ctx36 = ctx36h11 { wf_apriltag_reset_consistency(ctx36) }

        let config = ARWorldTrackingConfiguration()
        config.worldAlignment = .gravity
        config.isAutoFocusEnabled = true
        session.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    func stopSession() {
        stateLock.lock()
        isRunning = false
        stateLock.unlock()
        session.pause()
    }

    private func ensureDetectorsCreated() {
        if ctx41h12 == nil {
            var cfg = wf_apriltag_default_config(WF_FAMILY_TAG_STANDARD_41H12)
            cfg.min_consistent_frames = 2
            ctx41h12 = wf_apriltag_create(&cfg)
        }
        if ctx36h11 == nil {
            var cfg = wf_apriltag_default_config(WF_FAMILY_TAG_36H11)
            cfg.min_consistent_frames = 2
            ctx36h11 = wf_apriltag_create(&cfg)
        }
    }

    // MARK: - ARSessionDelegate

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let now = frame.timestamp
        stateLock.lock()
        let running = isRunning
        let calibrated = isCalibrated
        let busy = isProcessingFrame
        let offset = calibrationOffset
        let target = lookAheadPlanta
        let minInterval: TimeInterval = calibrated ? 0.5 : 0.125 // 8 Hz pre-calibracao (faixa 5-10 Hz)
        let shouldDetect = running && !busy && (now - lastDetectionTimestamp >= minInterval)
        if shouldDetect {
            isProcessingFrame = true
            lastDetectionTimestamp = now
        }
        let shouldEmitPose = running && calibrated && offset != nil && (now - lastPoseEmitTimestamp >= 0.1)
        let dt = lastPoseEmitTimestamp > 0 ? max(0.05, now - lastPoseEmitTimestamp) : 0.1
        if shouldEmitPose {
            lastPoseEmitTimestamp = now
        }
        stateLock.unlock()

        handleTrackingState(frame.camera.trackingState, timestamp: now)

        if let offset, calibrated {
            let plantaPose = WayfinderPoseMath.plantaPoseFromArTransform(
                cameraTransform: frame.camera.transform,
                plantaOriginFromArOrigin: offset
            )
            if shouldEmitPose {
                emitEvent([
                    "type": "pose",
                    "x": plantaPose.x,
                    "y": plantaPose.y,
                    "heading_rad": plantaPose.headingRad,
                    "dt_seconds": dt,
                ])
            }
            if let target {
                let arPt = WayfinderPoseMath.arWorldPointFromPlanta(
                    plantaX: target.x,
                    plantaY: target.y,
                    plantaOriginFromArOrigin: offset
                )
                observer?.arSessionDidUpdateLookAhead(
                    arWorldPoint: arPt,
                    cameraTransform: frame.camera.transform
                )
            }
        }

        if shouldDetect {
            scheduleAprilTagDetection(frame: frame)
        }
    }

    private func handleTrackingState(_ state: ARCamera.TrackingState, timestamp: TimeInterval) {
        switch state {
        case .normal:
            stateLock.lock()
            let wasDegraded = vioDegradedStartTimestamp != nil
            vioDegradedStartTimestamp = nil
            stateLock.unlock()
            if wasDegraded {
                emitEvent([
                    "type": "vio",
                    "quality": "good",
                    "degraded_seconds": 0.0,
                ])
            }
        case .limited:
            stateLock.lock()
            if vioDegradedStartTimestamp == nil {
                vioDegradedStartTimestamp = timestamp
            }
            let elapsed = timestamp - (vioDegradedStartTimestamp ?? timestamp)
            stateLock.unlock()
            emitEvent([
                "type": "vio",
                "quality": elapsed >= 3.0 ? "lost" : "degraded",
                "degraded_seconds": elapsed,
            ])
        case .notAvailable:
            stateLock.lock()
            if vioDegradedStartTimestamp == nil {
                vioDegradedStartTimestamp = timestamp
            }
            let elapsed = timestamp - (vioDegradedStartTimestamp ?? timestamp)
            stateLock.unlock()
            emitEvent([
                "type": "vio",
                "quality": "lost",
                "degraded_seconds": max(elapsed, 3.0),
            ])
        }
    }

    private func scheduleAprilTagDetection(frame: ARFrame) {
        let pixelBuffer = frame.capturedImage
        guard CVPixelBufferGetPlaneCount(pixelBuffer) >= 1 else {
            stateLock.lock()
            isProcessingFrame = false
            stateLock.unlock()
            return
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        guard let baseAddr = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else {
            CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)
            stateLock.lock()
            isProcessingFrame = false
            stateLock.unlock()
            return
        }

        let width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        let byteCount = stride * height
        // Copia somente o plano Y (luminancia) e libera o CVPixelBuffer imediatamente; nunca envia pixels ao Dart.
        let yPlaneData = Data(bytes: baseAddr, count: byteCount)
        CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)

        let intrinsics = frame.camera.intrinsics
        let wfIntrinsics = wf_camera_intrinsics_t(
            fx: Double(intrinsics.columns.0.x),
            fy: Double(intrinsics.columns.1.y),
            cx: Double(intrinsics.columns.2.x),
            cy: Double(intrinsics.columns.2.y)
        )
        let cameraTransform = frame.camera.transform

        stateLock.lock()
        let currentAnchors = anchorsByKey
        stateLock.unlock()

        detectionQueue.async { [weak self] in
            guard let self else { return }
            defer {
                self.stateLock.lock()
                self.isProcessingFrame = false
                self.stateLock.unlock()
            }

            if currentAnchors.isEmpty { return }
            let defaultSizeMeters = currentAnchors.values.first?.sizeMeters ?? 0.14

            self.runFamilyDetection(
                ctx: self.ctx41h12,
                family: WF_FAMILY_TAG_STANDARD_41H12,
                yPlaneData: yPlaneData,
                width: width,
                height: height,
                stride: stride,
                tagSizeMeters: defaultSizeMeters,
                intrinsics: wfIntrinsics,
                cameraTransform: cameraTransform,
                anchors: currentAnchors
            )
            self.runFamilyDetection(
                ctx: self.ctx36h11,
                family: WF_FAMILY_TAG_36H11,
                yPlaneData: yPlaneData,
                width: width,
                height: height,
                stride: stride,
                tagSizeMeters: defaultSizeMeters,
                intrinsics: wfIntrinsics,
                cameraTransform: cameraTransform,
                anchors: currentAnchors
            )
        }
    }

    private func runFamilyDetection(
        ctx: OpaquePointer?,
        family: wf_tag_family_t,
        yPlaneData: Data,
        width: Int,
        height: Int,
        stride: Int,
        tagSizeMeters: Double,
        intrinsics: wf_camera_intrinsics_t,
        cameraTransform: simd_float4x4,
        anchors: [String: WayfinderAnchorPlacement]
    ) {
        guard let ctx else { return }
        var results = [wf_tag_pose_result_t](
            repeating: wf_tag_pose_result_t(),
            count: 8
        )

        let count: Int32 = yPlaneData.withUnsafeBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return 0
            }
            return wf_apriltag_detect_y_plane(
                ctx,
                ptr,
                Int32(width),
                Int32(height),
                Int32(stride),
                tagSizeMeters,
                intrinsics,
                &results,
                8
            )
        }

        for i in 0..<Int(count) {
            let res = results[i]
            let key = Self.anchorKey(family: family, tagId: res.tag_id)
            guard let anchor = anchors[key] else { continue }
            guard res.status == WF_STATUS_ACCEPTED else { continue }

            let plantaPose = WayfinderPoseMath.plantaPoseFromTagObservation(
                anchor: anchor,
                poseResult: res
            )

            let arX = Double(cameraTransform.columns.3.x)
            let arZ = Double(cameraTransform.columns.3.z)
            let arFwdX = -Double(cameraTransform.columns.2.x)
            let arFwdZ = -Double(cameraTransform.columns.2.z)
            let arYaw = atan2(arFwdZ, arFwdX)
            let yawOffset = plantaPose.headingRad - arYaw
            let cosY = cos(yawOffset)
            let sinY = sin(yawOffset)
            let dx = plantaPose.x - (arX * cosY - arZ * sinY)
            let dy = plantaPose.y - (arX * sinY + arZ * cosY)

            stateLock.lock()
            isCalibrated = true
            calibrationOffset = (dx: dx, dy: dy, yawRad: yawOffset)
            stateLock.unlock()

            emitEvent([
                "type": "anchor",
                "anchor_id": anchor.id,
                "x": plantaPose.x,
                "y": plantaPose.y,
                "heading_rad": plantaPose.headingRad,
                "consistent_frames": Int(res.consistent_frames),
            ])
            break
        }
    }

    private func emitEvent(_ payload: [String: Any]) {
        stateLock.lock()
        let sink = eventSink
        stateLock.unlock()
        guard let sink else { return }
        DispatchQueue.main.async {
            sink(payload)
        }
    }

    private static func anchorKey(family: wf_tag_family_t, tagId: Int32) -> String {
        "\(family.rawValue):\(tagId)"
    }
}
