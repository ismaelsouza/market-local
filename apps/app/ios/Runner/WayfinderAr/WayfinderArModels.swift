import Foundation
import simd

struct WayfinderAnchorPlacement {
    let id: String
    let codigo: String
    let tagId: Int32
    let family: wf_tag_family_t
    let sizeMeters: Double
    let x: Double
    let y: Double
    let rotationDeg: Int

    init?(dictionary: [String: Any]) {
        guard
            let id = dictionary["id"] as? String,
            let tagIdNum = dictionary["tag_id"] as? NSNumber,
            let xNum = dictionary["x"] as? NSNumber,
            let yNum = dictionary["y"] as? NSNumber
        else {
            return nil
        }
        self.id = id
        self.codigo = (dictionary["codigo"] as? String) ?? id
        self.tagId = tagIdNum.int32Value
        let famStr = (dictionary["family"] as? String) ?? "tagStandard41h12"
        self.family = famStr == "tag36h11" ? WF_FAMILY_TAG_36H11 : WF_FAMILY_TAG_STANDARD_41H12
        self.sizeMeters = (dictionary["size_meters"] as? NSNumber)?.doubleValue ?? 0.14
        self.x = xNum.doubleValue
        self.y = yNum.doubleValue
        self.rotationDeg = (dictionary["rotation_deg"] as? NSNumber)?.intValue ?? 0
    }
}

enum WayfinderPoseMath {
    /// Converte pose 6DoF da tag (`t_cam_tag`, `r_cam_tag` em frame optico da camera) para pose `(x, y, headingRad)` na Planta.
    static func plantaPoseFromTagObservation(
        anchor: WayfinderAnchorPlacement,
        poseResult: wf_tag_pose_result_t
    ) -> (x: Double, y: Double, headingRad: Double) {
        // R_tag_cam = R_cam_tag^T, t_tag_cam = -R_tag_cam * t_cam_tag
        let r = poseResult.r_cam_tag
        let t = poseResult.t_cam_tag

        let tTagCamX = -(r.0 * t.0 + r.3 * t.1 + r.6 * t.2)
        let tTagCamZ = -(r.2 * t.0 + r.5 * t.1 + r.8 * t.2)

        // Rotaciona deslocamento da tag para o plano metrico da Planta.
        let rotRad = Double(anchor.rotationDeg) * (.pi / 180.0)
        let cosA = cos(rotRad)
        let sinA = sin(rotRad)

        let localRight = tTagCamX
        let localOut = tTagCamZ

        let plantaX = anchor.x + localRight * cosA - localOut * sinA
        let plantaY = anchor.y + localRight * sinA + localOut * cosA

        // Direcao de visada da camera (+Z optico no frame da tag corresponde a terceira coluna da R_tag_cam = r[2], r[5], r[8]).
        let forwardTagX = r.2
        let forwardTagZ = r.8
        let worldDx = forwardTagX * cosA - forwardTagZ * sinA
        let worldDy = forwardTagX * sinA + forwardTagZ * cosA
        let heading = atan2(worldDy, worldDx)

        return (plantaX, plantaY, heading)
    }

    /// Extrai `(x, y, headingRad)` na Planta a partir da matriz `ARCamera.transform` e do deslocamento calibrado.
    static func plantaPoseFromArTransform(
        cameraTransform: simd_float4x4,
        plantaOriginFromArOrigin: (dx: Double, dy: Double, yawRad: Double)
    ) -> (x: Double, y: Double, headingRad: Double) {
        let arX = Double(cameraTransform.columns.3.x)
        let arZ = Double(cameraTransform.columns.3.z)

        let cosY = cos(plantaOriginFromArOrigin.yawRad)
        let sinY = sin(plantaOriginFromArOrigin.yawRad)
        let px = plantaOriginFromArOrigin.dx + arX * cosY - arZ * sinY
        let py = plantaOriginFromArOrigin.dy + arX * sinY + arZ * cosY

        // Em ARKit, eixo para frente da camera e `-columns.2`.
        let fwdX = -Double(cameraTransform.columns.2.x)
        let fwdZ = -Double(cameraTransform.columns.2.z)
        let worldDx = fwdX * cosY - fwdZ * sinY
        let worldDy = fwdX * sinY + fwdZ * cosY
        let heading = atan2(worldDy, worldDx)

        return (px, py, heading)
    }

    /// Converte ponto alvo `(x, y)` da Planta de volta para coordenadas do plano horizontal ARWorld `(x, z)`.
    static func arWorldPointFromPlanta(
        plantaX: Double,
        plantaY: Double,
        plantaOriginFromArOrigin: (dx: Double, dy: Double, yawRad: Double)
    ) -> SIMD2<Float> {
        let relX = plantaX - plantaOriginFromArOrigin.dx
        let relY = plantaY - plantaOriginFromArOrigin.dy
        let cosY = cos(-plantaOriginFromArOrigin.yawRad)
        let sinY = sin(-plantaOriginFromArOrigin.yawRad)
        let arX = relX * cosY - relY * sinY
        let arZ = relX * sinY + relY * cosY
        return SIMD2<Float>(Float(arX), Float(arZ))
    }
}
