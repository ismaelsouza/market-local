package br.com.marketlocal.wayfinder_app.ar

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import kotlin.math.PI

private class StubDetectorBackend(
    private val scripted: Map<TagFamily, List<NativeTagPoseResult>> = emptyMap(),
    private val onDetectHook: (() -> Unit)? = null,
) : AprilTagDetectorBackend {
    var detectCalls = 0
    val detectedSizes = mutableListOf<Pair<TagFamily, Double>>()

    override fun detect(
        family: TagFamily,
        frame: ExtractedLuminanceFrame,
        tagSizeMeters: Double,
    ): List<NativeTagPoseResult> {
        detectCalls++
        detectedSizes.add(Pair(family, tagSizeMeters))
        onDetectHook?.invoke()
        return scripted[family].orEmpty()
    }

    override fun resetConsistency() = Unit

    override fun close() = Unit
}

class WayfinderArSessionControllerTest {
    private fun acceptedTag7(): NativeTagPoseResult = NativeTagPoseResult(
        tagId = 7,
        status = NativeTagPoseResult.STATUS_ACCEPTED,
        consistentFrames = 2,
        tCamTag = doubleArrayOf(0.0, 0.0, 1.5),
        rCamTag = doubleArrayOf(
            1.0, 0.0, 0.0,
            0.0, 1.0, 0.0,
            0.0, 0.0, 1.0,
        ),
    )

    private fun anchor7Map(): List<Map<String, Any>> = listOf(
        mapOf(
            "id" to "anc-7",
            "tag_id" to 7,
            "family" to "tagStandard41h12",
            "size_meters" to 0.14,
            "x" to 5.0,
            "y" to 3.0,
            "rotation_deg" to 0,
        ),
    )

    private fun testLuminanceFrame(): ExtractedLuminanceFrame = ExtractedLuminanceFrame(
        yPlane = ByteArray(8) { 120 },
        width = 4,
        height = 2,
        stride = 4,
        intrinsics = CameraIntrinsicsData(500.0, 500.0, 2.0, 1.0),
    )

    @Test
    fun `throttles detection between 5-10 Hz pre-calibration`() {
        val controller = WayfinderArSessionController(backend = StubDetectorBackend())
        controller.start()

        val t0 = 1_000_000_000L
        val slot0 = controller.tryAcquireDetectionSlot(t0)
        assertNotNull(slot0)
        assertNull(controller.tryAcquireDetectionSlot(t0 + 200_000_000L))

        controller.processLuminanceOnWorker(
            frame = testLuminanceFrame(),
            cameraSnapshot = ArCameraSnapshot(0.0, 0.0, 0.0, 0.0, -1.0),
            expectedEpoch = slot0,
        )

        assertNull(controller.tryAcquireDetectionSlot(t0 + 60_000_000L))
        assertNotNull(controller.tryAcquireDetectionSlot(t0 + 130_000_000L))
    }

    @Test
    fun `emits compliant anchor, pose and look-ahead arrow without pixel buffers`() {
        val backend = StubDetectorBackend(
            scripted = mapOf(TagFamily.TAG_STANDARD_41H12 to listOf(acceptedTag7())),
        )
        val emitted = mutableListOf<Map<String, Any>>()
        var latestArrow: ArrowWorldTransform? = null

        val controller = WayfinderArSessionController(backend = backend)
        controller.setEventEmitter { emitted.add(it) }
        controller.setLookAheadObserver { latestArrow = it }
        controller.configureAnchors(anchor7Map())
        controller.setLookAheadTarget(10.0, 3.0)
        controller.start()

        val t0 = 2_000_000_000L
        val slot0 = controller.tryAcquireDetectionSlot(t0)
        assertNotNull(slot0)
        controller.processLuminanceOnWorker(
            frame = testLuminanceFrame(),
            cameraSnapshot = ArCameraSnapshot(0.0, 1.3, 0.0, 1.0, 0.0),
            expectedEpoch = slot0,
        )
        assertEquals(1, emitted.size)

        val anchorEv = emitted.first()
        assertEquals("anchor", anchorEv["type"])
        assertEquals("anc-7", anchorEv["anchor_id"])
        assertEquals(2, anchorEv["consistent_frames"])
        assertTrue(anchorEv["x"] is Double)
        assertTrue(anchorEv["y"] is Double)
        assertTrue(anchorEv["heading_rad"] is Double)
        assertNoBinaryPayload(anchorEv)

        controller.onFrameTick(
            trackingState = ArTrackingState.TRACKING,
            cameraSnapshot = ArCameraSnapshot(0.5, 1.3, 0.0, 1.0, 0.0),
            timestampNs = t0 + 150_000_000L,
        )
        assertEquals(2, emitted.size)
        val poseEv = emitted[1]
        assertEquals("pose", poseEv["type"])
        assertTrue(poseEv["x"] is Double)
        assertTrue(poseEv["y"] is Double)
        assertTrue(poseEv["heading_rad"] is Double)
        assertTrue((poseEv["dt_seconds"] as Double) >= 0.05)
        assertNoBinaryPayload(poseEv)
        assertNotNull(latestArrow)
        assertEquals(-0.35f, latestArrow!!.posY - 1.3f, 1e-4f)

        assertNull(controller.tryAcquireDetectionSlot(t0 + 250_000_000L))
        val slotPost = controller.tryAcquireDetectionSlot(t0 + 550_000_000L)
        assertNotNull(slotPost)
        controller.processLuminanceOnWorker(
            frame = testLuminanceFrame(),
            cameraSnapshot = ArCameraSnapshot(0.5, 1.3, 0.0, 1.0, 0.0),
            expectedEpoch = slotPost,
        )

        controller.onPlatformViewReattached()
        assertNull(latestArrow)
        assertNotNull(controller.tryAcquireDetectionSlot(t0 + 680_000_000L))
    }

