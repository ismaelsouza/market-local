package br.com.marketlocal.wayfinder_app.ar

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Surface
import android.view.WindowManager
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

    init {
        controller.setEventEmitter { payload ->
            mainHandler.post {
                if (!destroyed) {
                    eventSink?.success(payload)
                }
            }
        }
    }

    val isSupported: Boolean
        get() = try {
            val availability = ArCoreApk.getInstance().checkAvailability(appContext)
            ArCoreAvailabilityMapper.isReady(availability)
        } catch (_: Throwable) {
            false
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
        onResult(ArCoreAvailabilityMapper.isReady(availability))
    }

    fun setEventSink(sink: EventChannel.EventSink?) {
        eventSink = sink
    }

    fun setLookAheadObserver(observer: WayfinderLookAheadObserver?) {
        controller.setLookAheadObserver(observer)
    }

    fun configureAnchors(rawAnchors: List<Map<*, *>>) {
        controller.configureAnchors(rawAnchors)
    }

    fun setLookAheadTarget(x: Double, y: Double) {
        controller.setLookAheadTarget(x, y)
    }

    fun startSession() {
        if (destroyed || !isSupported) return
        controller.start()
        ensureHeadlessRunningIfNeeded()
    }

    fun stopSession() {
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

        val source = AndroidCameraImageSource(image)
        var submitted = false
        try {
            val arIntrinsics = frame.camera.imageIntrinsics
            val focal = arIntrinsics.focalLength
            val principal = arIntrinsics.principalPoint
            val intrinsicsData = CameraIntrinsicsData(
                fx = focal[0].toDouble(),
                fy = focal[1].toDouble(),
                cx = principal[0].toDouble(),
                cy = principal[1].toDouble(),
            )
            val task = PendingImageTask(
                controller = controller,
                source = source,
                intrinsics = intrinsicsData,
                rotationDegrees = sensorToDisplayRotationDegrees,
                cameraSnapshot = snapshot,
                slotEpoch = slotEpoch,
            )
            workerExecutor.execute(task)
            submitted = true
        } catch (_: Throwable) {
            // Tratado no finally quando !submitted.
        } finally {
            if (!submitted) {
                source.close()
                controller.releaseDetectionSlot(slotEpoch)
            }
        }
    }

    fun destroy() {
        destroyed = true
        controller.stop()
        headlessRunner.stopAndAwait()

        val unstarted = workerExecutor.shutdownNow()
        for (runnable in unstarted) {
            (runnable as? AutoCloseable)?.let {
                try {
                    it.close()
                } catch (_: Throwable) {
                }
            }
        }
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

    private class PendingImageTask(
        private val controller: WayfinderArSessionController,
        private val source: CameraImageSource,
        private val intrinsics: CameraIntrinsicsData,
        private val rotationDegrees: Int,
        private val cameraSnapshot: ArCameraSnapshot,
        private val slotEpoch: Long,
    ) : Runnable, AutoCloseable {
        override fun run() {
            controller.processImageOnWorker(
                imageSource = source,
                intrinsics = intrinsics,
                rotationDegrees = rotationDegrees,
                cameraSnapshot = cameraSnapshot,
                expectedEpoch = slotEpoch,
            )
        }

        override fun close() {
            source.close()
            controller.releaseDetectionSlot(slotEpoch)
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
                @Suppress("DEPRECATION")
                (context.getSystemService(Context.WINDOW_SERVICE) as? WindowManager)
                    ?.defaultDisplay?.rotation ?: Surface.ROTATION_0
            } catch (_: Throwable) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    try {
                        context.display.rotation
                    } catch (_: Throwable) {
                        Surface.ROTATION_0
                    }
                } else {
                    Surface.ROTATION_0
                }
            }
        }
    }
}
