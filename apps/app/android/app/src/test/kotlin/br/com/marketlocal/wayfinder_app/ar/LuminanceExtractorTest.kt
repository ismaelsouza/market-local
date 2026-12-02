package br.com.marketlocal.wayfinder_app.ar

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer

private class FakeCameraPlaneSource(
    rawBytes: ByteArray,
    override val rowStride: Int,
    override val pixelStride: Int,
) : CameraPlaneSource {
    override val buffer: ByteBuffer = ByteBuffer.wrap(rawBytes)
}

private class FakeCameraImageSource(
    override val width: Int,
    override val height: Int,
    override val format: Int,
    private val planeProvider: () -> CameraPlaneSource,
) : CameraImageSource {
    var closeCount: Int = 0
        private set

    override fun yPlane(): CameraPlaneSource = planeProvider()

    override fun close() {
        closeCount++
    }
}

class LuminanceExtractorTest {
    @Test
    fun `extracts only Y plane with rowStride padding and guarantees close`() {
        // 4x2 Y plane with rowStride = 6 and pixelStride = 1
        val raw = byteArrayOf(
            10, 20, 30, 40, 99, 99,
            50, 60, 70, 80, 88, 88,
        )
        val image = FakeCameraImageSource(
            width = 4,
            height = 2,
            format = LuminanceExtractor.YUV_420_888,
            planeProvider = { FakeCameraPlaneSource(raw, rowStride = 6, pixelStride = 1) },
        )
        val intrinsics = CameraIntrinsicsData(fx = 500.0, fy = 510.0, cx = 2.0, cy = 1.0)

        val extracted = LuminanceExtractor.extractAndClose(
            source = image,
            intrinsics = intrinsics,
            rotationDegrees = 0,
        )

        assertEquals(1, image.closeCount)
        assertNotNull(extracted)
        assertEquals(4, extracted!!.width)
        assertEquals(2, extracted.height)
        assertEquals(4, extracted.stride)
        assertArrayEquals(byteArrayOf(10, 20, 30, 40, 50, 60, 70, 80), extracted.yPlane)
        assertEquals(intrinsics, extracted.intrinsics)
    }

    @Test
    fun `respects pixelStride greater than 1 and rotates 90 degrees with intrinsics adjustment`() {
        // 3x2 image with pixelStride = 2, rowStride = 6:
        // row 0: [1, _, 2, _, 3, _]
        // row 1: [4, _, 5, _, 6, _]
        // Rotated 90 deg clockwise -> width = 2, height = 3:
        // (0,0)=src(0,1)=4, (1,0)=src(0,0)=1
        // (0,1)=src(1,1)=5, (1,1)=src(1,0)=2
        // (0,2)=src(2,1)=6, (1,2)=src(2,0)=3
        val raw = byteArrayOf(
            1, -1, 2, -1, 3, -1,
            4, -1, 5, -1, 6, -1,
        )
        val image = FakeCameraImageSource(
            width = 3,
            height = 2,
            format = LuminanceExtractor.YUV_420_888,
            planeProvider = { FakeCameraPlaneSource(raw, rowStride = 6, pixelStride = 2) },
        )
        val intrinsics = CameraIntrinsicsData(fx = 600.0, fy = 610.0, cx = 1.2, cy = 0.7)

        val extracted = LuminanceExtractor.extractAndClose(
            source = image,
            intrinsics = intrinsics,
            rotationDegrees = 90,
        )

        assertEquals(1, image.closeCount)
        assertNotNull(extracted)
        assertEquals(2, extracted!!.width)
        assertEquals(3, extracted.height)
        assertArrayEquals(byteArrayOf(4, 1, 5, 2, 6, 3), extracted.yPlane)
        assertEquals(610.0, extracted.intrinsics.fx, 1e-6)
        assertEquals(600.0, extracted.intrinsics.fy, 1e-6)
        // Rotated 90 CW: cx' = (H - 1) - cy = 1.0 - 0.7 = 0.3, cy' = cx = 1.2
        assertEquals(0.3, extracted.intrinsics.cx, 1e-6)
        assertEquals(1.2, extracted.intrinsics.cy, 1e-6)
    }

    @Test
    fun `rotates 180 and 270 degrees consistently`() {
        val raw = byteArrayOf(1, 2, 3, 4, 5, 6) // 3x2
        val img180 = FakeCameraImageSource(3, 2, LuminanceExtractor.YUV_420_888) {
            FakeCameraPlaneSource(raw, rowStride = 3, pixelStride = 1)
        }
        val intrinsics = CameraIntrinsicsData(500.0, 520.0, 1.0, 0.5)
        val res180 = LuminanceExtractor.extractAndClose(img180, intrinsics, 180)
        assertEquals(1, img180.closeCount)
        assertArrayEquals(byteArrayOf(6, 5, 4, 3, 2, 1), res180!!.yPlane)
        assertEquals(3, res180.width)
        assertEquals(2, res180.height)
        assertEquals(1.0, res180.intrinsics.cx, 1e-6)
        assertEquals(0.5, res180.intrinsics.cy, 1e-6)

        val img270 = FakeCameraImageSource(3, 2, LuminanceExtractor.YUV_420_888) {
            FakeCameraPlaneSource(raw, rowStride = 3, pixelStride = 1)
        }
        val res270 = LuminanceExtractor.extractAndClose(img270, intrinsics, 270)
        assertEquals(1, img270.closeCount)
        assertEquals(2, res270!!.width)
        assertEquals(3, res270.height)
        // Rotated 270 CW (90 CCW): (0,0)=3, (1,0)=6, (0,1)=2, (1,1)=5, (0,2)=1, (1,2)=4
        assertArrayEquals(byteArrayOf(3, 6, 2, 5, 1, 4), res270.yPlane)
        assertEquals(0.5, res270.intrinsics.cx, 1e-6)
        assertEquals(1.0, res270.intrinsics.cy, 1e-6)
    }

    @Test
    fun `always closes image in finally on invalid format or runtime exception`() {
        val wrongFormat = FakeCameraImageSource(
            width = 4,
            height = 2,
            format = 256,
            planeProvider = { FakeCameraPlaneSource(ByteArray(8), rowStride = 4, pixelStride = 1) },
        )
        assertNull(
            LuminanceExtractor.extractAndClose(
                wrongFormat,
                CameraIntrinsicsData(100.0, 100.0, 2.0, 1.0),
                0,
            ),
        )
        assertEquals(1, wrongFormat.closeCount)

        val throwingImage = FakeCameraImageSource(
            width = 4,
            height = 2,
            format = LuminanceExtractor.YUV_420_888,
            planeProvider = { throw IllegalStateException("closed buffer") },
        )
        var threw = false
        try {
            LuminanceExtractor.extractAndClose(
                throwingImage,
                CameraIntrinsicsData(100.0, 100.0, 2.0, 1.0),
                0,
            )
        } catch (_: IllegalStateException) {
            threw = true
        }
        assertTrue(threw)
        assertEquals(1, throwingImage.closeCount)

        val truncatedImage = FakeCameraImageSource(
            width = 4,
            height = 2,
            format = LuminanceExtractor.YUV_420_888,
            planeProvider = { FakeCameraPlaneSource(ByteArray(5), rowStride = 4, pixelStride = 1) },
        )
        assertNull(
            LuminanceExtractor.extractAndClose(
                truncatedImage,
                CameraIntrinsicsData(100.0, 100.0, 2.0, 1.0),
                0,
            ),
        )
        assertEquals(1, truncatedImage.closeCount)
    }
}
