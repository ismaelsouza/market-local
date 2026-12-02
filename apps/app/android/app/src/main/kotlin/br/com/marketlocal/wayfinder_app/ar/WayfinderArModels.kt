package br.com.marketlocal.wayfinder_app.ar

import com.google.ar.core.ArCoreApk

enum class TagFamily(val nativeCode: Int, val wireName: String) {
    TAG_STANDARD_41H12(0, "tagStandard41h12"),
    TAG_36H11(1, "tag36h11"),
    ;

    companion object {
        fun fromWireName(name: String?): TagFamily =
            if (name == TAG_36H11.wireName) TAG_36H11 else TAG_STANDARD_41H12
    }
}

data class WayfinderAnchorPlacement(
    val id: String,
    val codigo: String,
    val tagId: Int,
    val family: TagFamily,
    val sizeMeters: Double,
    val x: Double,
    val y: Double,
    val rotationDeg: Int,
) {
    fun key(): String = anchorKey(family, tagId)

    companion object {
        fun anchorKey(family: TagFamily, tagId: Int): String = "${family.nativeCode}:$tagId"

        fun fromMap(raw: Map<*, *>): WayfinderAnchorPlacement? {
            val id = raw["id"] as? String ?: return null
            val tagId = (raw["tag_id"] as? Number)?.toInt() ?: return null
            val x = (raw["x"] as? Number)?.toDouble() ?: return null
            val y = (raw["y"] as? Number)?.toDouble() ?: return null
            val codigo = (raw["codigo"] as? String) ?: id
            val family = TagFamily.fromWireName(raw["family"] as? String)
            val sizeMeters = (raw["size_meters"] as? Number)?.toDouble()?.takeIf { it > 0.0 } ?: 0.14
            val rotationDeg = (raw["rotation_deg"] as? Number)?.toInt() ?: 0
            return WayfinderAnchorPlacement(
                id = id,
                codigo = codigo,
                tagId = tagId,
                family = family,
                sizeMeters = sizeMeters,
                x = x,
                y = y,
                rotationDeg = rotationDeg,
            )
        }
    }
}

data class NativeTagPoseResult(
    val tagId: Int,
    val status: Int,
    val consistentFrames: Int,
    val tCamTag: DoubleArray,
    val rCamTag: DoubleArray,
    val poseError: Double,
    val obliqueAngleDeg: Double,
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is NativeTagPoseResult) return false
        return tagId == other.tagId &&
            status == other.status &&
            consistentFrames == other.consistentFrames &&
            tCamTag.contentEquals(other.tCamTag) &&
            rCamTag.contentEquals(other.rCamTag) &&
            poseError == other.poseError &&
            obliqueAngleDeg == other.obliqueAngleDeg
    }

    override fun hashCode(): Int {
        var result = tagId
        result = 31 * result + status
        result = 31 * result + consistentFrames
        result = 31 * result + tCamTag.contentHashCode()
        result = 31 * result + rCamTag.contentHashCode()
        result = 31 * result + poseError.hashCode()
        result = 31 * result + obliqueAngleDeg.hashCode()
        return result
    }

    companion object {
        const val STATUS_ACCEPTED: Int = 0
    }
}

data class PlantaPose(
    val x: Double,
    val y: Double,
    val headingRad: Double,
)

data class CalibrationOffset(
    val dx: Double,
    val dy: Double,
    val yawRad: Double,
)

enum class ArTrackingState {
    TRACKING,
    PAUSED,
    STOPPED,
}

data class ArCameraSnapshot(
    val tx: Double,
    val ty: Double,
    val tz: Double,
    val fwdX: Double,
    val fwdZ: Double,
)

data class ArrowWorldTransform(
    val posX: Float,
    val posY: Float,
    val posZ: Float,
    val yawDegrees: Float,
)

object ArCoreAvailabilityMapper {
    fun isReady(availability: ArCoreApk.Availability): Boolean =
        availability == ArCoreApk.Availability.SUPPORTED_INSTALLED
}
