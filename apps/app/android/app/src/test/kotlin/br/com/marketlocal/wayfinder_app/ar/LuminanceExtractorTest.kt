package br.com.marketlocal.wayfinder_app.ar

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import java.nio.ByteBuffer

class LuminanceExtractorTest {
    @Test
    fun `extracts only Y plane with rowStride padding`() {
        val raw = byteArrayOf(
            10, 20, 30, 40, 99, 99,
            50, 60, 70, 80, 88, 88,
        )
        val intrinsics = CameraIntrinsicsData(fx = 500.0, fy = 510.0, cx = 2.0, cy = 1.0)

        val extracted = LuminanceExtractor.extractYPlane(
            buffer = ByteBuffer.wrap(raw),
            width = 4,
            height = 2,
            rowStride = 6,
            pixelStride = 1,
            intrinsics = intrinsics,
            rotationDegrees = 0,
        )

        assertNotNull(extracted)
        assertEquals(4, extracted!!.width)
        assertEquals(2, extracted.height)
        assertEquals(4, extracted.stride)
        assertArrayEquals(byteArrayOf(10, 20, 30, 40, 50, 60, 70, 80), extracted.yPlane)
        assertEquals(intrinsics, extracted.intrinsics)
    }

    @Test
    fun `respects pixelStride greater than 1 and rotates 90 degrees with intrinsics adjustment`() {
        val raw = byteArrayOf(
            1, -1, 2, -1, 3, -1,
            4, -1, 5, -1, 6, -1,
        )
        val intrinsics = CameraIntrinsicsData(fx = 600.0, fy = 610.0, cx = 1.2, cy = 0.7)

        val extracted = LuminanceExtractor.extractYPlane(
            buffer = ByteBuffer.wrap(raw),
            width = 3,
            height = 2,
            rowStride = 6,
            pixelStride = 2,
            intrinsics = intrinsics,
            rotationDegrees = 90,
        )

        assertNotNull(extracted)
        assertEquals(2, extracted!!.width)
        assertEquals(3, extracted.height)
        assertArrayEquals(byteArrayOf(4, 1, 5, 2, 6, 3), extracted.yPlane)
        assertEquals(610.0, extracted.intrinsics.fx, 1e-6)
        assertEquals(600.0, extracted.intrinsics.fy, 1e-6)
        assertEquals(0.3, extracted.intrinsics.cx, 1e-6)
        assertEquals(1.2, extracted.intrinsics.cy, 1e-6)
    }

    @Test
    fun `rotates 180 and 270 degrees consistently`() {
        val raw = byteArrayOf(1, 2, 3, 4, 5, 6)
        val intrinsics = CameraIntrinsicsData(500.0, 520.0, 1.0, 0.5)

        val res180 = LuminanceExtractor.extractYPlane(
            buffer = ByteBuffer.wrap(raw),
            width = 3,
            height = 2,
            rowStride = 3,
            pixelStride = 1,
            intrinsics = intrinsics,
            rotationDegrees = 180,
        )
        assertArrayEquals(byteArrayOf(6, 5, 4, 3, 2, 1), res180!!.yPlane)
        assertEquals(3, res180.width)
        assertEquals(2, res180.height)
        assertEquals(1.0, res180.intrinsics.cx, 1e-6)
        assertEquals(0.5, res180.intrinsics.cy, 1e-6)

        val res270 = LuminanceExtractor.extractYPlane(
            buffer = ByteBuffer.wrap(raw),
            width = 3,
            height = 2,
            rowStride = 3,
            pixelStride = 1,
            intrinsics = intrinsics,
            rotationDegrees = 270,
        )
        assertEquals(2, res270!!.width)
        assertEquals(3, res270.height)
        assertArrayEquals(byteArrayOf(3, 6, 2, 5, 1, 4), res270.yPlane)
        assertEquals(0.5, res270.intrinsics.cx, 1e-6)
        assertEquals(1.0, res270.intrinsics.cy, 1e-6)
    }

    @Test
    fun `rejects invalid dimensions, strides, and truncated buffers`() {
        val intr = CameraIntrinsicsData(100.0, 100.0, 2.0, 1.0)
        assertNull(LuminanceExtractor.extractYPlane(ByteBuffer.wrap(ByteArray(8)), 0, 2, 4, 1, intr, 0))
        assertNull(LuminanceExtractor.extractYPlane(ByteBuffer.wrap(ByteArray(8)), 4, 2, 3, 1, intr, 0))
        assertNull(LuminanceExtractor.extractYPlane(ByteBuffer.wrap(ByteArray(5)), 4, 2, 4, 1, intr, 0))
    }
}
