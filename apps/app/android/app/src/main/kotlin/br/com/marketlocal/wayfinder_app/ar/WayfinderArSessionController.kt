package br.com.marketlocal.wayfinder_app.ar

/**
 * Controlador puro de sessao ARCore: coordena throttling (8 Hz pre-calibracao),
 * decodificacao de eventos SpatialTracker, e degradacao VIO >= 3 s sem dependencia de Views.
 */
class WayfinderArSessionController(
    private val backend: AprilTagDetectorBackend,
) {
    private val lock = Any()

    private var eventEmitter: ((Map<String, Any>) -> Unit)? = null
    private var lookAheadObserver: ((ArrowWorldTransform?) -> Unit)? = null

    private var anchorsByKey: Map<String, WayfinderAnchorPlacement> = emptyMap()
    private var sessionEpoch: Long = 0L
    private var isRunning = false
    private var isCalibrated = false
    private var inFlightSlotEpoch: Long? = null
    private var lastDetectionTimestampNs = 0L
    private var lastPoseEmitTimestampNs = 0L
    private var vioDegradedStartNs: Long? = null
    private var lastVioQuality: String? = null
    private var lastVioEmitNs = 0L

    private var calibrationOffset: CalibrationOffset? = null
    private var lookAheadPlanta: Pair<Double, Double>? = null
    private var latestCamera: ArCameraSnapshot? = null

    fun setEventEmitter(emitter: ((Map<String, Any>) -> Unit)?) {
        synchronized(lock) {
            eventEmitter = emitter
        }
    }

    fun setLookAheadObserver(observer: ((ArrowWorldTransform?) -> Unit)?) {
        synchronized(lock) {
            lookAheadObserver = observer
        }
    }

    fun configureAnchors(rawAnchors: List<Map<*, *>>) {
        val mapped = buildMap {
            for (raw in rawAnchors) {
                val anchor = WayfinderAnchorPlacement.fromMap(raw) ?: continue
                put(anchor.key(), anchor)
            }
        }
        synchronized(lock) {
            anchorsByKey = mapped
        }
    }

    fun setLookAheadTarget(x: Double, y: Double) {
        val offset: CalibrationOffset?
        val camera: ArCameraSnapshot?
        val observer: ((ArrowWorldTransform?) -> Unit)?
        synchronized(lock) {
            lookAheadPlanta = Pair(x, y)
            offset = calibrationOffset
            camera = latestCamera
            observer = lookAheadObserver
        }
        if (offset != null && camera != null) {
            notifyLookAhead(observer, offset, camera, Pair(x, y))
        }
    }

    fun isRunning(): Boolean = synchronized(lock) { isRunning }

    fun start() {
        synchronized(lock) {
            resetStateLocked(running = true, resetCalibrated = true)
        }
        backend.resetConsistency()
    }

    /**
     * Chamado quando a PlatformView (ou sessao headless apos detach) assume novo sistema ARWorld.
     */
    fun onPlatformViewReattached() {
        val observer: ((ArrowWorldTransform?) -> Unit)?
        synchronized(lock) {
            resetStateLocked(running = isRunning, resetCalibrated = false)
            observer = lookAheadObserver
        }
        observer?.invoke(null)
        backend.resetConsistency()
    }

    fun stop() {
        val observer: ((ArrowWorldTransform?) -> Unit)?
        synchronized(lock) {
            sessionEpoch++
            isRunning = false
            inFlightSlotEpoch = null
            vioDegradedStartNs = null
            lastVioQuality = null
            lastVioEmitNs = 0L
            observer = lookAheadObserver
        }
        observer?.invoke(null)
    }

    fun releaseDetectionSlot(expectedEpoch: Long? = null) {
        synchronized(lock) {
            if (expectedEpoch == null || inFlightSlotEpoch == expectedEpoch) {
                inFlightSlotEpoch = null
            }
        }
    }

    fun tryAcquireDetectionSlot(timestampNs: Long): Long? {
        synchronized(lock) {
            if (!isRunning || inFlightSlotEpoch != null) return null
            val minIntervalNs = if (isCalibrated && calibrationOffset != null) {
                POST_CALIBRATION_INTERVAL_NS
            } else {
                PRE_CALIBRATION_INTERVAL_NS
            }
            if (lastDetectionTimestampNs != 0L && timestampNs - lastDetectionTimestampNs < minIntervalNs) {
                return null
            }
            val epoch = sessionEpoch
            inFlightSlotEpoch = epoch
            lastDetectionTimestampNs = timestampNs
            return epoch
        }
    }

    fun onFrameTick(
        trackingState: ArTrackingState,
        cameraSnapshot: ArCameraSnapshot,
        timestampNs: Long,
    ) {
        val running: Boolean
        val calibrated: Boolean
        val offset: CalibrationOffset?
        val target: Pair<Double, Double>?
        val shouldEmitPose: Boolean
        val dtSeconds: Double
        val observer: ((ArrowWorldTransform?) -> Unit)?
        val trackingOk = trackingState == ArTrackingState.TRACKING

        synchronized(lock) {
            latestCamera = cameraSnapshot
            running = isRunning
            calibrated = isCalibrated
            offset = calibrationOffset
            target = lookAheadPlanta
            observer = lookAheadObserver
            shouldEmitPose = running &&
                trackingOk &&
                calibrated &&
                offset != null &&
                (lastPoseEmitTimestampNs == 0L || timestampNs - lastPoseEmitTimestampNs >= POSE_EMIT_INTERVAL_NS)
            dtSeconds = if (lastPoseEmitTimestampNs > 0L) {
                maxOf(0.05, (timestampNs - lastPoseEmitTimestampNs) / 1_000_000_000.0)
            } else {
                0.1
            }
            if (shouldEmitPose) {
                lastPoseEmitTimestampNs = timestampNs
            }
        }

        if (!running) return

        evaluateTrackingState(trackingState, timestampNs)

        if (!trackingOk) {
            observer?.invoke(null)
            return
        }

        if (calibrated && offset != null) {
            if (shouldEmitPose) {
                val plantaPose = WayfinderPoseMath.plantaPoseFromArCamera(cameraSnapshot, offset)
                emit(
                    mapOf(
                        "type" to "pose",
                        "x" to plantaPose.x,
                        "y" to plantaPose.y,
                        "heading_rad" to plantaPose.headingRad,
                        "dt_seconds" to dtSeconds,
                    ),
                )
            }
            notifyLookAhead(observer, offset, cameraSnapshot, target)
        }
    }

    fun reportSessionFailure() {
        val shouldEmit: Boolean
        synchronized(lock) {
            shouldEmit = isRunning && lastVioQuality != "lost"
            if (shouldEmit) {
                lastVioQuality = "lost"
            }
        }
        if (!shouldEmit) return
        emit(
            mapOf(
                "type" to "vio",
                "quality" to "lost",
                "degraded_seconds" to VIO_LOSS_THRESHOLD_SECONDS,
            ),
        )
    }

    fun processLuminanceOnWorker(
        frame: ExtractedLuminanceFrame,
        cameraSnapshot: ArCameraSnapshot,
        expectedEpoch: Long? = null,
    ) {
        val capturedEpoch = expectedEpoch ?: synchronized(lock) { sessionEpoch }
        try {
            val currentAnchors: Map<String, WayfinderAnchorPlacement>
            val staleBeforeDetect: Boolean
            synchronized(lock) {
                staleBeforeDetect = !isRunning || sessionEpoch != capturedEpoch
                currentAnchors = anchorsByKey
            }
            if (staleBeforeDetect || currentAnchors.isEmpty()) return

            val groups = currentAnchors.values.groupBy { Pair(it.family, it.sizeMeters) }

            for ((groupKey, groupAnchors) in groups) {
                val (family, sizeMeters) = groupKey
                val groupByTagId = groupAnchors.associateBy { it.tagId }
                val detected = backend.detect(family, frame, sizeMeters)
                for (result in detected) {
                    if (result.status != NativeTagPoseResult.STATUS_ACCEPTED) continue
                    val anchor = groupByTagId[result.tagId] ?: continue

                    val plantaPose = WayfinderPoseMath.plantaPoseFromTagObservation(anchor, result)
                    val newOffset = WayfinderPoseMath.calibrateOffset(plantaPose, cameraSnapshot)

                    val target: Pair<Double, Double>?
                    val observer: ((ArrowWorldTransform?) -> Unit)?
                    synchronized(lock) {
                        if (!isRunning || sessionEpoch != capturedEpoch) {
                            return
                        }
                        isCalibrated = true
                        calibrationOffset = newOffset
                        target = lookAheadPlanta
                        observer = lookAheadObserver
                    }

                    emit(
                        mapOf(
                            "type" to "anchor",
                            "anchor_id" to anchor.id,
                            "x" to plantaPose.x,
                            "y" to plantaPose.y,
                            "heading_rad" to plantaPose.headingRad,
                            "consistent_frames" to result.consistentFrames,
                        ),
                    )
                    if (target != null) {
                        notifyLookAhead(observer, newOffset, cameraSnapshot, target)
                    }
                    return
                }
            }
        } finally {
            releaseDetectionSlot(capturedEpoch)
        }
    }

    private fun resetStateLocked(running: Boolean, resetCalibrated: Boolean) {
        sessionEpoch++
        isRunning = running
        if (resetCalibrated) {
            isCalibrated = false
        }
        inFlightSlotEpoch = null
        calibrationOffset = null
        lastDetectionTimestampNs = 0L
        lastPoseEmitTimestampNs = 0L
        vioDegradedStartNs = null
        lastVioQuality = null
        lastVioEmitNs = 0L
        latestCamera = null
    }

    private fun notifyLookAhead(
        observer: ((ArrowWorldTransform?) -> Unit)?,
        offset: CalibrationOffset,
        camera: ArCameraSnapshot,
        target: Pair<Double, Double>?,
    ) {
        if (observer == null) return
        if (target == null) {
            observer(null)
            return
        }
        val arPt = WayfinderPoseMath.arWorldPointFromPlanta(target.first, target.second, offset)
        observer(WayfinderPoseMath.computeArrowTransform(camera, arPt))
    }

    private fun evaluateTrackingState(state: ArTrackingState, timestampNs: Long) {
        val payload: Map<String, Any>? = synchronized(lock) {
            if (state == ArTrackingState.TRACKING) {
                val wasDegraded =
                    vioDegradedStartNs != null || (lastVioQuality != null && lastVioQuality != "good")
                vioDegradedStartNs = null
                if (wasDegraded) {
                    lastVioQuality = "good"
                    lastVioEmitNs = timestampNs
                    mapOf(
                        "type" to "vio",
                        "quality" to "good",
                        "degraded_seconds" to 0.0,
                    )
                } else {
                    null
                }
            } else {
                val start = vioDegradedStartNs ?: timestampNs.also { vioDegradedStartNs = it }
                val rawElapsed = maxOf(0.0, (timestampNs - start) / 1_000_000_000.0)
                val isStopped = state == ArTrackingState.STOPPED
                val elapsedSec = if (isStopped) maxOf(VIO_LOSS_THRESHOLD_SECONDS, rawElapsed) else rawElapsed
                val quality = if (isStopped || elapsedSec >= VIO_LOSS_THRESHOLD_SECONDS) "lost" else "degraded"
                val changed = lastVioQuality != quality
                val throttledDue = lastVioEmitNs == 0L || timestampNs - lastVioEmitNs >= VIO_EMIT_INTERVAL_NS
                if (changed || throttledDue) {
                    lastVioQuality = quality
                    lastVioEmitNs = timestampNs
                    mapOf(
                        "type" to "vio",
                        "quality" to quality,
                        "degraded_seconds" to elapsedSec,
                    )
                } else {
                    null
                }
            }
        }
        if (payload != null) {
            emit(payload)
        }
    }

    private fun emit(payload: Map<String, Any>) {
        val emitter: ((Map<String, Any>) -> Unit)?
        synchronized(lock) {
            emitter = eventEmitter
        }
        emitter?.invoke(payload)
    }

    companion object {
        // 125 ms = 8 Hz pre-calibracao (faixa 5-10 Hz); 500 ms = 2 Hz pos-calibracao.
        const val PRE_CALIBRATION_INTERVAL_NS: Long = 125_000_000L
        const val POST_CALIBRATION_INTERVAL_NS: Long = 500_000_000L
        const val POSE_EMIT_INTERVAL_NS: Long = 100_000_000L
        const val VIO_EMIT_INTERVAL_NS: Long = 500_000_000L
        const val VIO_LOSS_THRESHOLD_SECONDS: Double = 3.0
    }
}
