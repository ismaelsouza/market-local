package br.com.marketlocal.wayfinder_app.ar

import android.content.Context
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.os.Handler
import android.os.HandlerThread
import com.google.ar.core.Config
import com.google.ar.core.Frame
import com.google.ar.core.Session
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Executa sessao headless do ARCore com pbuffer EGL 1x1 e textura OES dedicada
 * antes do View 3D ser montado, permitindo calibração AprilTag ainda no modo 2D.
 */
class HeadlessArCoreRunner(
    private val appContext: Context,
) {
    private val stateLock = Any()

    private var handlerThread: HandlerThread? = null
    private var handler: Handler? = null
    private var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
    private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var cameraTextureId: Int = 0
    private var session: Session? = null

    @Volatile
    private var active = false

    fun start(
        sensorRotationProvider: () -> Int,
        displayRotationProvider: () -> Int,
        onFrame: (Frame, Int) -> Unit,
        onFailure: () -> Unit,
    ) {
        synchronized(stateLock) {
            if (active) return
            val thread = HandlerThread("wayfinder-arcore-headless").apply { start() }
            val looperHandler = Handler(thread.looper)
            handlerThread = thread
            handler = looperHandler
            active = true

            looperHandler.post {
                if (!active) return@post
                try {
                    initGlAndSession(displayRotationProvider())
                    scheduleTick(
                        thread = thread,
                        looperHandler = looperHandler,
                        sensorRotationProvider = sensorRotationProvider,
                        displayRotationProvider = displayRotationProvider,
                        onFrame = onFrame,
                        onFailure = onFailure,
                    )
                } catch (_: Throwable) {
                    failOnWorker(thread, onFailure)
                }
            }
        }
    }

    fun stopAndAwait() {
        val thread: HandlerThread?
        val looperHandler: Handler?
        synchronized(stateLock) {
            if (!active && handlerThread == null) return
            active = false
            thread = handlerThread
            looperHandler = handler
            handlerThread = null
            handler = null
        }

        if (thread == null || looperHandler == null) return
        if (Thread.currentThread() == thread) {
            tearDownOnWorker()
            thread.quitSafely()
            return
        }

        val done = CountDownLatch(1)
        val posted = looperHandler.post {
            try {
                tearDownOnWorker()
            } finally {
                done.countDown()
            }
        }
        if (posted) {
            done.await(SHUTDOWN_TIMEOUT_MS, TimeUnit.MILLISECONDS)
        }
        thread.quitSafely()
        try {
            thread.join(SHUTDOWN_TIMEOUT_MS)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
    }

    private fun scheduleTick(
        thread: HandlerThread,
        looperHandler: Handler,
        sensorRotationProvider: () -> Int,
        displayRotationProvider: () -> Int,
        onFrame: (Frame, Int) -> Unit,
        onFailure: () -> Unit,
    ) {
        val tickRunnable = object : Runnable {
            override fun run() {
                if (!active) return
                val activeSession = session ?: return
                try {
                    activeSession.setDisplayGeometry(displayRotationProvider(), 1, 1)
                    val frame = activeSession.update()
                    if (frame.timestamp != 0L) {
                        onFrame(frame, sensorRotationProvider())
                    }
                    if (active) {
                        looperHandler.postDelayed(this, FRAME_INTERVAL_MS)
                    }
                } catch (_: Throwable) {
                    failOnWorker(thread, onFailure)
                }
            }
        }
        looperHandler.post(tickRunnable)
    }

    private fun failOnWorker(thread: HandlerThread, onFailure: () -> Unit) {
        tearDownOnWorker()
        synchronized(stateLock) {
            if (handlerThread === thread) {
                active = false
                handlerThread = null
                handler = null
            }
        }
        thread.quitSafely()
        onFailure()
    }

    private fun initGlAndSession(displayRotation: Int) {
        val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        val version = IntArray(2)
        check(EGL14.eglInitialize(display, version, 0, version, 1)) {
            "Falha ao inicializar EGL14"
        }
        eglDisplay = display

        val configAttribs = intArrayOf(
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
            EGL14.EGL_RED_SIZE, 8,
            EGL14.EGL_GREEN_SIZE, 8,
            EGL14.EGL_BLUE_SIZE, 8,
            EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_NONE,
        )
        val configs = arrayOfNulls<EGLConfig>(1)
        val numConfigs = IntArray(1)
        check(EGL14.eglChooseConfig(display, configAttribs, 0, configs, 0, 1, numConfigs, 0) && numConfigs[0] > 0) {
            "Nenhuma configuracao EGL encontrada"
        }

        val ctxAttribs = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE)
        val context = EGL14.eglCreateContext(display, configs[0], EGL14.EGL_NO_CONTEXT, ctxAttribs, 0)
        check(context != null && context != EGL14.EGL_NO_CONTEXT) {
            "Falha ao criar EGLContext"
        }
        eglContext = context

        val pbufferAttribs = intArrayOf(
            EGL14.EGL_WIDTH, 1,
            EGL14.EGL_HEIGHT, 1,
            EGL14.EGL_NONE,
        )
        val surface = EGL14.eglCreatePbufferSurface(display, configs[0], pbufferAttribs, 0)
        check(surface != null && surface != EGL14.EGL_NO_SURFACE) {
            "Falha ao criar pbuffer EGL"
        }
        eglSurface = surface

        check(EGL14.eglMakeCurrent(display, surface, surface, context)) {
            "Falha ao ativar contexto EGL"
        }

        val texIds = IntArray(1)
        GLES20.glGenTextures(1, texIds, 0)
        cameraTextureId = texIds[0]
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, cameraTextureId)

        val arSession = Session(appContext)
        val config = arSession.config.apply {
            focusMode = Config.FocusMode.AUTO
            updateMode = Config.UpdateMode.LATEST_CAMERA_IMAGE
            planeFindingMode = Config.PlaneFindingMode.DISABLED
            lightEstimationMode = Config.LightEstimationMode.DISABLED
        }
        arSession.configure(config)
        arSession.setCameraTextureName(cameraTextureId)
        arSession.setDisplayGeometry(displayRotation, 1, 1)
        arSession.resume()
        session = arSession
    }

    private fun tearDownOnWorker() {
        try {
            session?.pause()
        } catch (_: Throwable) {
        }
        try {
            session?.close()
        } catch (_: Throwable) {
        }
        session = null

        if (cameraTextureId != 0) {
            try {
                GLES20.glDeleteTextures(1, intArrayOf(cameraTextureId), 0)
            } catch (_: Throwable) {
            }
            cameraTextureId = 0
        }

        if (eglDisplay != EGL14.EGL_NO_DISPLAY) {
            EGL14.eglMakeCurrent(
                eglDisplay,
                EGL14.EGL_NO_SURFACE,
                EGL14.EGL_NO_SURFACE,
                EGL14.EGL_NO_CONTEXT,
            )
            if (eglSurface != EGL14.EGL_NO_SURFACE) {
                EGL14.eglDestroySurface(eglDisplay, eglSurface)
                eglSurface = EGL14.EGL_NO_SURFACE
            }
            if (eglContext != EGL14.EGL_NO_CONTEXT) {
                EGL14.eglDestroyContext(eglDisplay, eglContext)
                eglContext = EGL14.EGL_NO_CONTEXT
            }
            EGL14.eglTerminate(eglDisplay)
            eglDisplay = EGL14.EGL_NO_DISPLAY
        }
    }

    companion object {
        private const val FRAME_INTERVAL_MS = 100L
        private const val SHUTDOWN_TIMEOUT_MS = 1500L
    }
}
