package br.com.marketlocal.wayfinder_app

import android.Manifest
import android.os.Bundle
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import br.com.marketlocal.wayfinder_app.ar.WayfinderArPlugin
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
    private var arPlugin: WayfinderArPlugin? = null
    private val pendingCameraCallbacks = mutableListOf<(Boolean) -> Unit>()
    private var permissionRequestInFlight = false
    private lateinit var cameraPermissionLauncher: ActivityResultLauncher<String>

    override fun onCreate(savedInstanceState: Bundle?) {
        cameraPermissionLauncher = registerForActivityResult(
            ActivityResultContracts.RequestPermission(),
        ) { granted ->
            val callbacks = pendingCameraCallbacks.toList()
            pendingCameraCallbacks.clear()
            permissionRequestInFlight = false
            for (callback in callbacks) {
                callback(granted)
            }
        }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        arPlugin?.detach()
        arPlugin = WayfinderArPlugin(
            context = this,
            lifecycleProvider = { lifecycle },
            cameraPermissionRequester = ::requestCameraPermission,
        ).also { plugin ->
            plugin.attach(flutterEngine)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        arPlugin?.detach()
        arPlugin = null
        pendingCameraCallbacks.clear()
        permissionRequestInFlight = false
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun requestCameraPermission(callback: (Boolean) -> Unit) {
        runOnUiThread {
            if (!::cameraPermissionLauncher.isInitialized || isFinishing || isDestroyed) {
                callback(false)
                return@runOnUiThread
            }
            pendingCameraCallbacks.add(callback)
            if (!permissionRequestInFlight) {
                permissionRequestInFlight = true
                cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
            }
        }
    }
}
