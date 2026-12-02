package br.com.marketlocal.wayfinder_app.ar

interface AprilTagDetectorBackend : AutoCloseable {
    fun detect(
        family: TagFamily,
        frame: ExtractedLuminanceFrame,
        tagSizeMeters: Double,
    ): List<NativeTagPoseResult>

    fun resetConsistency()
}

class WayfinderAprilTagBridge(
    minConsistentFrames: Int = 2,
) : AprilTagDetectorBackend {
    private val nativeLock = Any()
    private var ctx41h12: Long = 0L
    private var ctx36h11: Long = 0L

    init {
        if (nativeLibraryLoaded) {
            ctx41h12 = nativeCreate(TagFamily.TAG_STANDARD_41H12.nativeCode, minConsistentFrames)
            ctx36h11 = nativeCreate(TagFamily.TAG_36H11.nativeCode, minConsistentFrames)
        }
    }

    override fun detect(
        family: TagFamily,
        frame: ExtractedLuminanceFrame,
        tagSizeMeters: Double,
    ): List<NativeTagPoseResult> {
        if (tagSizeMeters <= 0.0) {
            return emptyList()
        }

        val raw = synchronized(nativeLock) {
            val handle = when (family) {
                TagFamily.TAG_STANDARD_41H12 -> ctx41h12
                TagFamily.TAG_36H11 -> ctx36h11
            }
            if (handle == 0L) {
                return emptyList()
            }
            nativeDetectYPlane(
                handle = handle,
                yPlane = frame.yPlane,
                width = frame.width,
                height = frame.height,
                stride = frame.stride,
                tagSizeMeters = tagSizeMeters,
                fx = frame.intrinsics.fx,
                fy = frame.intrinsics.fy,
                cx = frame.intrinsics.cx,
                cy = frame.intrinsics.cy,
                maxResults = MAX_RESULTS,
            )
        }
        if (raw.isEmpty() || raw.size % RESULT_STRIDE != 0) {
            return emptyList()
        }

        val count = raw.size / RESULT_STRIDE
        return buildList(count) {
            for (i in 0 until count) {
                val base = i * RESULT_STRIDE
                add(
                    NativeTagPoseResult(
                        tagId = raw[base].toInt(),
                        status = raw[base + 1].toInt(),
                        consistentFrames = raw[base + 2].toInt(),
                        tCamTag = doubleArrayOf(raw[base + 3], raw[base + 4], raw[base + 5]),
                        rCamTag = DoubleArray(9) { k -> raw[base + 6 + k] },
                        poseError = raw[base + 15],
                        obliqueAngleDeg = raw[base + 16],
                    ),
                )
            }
        }
    }

    override fun resetConsistency() {
        synchronized(nativeLock) {
            if (ctx41h12 != 0L) nativeResetConsistency(ctx41h12)
            if (ctx36h11 != 0L) nativeResetConsistency(ctx36h11)
        }
    }

    override fun close() {
        synchronized(nativeLock) {
            if (ctx41h12 != 0L) {
                nativeDestroy(ctx41h12)
                ctx41h12 = 0L
            }
            if (ctx36h11 != 0L) {
                nativeDestroy(ctx36h11)
                ctx36h11 = 0L
            }
        }
    }

    private external fun nativeCreate(familyCode: Int, minConsistentFrames: Int): Long
    private external fun nativeDestroy(handle: Long)
    private external fun nativeResetConsistency(handle: Long)
    private external fun nativeDetectYPlane(
        handle: Long,
        yPlane: ByteArray,
        width: Int,
        height: Int,
        stride: Int,
        tagSizeMeters: Double,
        fx: Double,
        fy: Double,
        cx: Double,
        cy: Double,
        maxResults: Int,
    ): DoubleArray

    companion object {
        private const val RESULT_STRIDE = 17
        private const val MAX_RESULTS = 8

        private val nativeLibraryLoaded: Boolean = try {
            System.loadLibrary("wayfinder_apriltag_jni")
            true
        } catch (_: UnsatisfiedLinkError) {
            false
        }
    }
}
