package br.com.marketlocal.wayfinder_app.ar

import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

object WayfinderPoseMath {
    private const val ARROW_FORWARD_METERS = 1.4
    private const val ARROW_DROP_METERS = 0.35
    private const val MIN_DIRECTION_NORM = 0.05

    /**
     * Converte pose 6DoF da tag (`tCamTag`, `rCamTag`) para pose `(x, y, headingRad)` na Planta.
     */
    fun plantaPoseFromTagObservation(
        anchor: WayfinderAnchorPlacement,
        poseResult: NativeTagPoseResult,
    ): PlantaPose {
        val r = poseResult.rCamTag
        val t = poseResult.tCamTag

        val tTagCamX = -(r[0] * t[0] + r[3] * t[1] + r[6] * t[2])
        val tTagCamZ = -(r[2] * t[0] + r[5] * t[1] + r[8] * t[2])

        val rotRad = anchor.rotationDeg.toDouble() * (PI / 180.0)
        val cosA = cos(rotRad)
        val sinA = sin(rotRad)

        val plantaX = anchor.x + tTagCamX * cosA - tTagCamZ * sinA
        val plantaY = anchor.y + tTagCamX * sinA + tTagCamZ * cosA

        val forwardTagX = r[2]
        val forwardTagZ = r[8]
        val worldDx = forwardTagX * cosA - forwardTagZ * sinA
        val worldDy = forwardTagX * sinA + forwardTagZ * cosA
        val heading = atan2(worldDy, worldDx)

        return PlantaPose(x = plantaX, y = plantaY, headingRad = heading)
    }

    fun calibrateOffset(
        plantaPose: PlantaPose,
        camera: ArCameraSnapshot,
    ): CalibrationOffset {
        val arYaw = atan2(camera.fwdZ, camera.fwdX)
        val yawOffset = plantaPose.headingRad - arYaw
        val cosY = cos(yawOffset)
        val sinY = sin(yawOffset)
        val dx = plantaPose.x - (camera.tx * cosY - camera.tz * sinY)
        val dy = plantaPose.y - (camera.tx * sinY + camera.tz * cosY)
        return CalibrationOffset(dx = dx, dy = dy, yawRad = yawOffset)
    }

    fun plantaPoseFromArCamera(
        camera: ArCameraSnapshot,
        offset: CalibrationOffset,
    ): PlantaPose {
        val cosY = cos(offset.yawRad)
        val sinY = sin(offset.yawRad)
        val px = offset.dx + camera.tx * cosY - camera.tz * sinY
        val py = offset.dy + camera.tx * sinY + camera.tz * cosY

        val worldDx = camera.fwdX * cosY - camera.fwdZ * sinY
        val worldDy = camera.fwdX * sinY + camera.fwdZ * cosY
        val heading = atan2(worldDy, worldDx)

        return PlantaPose(x = px, y = py, headingRad = heading)
    }

    fun arWorldPointFromPlanta(
        plantaX: Double,
        plantaY: Double,
        offset: CalibrationOffset,
    ): Pair<Float, Float> {
        val relX = plantaX - offset.dx
        val relY = plantaY - offset.dy
        val cosY = cos(-offset.yawRad)
        val sinY = sin(-offset.yawRad)
        val arX = relX * cosY - relY * sinY
        val arZ = relX * sinY + relY * cosY
        return Pair(arX.toFloat(), arZ.toFloat())
    }

    fun computeArrowTransform(
        camera: ArCameraSnapshot,
        targetArXZ: Pair<Float, Float>,
    ): ArrowWorldTransform? {
        val dirX = targetArXZ.first.toDouble() - camera.tx
        val dirZ = targetArXZ.second.toDouble() - camera.tz
        val len = hypot(dirX, dirZ)
        if (len <= MIN_DIRECTION_NORM) {
            return null
        }

        val fwdLen = hypot(camera.fwdX, camera.fwdZ)
        val normFwdX = if (fwdLen > 1e-6) camera.fwdX / fwdLen else 0.0
        val normFwdZ = if (fwdLen > 1e-6) camera.fwdZ / fwdLen else -1.0

        val posX = (camera.tx + normFwdX * ARROW_FORWARD_METERS).toFloat()
        val posY = (camera.ty - ARROW_DROP_METERS).toFloat()
        val posZ = (camera.tz + normFwdZ * ARROW_FORWARD_METERS).toFloat()

        // SceneView/Filament usa +Z para frente por padrao do modelo local da seta.
        val yawRad = atan2(dirX / len, dirZ / len)
        val yawDeg = (yawRad * 180.0 / PI).toFloat()
        return ArrowWorldTransform(
            posX = posX,
            posY = posY,
            posZ = posZ,
            yawDegrees = yawDeg,
        )
    }
}
