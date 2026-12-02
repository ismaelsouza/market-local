package br.com.marketlocal.wayfinder_app.ar

import android.content.Context
import android.view.View
import androidx.lifecycle.Lifecycle
import com.google.ar.core.Config
import dev.romainguy.kotlin.math.Float4
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import io.github.sceneview.ar.ARSceneView
import io.github.sceneview.math.Position
import io.github.sceneview.math.Rotation
import io.github.sceneview.math.Size
import io.github.sceneview.node.CubeNode
import io.github.sceneview.node.Node

class WayfinderSceneViewFactory(
    private val sessionManager: WayfinderArSessionManager,
    private val lifecycleProvider: () -> Lifecycle?,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return WayfinderArPlatformView(
            context = context,
            sessionManager = sessionManager,
            lifecycle = lifecycleProvider(),
        )
    }
}

/**
 * PlatformView nativa usando SceneView/Filament sobre ARCore para renderizar
 * a seta 3D `#D4FF00` (--signal-volt) sem plugins AR comunitarios.
 */
class WayfinderArPlatformView(
    context: Context,
    private val sessionManager: WayfinderArSessionManager,
    lifecycle: Lifecycle?,
) : PlatformView, WayfinderLookAheadObserver {

    private val arSceneView: ARSceneView
    private val arrowRoot: Node

    @Volatile
    private var disposed = false

    init {
        // Libera eventual sessao headless antes da ARSceneView assumir a camera.
        sessionManager.onPlatformViewAttaching()

        arSceneView = ARSceneView(
            context = context,
            sharedLifecycle = lifecycle,
        )
        arSceneView.planeRenderer.isEnabled = false
        arSceneView.configureSession { _, config ->
            config.focusMode = Config.FocusMode.AUTO
            config.updateMode = Config.UpdateMode.LATEST_CAMERA_IMAGE
            config.planeFindingMode = Config.PlaneFindingMode.DISABLED
            config.lightEstimationMode = Config.LightEstimationMode.DISABLED
        }

        arrowRoot = buildSignalVoltArrowNode(arSceneView)
        arrowRoot.isVisible = false
        arSceneView.addChildNode(arrowRoot)

        arSceneView.onSessionUpdated = { _, frame ->
            if (!disposed) {
                val rotationDegrees = sessionManager.resolveCurrentSensorToDisplayRotation()
                sessionManager.onArCoreFrame(frame, rotationDegrees)
            }
        }
        arSceneView.onSessionFailed = { _ ->
            if (!disposed) {
                sessionManager.reportSessionFailure()
            }
        }
        sessionManager.setLookAheadObserver(this)
    }

    override fun getView(): View = arSceneView

    override fun onLookAheadUpdated(transform: ArrowWorldTransform?) {
        arSceneView.post {
            if (disposed) return@post
            if (transform == null) {
                arrowRoot.isVisible = false
                return@post
            }
            arrowRoot.position = Position(transform.posX, transform.posY, transform.posZ)
            arrowRoot.rotation = Rotation(0f, transform.yawDegrees, 0f)
            arrowRoot.isVisible = true
        }
    }

    override fun dispose() {
        disposed = true
        sessionManager.setLookAheadObserver(null)
        arSceneView.onSessionUpdated = null
        arSceneView.onSessionFailed = null
        arSceneView.destroy()
        sessionManager.onPlatformViewDetached()
    }

    companion object {
        private fun buildSignalVoltArrowNode(sceneView: ARSceneView): Node {
            val engine = sceneView.engine
            val materials = sceneView.materialLoader
            val voltMat = materials.createColorInstance(
                color = Float4(212f / 255f, 1f, 0f, 1f),
                metallic = 0.0f,
                roughness = 0.45f,
                reflectance = 0.0f,
            )
            val outlineMat = materials.createColorInstance(
                color = Float4(17f / 255f, 19f / 255f, 21f / 255f, 1f),
                metallic = 0.0f,
                roughness = 0.85f,
                reflectance = 0.0f,
            )

            val root = Node(engine)
            val backing = CubeNode(
                engine = engine,
                size = Size(0.24f, 0.02f, 0.48f),
                materialInstance = outlineMat,
            ).apply {
                position = Position(0f, -0.015f, 0.04f)
            }
            val shaft = CubeNode(
                engine = engine,
                size = Size(0.10f, 0.03f, 0.32f),
                materialInstance = voltMat,
            ).apply {
                position = Position(0f, 0f, -0.08f)
            }
            val tip = CubeNode(
                engine = engine,
                size = Size(0.22f, 0.035f, 0.16f),
                materialInstance = voltMat,
            ).apply {
                position = Position(0f, 0f, 0.14f)
                rotation = Rotation(0f, 45f, 0f)
            }

            root.addChildNode(backing)
            root.addChildNode(shaft)
            root.addChildNode(tip)
            return root
        }
    }
}
