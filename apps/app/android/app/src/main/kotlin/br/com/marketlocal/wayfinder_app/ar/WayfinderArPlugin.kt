package br.com.marketlocal.wayfinder_app.ar

import android.content.Context
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class WayfinderArPlugin(
    context: Context,
    private val lifecycleProvider: () -> Lifecycle?,
    cameraPermissionRequester: ((onResult: (Boolean) -> Unit) -> Unit)? = null,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val sessionManager = WayfinderArSessionManager(
        context = context,
        cameraPermissionRequester = cameraPermissionRequester,
    )
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null

    fun attach(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val mChannel = MethodChannel(messenger, METHOD_CHANNEL_NAME)
        mChannel.setMethodCallHandler(this)
        methodChannel = mChannel

        val eChannel = EventChannel(messenger, EVENT_CHANNEL_NAME)
        eChannel.setStreamHandler(this)
        eventChannel = eChannel

        flutterEngine.platformViewsController.registry.registerViewFactory(
            AR_VIEW_TYPE,
            WayfinderSceneViewFactory(sessionManager, lifecycleProvider),
        )
    }

    fun detach() {
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
        sessionManager.destroy()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkAvailability" -> {
                sessionManager.checkAvailability { supported ->
                    result.success(mapOf("supported" to supported))
                }
            }
            "configureAnchors" -> {
                val rawAnchors = call.argument<List<Map<*, *>>>("anchors").orEmpty()
                sessionManager.configureAnchors(rawAnchors)
                result.success(null)
            }
            "setLookAheadTarget" -> {
                val x = call.argument<Number>("x")?.toDouble() ?: 0.0
                val y = call.argument<Number>("y")?.toDouble() ?: 0.0
                sessionManager.setLookAheadTarget(x, y)
                result.success(null)
            }
            "start" -> {
                sessionManager.startSession()
                result.success(null)
            }
            "stop" -> {
                sessionManager.stopSession()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sessionManager.setEventSink(events)
    }

    override fun onCancel(arguments: Any?) {
        sessionManager.setEventSink(null)
    }

    companion object {
        const val METHOD_CHANNEL_NAME = "wayfinder/spatial_tracker/methods"
        const val EVENT_CHANNEL_NAME = "wayfinder/spatial_tracker/events"
        const val AR_VIEW_TYPE = "wayfinder/ar_camera_view"
    }
}
