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

/**
 * Extrai somente o plano de luminancia Y de frames YUV_420_888 em passagem unica
 * (compactacao + rotacao do sensor) e fecha a Image imediatamente.
 */
object LuminanceExtractor {
    const val YUV_420_888: Int = ImageFormat.YUV_420_888

    fun extractAndClose(
        image: Image,
        intrinsics: CameraIntrinsicsData,
        rotationDegrees: Int,
    ): ExtractedLuminanceFrame? = image.use { img ->
        if (img.format != YUV_420_888 || img.width <= 0 || img.height <= 0) {
            return null
        }
        val plane = img.planes[0]
        extractYPlane(
            buffer = plane.buffer,
            width = img.width,
            height = img.height,
            rowStride = plane.rowStride,
            pixelStride = plane.pixelStride,
            intrinsics = intrinsics,
            rotationDegrees = rotationDegrees,
        )
    }

    fun extractYPlane(
        buffer: ByteBuffer,
        width: Int,
        height: Int,
        rowStride: Int,
        pixelStride: Int,
        intrinsics: CameraIntrinsicsData,
        rotationDegrees: Int,
    ): ExtractedLuminanceFrame? {
        if (width <= 0 || height <= 0 || pixelStride <= 0 || rowStride < width * pixelStride) {
            return null
        }

        val buf = buffer.duplicate()
        buf.clear()
        val requiredBytes =
            (height - 1).toLong() * rowStride + (width - 1).toLong() * pixelStride + 1L
        if (buf.remaining().toLong() < requiredBytes) {
            return null
        }

        val out = ByteArray(width * height)
        val normalized = ((rotationDegrees % 360) + 360) % 360

        when (normalized) {
            90 -> {
                val outW = height
                for (y in 0 until height) {
                    val rowBase = y * rowStride
                    val outX = (height - 1) - y
                    for (x in 0 until width) {
                        out[x * outW + outX] = buf.get(rowBase + x * pixelStride)
                    }
                }
                return ExtractedLuminanceFrame(
                    yPlane = out,
                    width = height,
                    height = width,
                    stride = height,
                    intrinsics = CameraIntrinsicsData(
                        fx = intrinsics.fy,
                        fy = intrinsics.fx,
                        cx = (height - 1).toDouble() - intrinsics.cy,
                        cy = intrinsics.cx,
                    ),
                )
            }

            180 -> {
                for (y in 0 until height) {
                    val rowBase = y * rowStride
                    val outY = (height - 1) - y
                    for (x in 0 until width) {
                        val outX = (width - 1) - x
                        out[outY * width + outX] = buf.get(rowBase + x * pixelStride)
                    }
                }
                return ExtractedLuminanceFrame(
                    yPlane = out,
                    width = width,
                    height = height,
                    stride = width,
                    intrinsics = CameraIntrinsicsData(
                        fx = intrinsics.fx,
                        fy = intrinsics.fy,
                        cx = (width - 1).toDouble() - intrinsics.cx,
                        cy = (height - 1).toDouble() - intrinsics.cy,
                    ),
                )
            }

            270 -> {
                val outW = height
                for (y in 0 until height) {
                    val rowBase = y * rowStride
                    for (x in 0 until width) {
                        val outY = (width - 1) - x
                        out[outY * outW + y] = buf.get(rowBase + x * pixelStride)
                    }
                }
                return ExtractedLuminanceFrame(
                    yPlane = out,
                    width = height,
                    height = width,
                    stride = height,
                    intrinsics = CameraIntrinsicsData(
                        fx = intrinsics.fy,
                        fy = intrinsics.fx,
                        cx = intrinsics.cy,
                        cy = (width - 1).toDouble() - intrinsics.cx,
                    ),
                )
            }

            else -> {
                if (pixelStride == 1 && rowStride == width) {
                    buf.get(out, 0, out.size)
                } else if (pixelStride == 1) {
                    for (y in 0 until height) {
                        buf.position(y * rowStride)
                        buf.get(out, y * width, width)
                    }
                } else {
                    for (y in 0 until height) {
                        val rowBase = y * rowStride
                        val outBase = y * width
                        for (x in 0 until width) {
                            out[outBase + x] = buf.get(rowBase + x * pixelStride)
                        }
                    }
                }
                return ExtractedLuminanceFrame(
                    yPlane = out,
                    width = width,
                    height = height,
                    stride = width,
                    intrinsics = intrinsics,
                )
            }
        }
    }
}