    @Test
    fun `groups detection by exact physical tag size per anchor`() {
        val backend = StubDetectorBackend()
        val controller = WayfinderArSessionController(backend = backend)
        controller.configureAnchors(
            listOf(
                mapOf(
                    "id" to "anc-small",
                    "tag_id" to 1,
                    "family" to "tagStandard41h12",
                    "size_meters" to 0.14,
                    "x" to 1.0,
                    "y" to 1.0,
                ),
                mapOf(
                    "id" to "anc-large",
                    "tag_id" to 2,
                    "family" to "tagStandard41h12",
                    "size_meters" to 0.25,
                    "x" to 8.0,
                    "y" to 1.0,
                ),
            ),
        )
        controller.start()
        controller.processLuminanceOnWorker(
            frame = testLuminanceFrame(),
            cameraSnapshot = ArCameraSnapshot(0.0, 0.0, 0.0, 0.0, -1.0),
        )

        assertTrue(backend.detectedSizes.contains(Pair(TagFamily.TAG_STANDARD_41H12, 0.14)))
        assertTrue(backend.detectedSizes.contains(Pair(TagFamily.TAG_STANDARD_41H12, 0.25)))
    }

    @Test
    fun `emits vio degraded then lost at 3 seconds, suppresses pose while paused, and throttles repeated vio`() {
        val backend = StubDetectorBackend(
            scripted = mapOf(TagFamily.TAG_STANDARD_41H12 to listOf(acceptedTag7())),
        )
        val controller = WayfinderArSessionController(backend = backend)
        val emitted = mutableListOf<Map<String, Any>>()
        controller.setEventEmitter { emitted.add(it) }
        controller.configureAnchors(anchor7Map())
        controller.start()

        val base = 10_000_000_000L
        val cam = ArCameraSnapshot(0.0, 0.0, 0.0, 0.0, -1.0)
        controller.processLuminanceOnWorker(
            frame = testLuminanceFrame(),
            cameraSnapshot = cam,
        )
        emitted.clear()

        controller.onFrameTick(ArTrackingState.PAUSED, cam, base)
        controller.onFrameTick(ArTrackingState.PAUSED, cam, base + 100_000_000L)
        assertEquals(1, emitted.size)
        assertEquals("vio", emitted.single()["type"])
        assertEquals("degraded", emitted.single()["quality"])

        controller.onFrameTick(ArTrackingState.PAUSED, cam, base + 1_500_000_000L)
        assertEquals("degraded", emitted.last()["quality"])
        assertEquals(1.5, emitted.last()["degraded_seconds"] as Double, 1e-3)

        controller.onFrameTick(ArTrackingState.PAUSED, cam, base + 3_000_000_000L)
        val lostEv = emitted.last()
        assertEquals("vio", lostEv["type"])
        assertEquals("lost", lostEv["quality"])
        assertEquals(3.0, lostEv["degraded_seconds"] as Double, 1e-6)
        assertFalse(emitted.any { it["type"] == "pose" })

        controller.onFrameTick(ArTrackingState.TRACKING, cam, base + 4_000_000_000L)
        val vioEvents = emitted.filter { it["type"] == "vio" }
        assertEquals("good", vioEvents.last()["quality"])
        assertEquals(0.0, vioEvents.last()["degraded_seconds"] as Double, 1e-6)
        assertTrue(emitted.any { it["type"] == "pose" })
    }

