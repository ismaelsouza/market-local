#ifndef WAYFINDER_APRILTAG_H
#define WAYFINDER_APRILTAG_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum wf_tag_family {
  WF_FAMILY_TAG_STANDARD_41H12 = 0,
  WF_FAMILY_TAG_36H11 = 1
} wf_tag_family_t;

typedef enum wf_detection_status {
  WF_STATUS_ACCEPTED = 0,
  WF_STATUS_PENDING_CONSISTENCY = 1,
  WF_STATUS_REJECTED_OBLIQUE = 2,
  WF_STATUS_REJECTED_INVALID = 3
} wf_detection_status_t;

typedef struct wf_camera_intrinsics {
  double fx;
  double fy;
  double cx;
  double cy;
} wf_camera_intrinsics_t;

typedef struct wf_detector_config {
  wf_tag_family_t family;
  int min_consistent_frames;
  double max_oblique_angle_deg;
  double max_consistency_translation_m;
  double max_consistency_rotation_deg;
  float quad_decimate;
  int nthreads;
} wf_detector_config_t;

typedef struct wf_tag_pose_result {
  int32_t tag_id;
  double tag_size_meters;
  double corners_px[4][2];
  double t_cam_tag[3];
  double r_cam_tag[9];
  double pose_error;
  double oblique_angle_deg;
  int32_t consistent_frames;
  wf_detection_status_t status;
} wf_tag_pose_result_t;

typedef struct wf_apriltag_ctx wf_apriltag_ctx_t;

wf_detector_config_t wf_apriltag_default_config(wf_tag_family_t family);

wf_apriltag_ctx_t *wf_apriltag_create(const wf_detector_config_t *config);

void wf_apriltag_destroy(wf_apriltag_ctx_t *ctx);

void wf_apriltag_reset_consistency(wf_apriltag_ctx_t *ctx);

/**
 * Estima pose 6DoF (transformacao tag -> camera) a partir de 4 cantos em pixels
 * no sentido canonical AprilTag: (-1,1), (1,1), (1,-1), (-1,-1).
 * Rejeita angulos rasantes e aplica filtro de consistencia de N frames.
 */
wf_detection_status_t wf_apriltag_estimate_pose_from_corners(
    wf_apriltag_ctx_t *ctx,
    int32_t tag_id,
    const double corners_px[4][2],
    double tag_size_meters,
    wf_camera_intrinsics_t intrinsics,
    wf_tag_pose_result_t *out_result);

/**
 * Detecta tags AprilTag 3 em buffer Y (luminancia 8-bit) e estima poses 6DoF.
 * Retorna o numero total de deteccoes escritas em `out_results` (ate `max_results`).
 */
int wf_apriltag_detect_y_plane(
    wf_apriltag_ctx_t *ctx,
    const uint8_t *y_plane,
    int width,
    int height,
    int stride_bytes,
    double tag_size_meters,
    wf_camera_intrinsics_t intrinsics,
    wf_tag_pose_result_t *out_results,
    int max_results);

#ifdef __cplusplus
}
#endif

#endif /* WAYFINDER_APRILTAG_H */
