package br.com.marketlocal.wayfinder_app.ar

import android.graphics.ImageFormat
import android.media.Image
import java.nio.ByteBuffer

data class CameraIntrinsicsData(
    val fx: Double,
    val fy: Double,
    val cx: Double,
    val cy: Double,
)

data class ExtractedLuminanceFrame(
    val yPlane: ByteArray,
    val width: Int,
    val height: Int,
    val stride: Int,
    val intrinsics: CameraIntrinsicsData,
)

interface CameraPlaneSource {
    val buffer: ByteBuffer
    val rowStride: Int
    val pixelStride: Int
}

interface CameraImageSource : AutoCloseable {
    val width: Int
    val height: Int
    val format: Int
    fun yPlane(): CameraPlaneSource
}

class AndroidCameraImageSource(
    private val image: Image,
) : CameraImageSource {
    override val width: Int get() = image.width
    override val height: Int get() = image.height
    override val format: Int get() = image.format

    override fun yPlane(): CameraPlaneSource {
        val plane = image.planes[0]
        return object : CameraPlaneSource {
            override val buffer: ByteBuffer = plane.buffer
            override val rowStride: Int = plane.rowStride
            override val pixelStride: Int = plane.pixelStride
        }
    }

    override fun close() {
        image.close()
    }
}

/**
 * Extrai somente o plano de luminancia Y de frames YUV_420_888, aplica rotacao do sensor
 * com ajuste dos parametros intrinsecos e fecha a Image em bloco finally obrigatorio.
 */
object LuminanceExtractor {
    const val YUV_420_888: Int = ImageFormat.YUV_420_888

    fun extractAndClose(
        source: CameraImageSource,
        intrinsics: CameraIntrinsicsData,
        rotationDegrees: Int,
    ): ExtractedLuminanceFrame? {
        try {
            if (source.format != YUV_420_888 || source.width <= 0 || source.height <= 0) {
                return null
            }

            val srcW = source.width
            val srcH = source.height
            val plane = source.yPlane()
            val buf = plane.buffer.duplicate()
            buf.clear()

            val rowStride = plane.rowStride
            val pixelStride = plane.pixelStride
            if (rowStride < srcW * pixelStride || pixelStride <= 0) {
                return null
            }

            val requiredBytes =
                (srcH - 1).toLong() * rowStride + (srcW - 1).toLong() * pixelStride + 1L
            if (buf.remaining().toLong() < requiredBytes) {
                return null
            }

            val compactY = copyCompactYPlane(buf, srcW, srcH, rowStride, pixelStride)
            return rotateLuminanceAndIntrinsics(compactY, srcW, srcH, intrinsics, rotationDegrees)
        } finally {
            source.close()
        }
    }

    private fun copyCompactYPlane(
        buf: ByteBuffer,
        width: Int,
        height: Int,
        rowStride: Int,
        pixelStride: Int,
    ): ByteArray {
        val out = ByteArray(width * height)
        if (pixelStride == 1 && rowStride == width) {
            buf.get(out, 0, out.size)
            return out
        }

        if (pixelStride == 1) {
            for (y in 0 until height) {
                buf.position(y * rowStride)
                buf.get(out, y * width, width)
            }
            return out
        }

        for (y in 0 until height) {
            val rowBase = y * rowStride
            val outBase = y * width
            for (x in 0 until width) {
                out[outBase + x] = buf.get(rowBase + x * pixelStride)
            }
        }
        return out
    }

    private fun rotateLuminanceAndIntrinsics(
        src: ByteArray,
        w: Int,
        h: Int,
        intrinsics: CameraIntrinsicsData,
        rotationDegrees: Int,
    ): ExtractedLuminanceFrame {
        val normalized = ((rotationDegrees % 360) + 360) % 360
        return when (normalized) {
            90 -> {
                val out = ByteArray(w * h)
                val outW = h
                for (y in 0 until h) {
                    val outX = (h - 1) - y
                    for (x in 0 until w) {
                        out[x * outW + outX] = src[y * w + x]
                    }
                }
                ExtractedLuminanceFrame(
                    yPlane = out,
                    width = h,
                    height = w,
                    stride = h,
                    intrinsics = CameraIntrinsicsData(
                        fx = intrinsics.fy,
                        fy = intrinsics.fx,
                        cx = (h - 1).toDouble() - intrinsics.cy,
                        cy = intrinsics.cx,
                    ),
                )
            }

            180 -> {
                val out = ByteArray(w * h)
                for (y in 0 until h) {
                    val outY = (h - 1) - y
                    for (x in 0 until w) {
                        val outX = (w - 1) - x
                        out[outY * w + outX] = src[y * w + x]
                    }
                }
                ExtractedLuminanceFrame(
                    yPlane = out,
                    width = w,
                    height = h,
                    stride = w,
                    intrinsics = CameraIntrinsicsData(
                        fx = intrinsics.fx,
                        fy = intrinsics.fy,
                        cx = (w - 1).toDouble() - intrinsics.cx,
                        cy = (h - 1).toDouble() - intrinsics.cy,
                    ),
                )
            }

            270 -> {
                val out = ByteArray(w * h)
                val outW = h
                for (y in 0 until h) {
                    val rowOffset = y * w
                    for (x in 0 until w) {
                        val outY = (w - 1) - x
                        out[outY * outW + y] = src[rowOffset + x]
                    }
                }
                ExtractedLuminanceFrame(
                    yPlane = out,
                    width = h,
                    height = w,
                    stride = h,
                    intrinsics = CameraIntrinsicsData(
                        fx = intrinsics.fy,
                        fy = intrinsics.fx,
                        cx = intrinsics.cy,
                        cy = (w - 1).toDouble() - intrinsics.cx,
                    ),
                )
            }

            else -> ExtractedLuminanceFrame(
                yPlane = src,
                width = w,
                height = h,
                stride = w,
                intrinsics = intrinsics,
            )
        }
    }
}