    @Test
    fun `discards stale in-flight detection and resets VIO grace window on PlatformView reattach`() {
        lateinit var controller: WayfinderArSessionController
        var triggerReattachDuringDetect = true
        val backend = StubDetectorBackend(
            scripted = mapOf(TagFamily.TAG_STANDARD_41H12 to listOf(acceptedTag7())),
            onDetectHook = {
                if (triggerReattachDuringDetect) {
                    triggerReattachDuringDetect = false
                    controller.onPlatformViewReattached()
                }
            },
        )
        controller = WayfinderArSessionController(backend = backend)
        val emitted = mutableListOf<Map<String, Any>>()
        controller.setEventEmitter { emitted.add(it) }
        controller.configureAnchors(anchor7Map())
        controller.start()

        val cam = ArCameraSnapshot(0.0, 0.0, 0.0, 0.0, -1.0)
        controller.onFrameTick(ArTrackingState.PAUSED, cam, 1_000_000_000L)
        controller.onFrameTick(ArTrackingState.PAUSED, cam, 4_500_000_000L)
        assertEquals("lost", emitted.last()["quality"])
        emitted.clear()

        controller.processLuminanceOnWorker(
            frame = testLuminanceFrame(),
            cameraSnapshot = cam,
        )
        assertFalse(emitted.any { it["type"] == "anchor" })

        controller.onFrameTick(ArTrackingState.PAUSED, cam, 4_600_000_000L)
        assertEquals("vio", emitted.last()["type"])
        assertEquals("degraded", emitted.last()["quality"])
        assertEquals(0.0, emitted.last()["degraded_seconds"] as Double, 1e-6)
    }

    @Test
    fun `drops queued pre-reattach slot cleanly without clearing newer epoch slot`() {
        val backend = StubDetectorBackend(
            scripted = mapOf(TagFamily.TAG_STANDARD_41H12 to listOf(acceptedTag7())),
        )
        val controller = WayfinderArSessionController(backend = backend)
        val emitted = mutableListOf<Map<String, Any>>()
        controller.setEventEmitter { emitted.add(it) }
        controller.configureAnchors(anchor7Map())
        controller.start()

        val staleEpoch = controller.tryAcquireDetectionSlot(1_000_000_000L)
        assertNotNull(staleEpoch)

        controller.onPlatformViewReattached()
        val freshEpoch = controller.tryAcquireDetectionSlot(1_050_000_000L)
        assertNotNull(freshEpoch)
        assertTrue(freshEpoch != staleEpoch)

        controller.processLuminanceOnWorker(
            frame = testLuminanceFrame(),
            cameraSnapshot = ArCameraSnapshot(0.0, 0.0, 0.0, 0.0, -1.0),
            expectedEpoch = staleEpoch,
        )
        assertEquals(0, backend.detectCalls)
        assertTrue(emitted.isEmpty())

        assertNull(controller.tryAcquireDetectionSlot(1_300_000_000L))
    }

    @Test
    fun `pose math aligns planta and ARCore coordinates consistently`() {
        val offset = CalibrationOffset(dx = 4.0, dy = 2.0, yawRad = PI / 2.0)
        val arPt = WayfinderPoseMath.arWorldPointFromPlanta(4.0, 5.0, offset)
        assertEquals(3.0f, arPt.first, 1e-4f)
        assertEquals(0.0f, arPt.second, 1e-4f)

        val cam = ArCameraSnapshot(tx = 3.0, ty = 1.2, tz = 0.0, fwdX = 1.0, fwdZ = 0.0)
        val planta = WayfinderPoseMath.plantaPoseFromArCamera(cam, offset)
        assertEquals(4.0, planta.x, 1e-4)
        assertEquals(5.0, planta.y, 1e-4)
        assertEquals(PI / 2.0, planta.headingRad, 1e-4)

        val arrow = WayfinderPoseMath.computeArrowTransform(cam, Pair(5.0f, 0.0f))
        assertNull(WayfinderPoseMath.computeArrowTransform(cam, arPt))
        assertNull(WayfinderPoseMath.computeArrowTransform(cam, Pair(3.01f, 0.01f)))
        assertNotNull(arrow)
        assertEquals(4.4f, arrow!!.posX, 1e-4f)
        assertEquals(0.85f, arrow.posY, 1e-4f)
        assertEquals(90.0f, arrow.yawDegrees, 1e-3f)
    }

    private fun assertNoBinaryPayload(event: Map<String, Any>) {
        for (value in event.values) {
            assertFalse(value is ByteArray)
            assertFalse(value is ByteBuffer)
        }
    }
}
