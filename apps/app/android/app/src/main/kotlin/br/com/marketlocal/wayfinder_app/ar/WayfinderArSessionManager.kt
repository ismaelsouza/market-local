package br.com.marketlocal.wayfinder_app.ar

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.view.Display
import android.view.Surface
import androidx.core.content.ContextCompat
import com.google.ar.core.ArCoreApk
import com.google.ar.core.Frame
import com.google.ar.core.TrackingState
import com.google.ar.core.exceptions.NotYetAvailableException
import io.flutter.plugin.common.EventChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Conecta o ciclo ARCore/JNI (headless pre-calibracao + PlatformView pos-calibracao)
 * ao canal Flutter sem trafegar frames YUV.
 */
class WayfinderArSessionManager(
    context: Context,
    private val cameraPermissionRequester: ((onResult: (Boolean) -> Unit) -> Unit)? = null,
) {
    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val backend = WayfinderAprilTagBridge(minConsistentFrames = 2)
    private val controller = WayfinderArSessionController(backend = backend)
    private val headlessRunner = HeadlessArCoreRunner(appContext)
    private val lifecycleLock = Any()

    private val workerExecutor: ExecutorService = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "wayfinder-apriltag-worker").apply { isDaemon = true }
    }

    private val backSensorOrientation: Int = readBackSensorOrientation(appContext)

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    @Volatile
    private var isPlatformViewAttached: Boolean = false

    @Volatile
    private var destroyed: Boolean = false

    @Volatile
    private var sessionRequestGen: Long = 0L

    init {
        controller.setEventEmitter { payload ->
            mainHandler.post {
                if (!destroyed) {
                    eventSink?.success(payload)
                }
            }
        }
    }

    fun checkAvailability(onResult: (Boolean) -> Unit) {
        pollAvailability(attemptsRemaining = MAX_AVAILABILITY_POLL_ATTEMPTS, onResult = onResult)
    }

    private fun pollAvailability(attemptsRemaining: Int, onResult: (Boolean) -> Unit) {
        if (destroyed) {
            onResult(false)
            return
        }
        val availability = try {
            ArCoreApk.getInstance().checkAvailability(appContext)
        } catch (_: Throwable) {
            onResult(false)
            return
        }
        if (availability.isTransient && attemptsRemaining > 0) {
            mainHandler.postDelayed(
                { pollAvailability(attemptsRemaining - 1, onResult) },
                AVAILABILITY_POLL_DELAY_MS,
            )
            return
        }
        onResult(availability == ArCoreApk.Availability.SUPPORTED_INSTALLED)
    }

    fun setEventSink(sink: EventChannel.EventSink?) {
        eventSink = sink
    }

    fun setLookAheadObserver(observer: ((ArrowWorldTransform?) -> Unit)?) {
        controller.setLookAheadObserver(observer)
    }

    fun configureAnchors(rawAnchors: List<Map<*, *>>) {
        controller.configureAnchors(rawAnchors)
    }

    fun setLookAheadTarget(x: Double, y: Double) {
        controller.setLookAheadTarget(x, y)
    }

    fun startSession() {
        if (destroyed) return
        val gen = ++sessionRequestGen
        checkAvailability { supported ->
            if (!supported || destroyed || sessionRequestGen != gen) return@checkAvailability
            controller.start()
            ensureHeadlessRunningIfNeeded()
        }
    }

    fun stopSession() {
        sessionRequestGen++
        controller.stop()
        headlessRunner.stopAndAwait()
    }

    fun onPlatformViewAttaching() {
        synchronized(lifecycleLock) {
            isPlatformViewAttached = true
            headlessRunner.stopAndAwait()
            controller.onPlatformViewReattached()
        }
    }

    fun onPlatformViewDetached() {
        synchronized(lifecycleLock) {
            isPlatformViewAttached = false
            controller.onPlatformViewReattached()
        }
        if (!destroyed && controller.isRunning()) {
            ensureHeadlessRunningIfNeeded()
        }
    }

    fun reportSessionFailure() {
        controller.reportSessionFailure()
    }

    fun resolveCurrentSensorToDisplayRotation(): Int {
        val displayRot = resolveDisplayRotation(appContext)
        val displayDeg = when (displayRot) {
            Surface.ROTATION_90 -> 90
            Surface.ROTATION_180 -> 180
            Surface.ROTATION_270 -> 270
            else -> 0
        }
        return (backSensorOrientation - displayDeg + 360) % 360
    }

    fun onArCoreFrame(frame: Frame, sensorToDisplayRotationDegrees: Int) {
        if (destroyed) return

        val tracking = when (frame.camera.trackingState) {
            TrackingState.TRACKING -> ArTrackingState.TRACKING
            TrackingState.PAUSED -> ArTrackingState.PAUSED
            TrackingState.STOPPED -> ArTrackingState.STOPPED
        }

        val camPose = frame.camera.pose
        val translation = camPose.translation
        val forward = camPose.getTransformedAxis(2, -1f)
        val snapshot = ArCameraSnapshot(
            tx = translation[0].toDouble(),
            ty = translation[1].toDouble(),
            tz = translation[2].toDouble(),
            fwdX = forward[0].toDouble(),
            fwdZ = forward[2].toDouble(),
        )

        val timestampNs = frame.timestamp
        controller.onFrameTick(tracking, snapshot, timestampNs)

        val slotEpoch = controller.tryAcquireDetectionSlot(timestampNs) ?: return

        val image = try {
            frame.acquireCameraImage()
        } catch (_: NotYetAvailableException) {
            controller.releaseDetectionSlot(slotEpoch)
            return
        } catch (_: Throwable) {
            controller.releaseDetectionSlot(slotEpoch)
            return
        }

        val extracted = try {
            val arIntrinsics = frame.camera.imageIntrinsics
            val focal = arIntrinsics.focalLength
            val principal = arIntrinsics.principalPoint
            val intrinsicsData = CameraIntrinsicsData(
                fx = focal[0].toDouble(),
                fy = focal[1].toDouble(),
                cx = principal[0].toDouble(),
                cy = principal[1].toDouble(),
            )
            LuminanceExtractor.extractAndClose(
                image = image,
                intrinsics = intrinsicsData,
                rotationDegrees = sensorToDisplayRotationDegrees,
            )
        } catch (_: Throwable) {
            null
        }

        if (extracted == null) {
            controller.releaseDetectionSlot(slotEpoch)
            return
        }

        try {
            workerExecutor.execute {
                controller.processLuminanceOnWorker(
                    frame = extracted,
                    cameraSnapshot = snapshot,
                    expectedEpoch = slotEpoch,
                )
            }
        } catch (_: Throwable) {
            controller.releaseDetectionSlot(slotEpoch)
        }
    }

    fun destroy() {
        destroyed = true
        sessionRequestGen++
        controller.stop()
        headlessRunner.stopAndAwait()

        workerExecutor.shutdownNow()
        try {
            workerExecutor.awaitTermination(WORKER_SHUTDOWN_TIMEOUT_MS, TimeUnit.MILLISECONDS)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }

        backend.close()
        eventSink = null
    }

    private fun ensureHeadlessRunningIfNeeded() {
        if (destroyed || isPlatformViewAttached || !controller.isRunning()) return
        val granted = ContextCompat.checkSelfPermission(
            appContext,
            Manifest.permission.CAMERA,
        ) == PackageManager.PERMISSION_GRANTED

        if (granted) {
            startHeadlessIfDetached()
            return
        }

        val requester = cameraPermissionRequester
        if (requester == null) {
            controller.reportSessionFailure()
            return
        }
        requester { isGranted ->
            if (isGranted) {
                startHeadlessIfDetached()
            } else {
                controller.reportSessionFailure()
            }
        }
    }

    private fun startHeadlessIfDetached() {
        synchronized(lifecycleLock) {
            if (destroyed || isPlatformViewAttached || !controller.isRunning()) return
            headlessRunner.start(
                sensorRotationProvider = ::resolveCurrentSensorToDisplayRotation,
                displayRotationProvider = { resolveDisplayRotation(appContext) },
                onFrame = ::onArCoreFrame,
                onFailure = ::reportSessionFailure,
            )
        }
    }

    companion object {
        private const val MAX_AVAILABILITY_POLL_ATTEMPTS = 5
        private const val AVAILABILITY_POLL_DELAY_MS = 200L
        private const val WORKER_SHUTDOWN_TIMEOUT_MS = 500L

        private fun readBackSensorOrientation(context: Context): Int {
            return try {
                val cameraManager =
                    context.getSystemService(Context.CAMERA_SERVICE) as? CameraManager
                val backId = cameraManager?.cameraIdList?.firstOrNull { id ->
                    cameraManager.getCameraCharacteristics(id)
                        .get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
                }
                if (backId != null) {
                    cameraManager.getCameraCharacteristics(backId)
                        .get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
                } else {
                    90
                }
            } catch (_: Throwable) {
                90
            }
        }

        private fun resolveDisplayRotation(context: Context): Int {
            return try {
                val dm = context.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager
                dm?.getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: Surface.ROTATION_0
            } catch (_: Throwable) {
                Surface.ROTATION_0
            }
        }
    }
}
