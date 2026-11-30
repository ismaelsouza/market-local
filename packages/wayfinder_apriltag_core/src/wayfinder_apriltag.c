#include "wayfinder_apriltag.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "apriltag.h"
#include "apriltag_pose.h"
#include "common/homography.h"
#include "common/image_u8.h"
#include "common/matd.h"
#include "tag36h11.h"
#include "tagStandard41h12.h"

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

typedef struct wf_track_entry {
  bool active;
  int32_t tag_id;
  int32_t consistent_frames;
  double last_t[3];
  double last_r[9];
} wf_track_entry_t;

#define WF_MAX_TRACKED_TAGS 32

struct wf_apriltag_ctx {
  wf_detector_config_t config;
  apriltag_detector_t *detector;
  apriltag_family_t *family;
  wf_track_entry_t tracks[WF_MAX_TRACKED_TAGS];
};

static double wf_clamp(double v, double lo, double hi) {
  if (v < lo) return lo;
  if (v > hi) return hi;
  return v;
}

static bool wf_intrinsics_valid(wf_camera_intrinsics_t intr, double tag_size_m) {
  return intr.fx > 0.0 && intr.fy > 0.0 && tag_size_m > 0.0 &&
         isfinite(intr.fx) && isfinite(intr.fy) &&
         isfinite(intr.cx) && isfinite(intr.cy);
}

static double wf_rotation_delta_deg(const double r1[9], const double r2[9]) {
  /* trace(R1^T * R2) = sum_ij R1[i,j] * R2[i,j] */
  double trace = 0.0;
  for (int i = 0; i < 9; i++) {
    trace += r1[i] * r2[i];
  }
  double cos_theta = wf_clamp((trace - 1.0) * 0.5, -1.0, 1.0);
  return acos(cos_theta) * (180.0 / M_PI);
}

static wf_track_entry_t *wf_find_or_alloc_track(wf_apriltag_ctx_t *ctx, int32_t tag_id) {
  for (int i = 0; i < WF_MAX_TRACKED_TAGS; i++) {
    if (ctx->tracks[i].active && ctx->tracks[i].tag_id == tag_id) {
      return &ctx->tracks[i];
    }
  }
  for (int i = 0; i < WF_MAX_TRACKED_TAGS; i++) {
    if (!ctx->tracks[i].active) {
      memset(&ctx->tracks[i], 0, sizeof(wf_track_entry_t));
      ctx->tracks[i].active = true;
      ctx->tracks[i].tag_id = tag_id;
      return &ctx->tracks[i];
    }
  }
  /* Evict slot 0 if table full */
  memset(&ctx->tracks[0], 0, sizeof(wf_track_entry_t));
  ctx->tracks[0].active = true;
  ctx->tracks[0].tag_id = tag_id;
  return &ctx->tracks[0];
}

static wf_detection_status_t wf_estimate_from_detection(
    wf_apriltag_ctx_t *ctx,
    apriltag_detection_t *det,
    double tag_size_meters,
    wf_camera_intrinsics_t intrinsics,
    wf_tag_pose_result_t *out_result) {
  memset(out_result, 0, sizeof(*out_result));
  out_result->tag_id = det->id;
  out_result->tag_size_meters = tag_size_meters;
  for (int i = 0; i < 4; i++) {
    out_result->corners_px[i][0] = det->p[i][0];
    out_result->corners_px[i][1] = det->p[i][1];
  }

  if (!wf_intrinsics_valid(intrinsics, tag_size_meters) || det->H == NULL) {
    out_result->status = WF_STATUS_REJECTED_INVALID;
    return WF_STATUS_REJECTED_INVALID;
  }

  apriltag_detection_info_t info;
  info.det = det;
  info.tagsize = tag_size_meters;
  info.fx = intrinsics.fx;
  info.fy = intrinsics.fy;
  info.cx = intrinsics.cx;
  info.cy = intrinsics.cy;

  apriltag_pose_t pose;
  memset(&pose, 0, sizeof(pose));
  double err = estimate_tag_pose(&info, &pose);

  if (pose.R == NULL || pose.t == NULL || pose.R->nrows != 3 ||
      pose.R->ncols != 3 || pose.t->nrows != 3) {
    if (pose.R) matd_destroy(pose.R);
    if (pose.t) matd_destroy(pose.t);
    out_result->status = WF_STATUS_REJECTED_INVALID;
    return WF_STATUS_REJECTED_INVALID;
  }

  for (int i = 0; i < 3; i++) {
    out_result->t_cam_tag[i] = pose.t->data[i];
  }
  for (int i = 0; i < 9; i++) {
    out_result->r_cam_tag[i] = pose.R->data[i];
  }
  out_result->pose_error = err;

  /* Eixo Z do tag no frame da camera corresponde a terceira coluna da rotacao R[:,2]. */
  double nz = fabs(pose.R->data[8]);
  double oblique_deg = acos(wf_clamp(nz, 0.0, 1.0)) * (180.0 / M_PI);
  out_result->oblique_angle_deg = oblique_deg;

  matd_destroy(pose.R);
  matd_destroy(pose.t);

  if (!isfinite(oblique_deg) || out_result->t_cam_tag[2] <= 0.0) {
    out_result->status = WF_STATUS_REJECTED_INVALID;
    return WF_STATUS_REJECTED_INVALID;
  }

  if (oblique_deg > ctx->config.max_oblique_angle_deg) {
    out_result->consistent_frames = 0;
    out_result->status = WF_STATUS_REJECTED_OBLIQUE;
    return WF_STATUS_REJECTED_OBLIQUE;
  }

  wf_track_entry_t *track = wf_find_or_alloc_track(ctx, det->id);
  if (track->consistent_frames == 0) {
    track->consistent_frames = 1;
  } else {
    double dx = out_result->t_cam_tag[0] - track->last_t[0];
    double dy = out_result->t_cam_tag[1] - track->last_t[1];
    double dz = out_result->t_cam_tag[2] - track->last_t[2];
    double dt_norm = sqrt(dx * dx + dy * dy + dz * dz);
    double dr_deg = wf_rotation_delta_deg(out_result->r_cam_tag, track->last_r);
    if (dt_norm <= ctx->config.max_consistency_translation_m &&
        dr_deg <= ctx->config.max_consistency_rotation_deg) {
      track->consistent_frames++;
    } else {
      track->consistent_frames = 1;
    }
  }

  memcpy(track->last_t, out_result->t_cam_tag, sizeof(track->last_t));
  memcpy(track->last_r, out_result->r_cam_tag, sizeof(track->last_r));

  out_result->consistent_frames = track->consistent_frames;
  if (track->consistent_frames < ctx->config.min_consistent_frames) {
    out_result->status = WF_STATUS_PENDING_CONSISTENCY;
    return WF_STATUS_PENDING_CONSISTENCY;
  }

  out_result->status = WF_STATUS_ACCEPTED;
  return WF_STATUS_ACCEPTED;
}

wf_detector_config_t wf_apriltag_default_config(wf_tag_family_t family) {
  wf_detector_config_t cfg;
  cfg.family = family;
  cfg.min_consistent_frames = 2;
  cfg.max_oblique_angle_deg = 65.0;
  cfg.max_consistency_translation_m = 0.18;
  cfg.max_consistency_rotation_deg = 15.0;
  cfg.quad_decimate = 1.0f;
  cfg.nthreads = 1;
  return cfg;
}

wf_apriltag_ctx_t *wf_apriltag_create(const wf_detector_config_t *config) {
  wf_apriltag_ctx_t *ctx = calloc(1, sizeof(wf_apriltag_ctx_t));
  if (!ctx) return NULL;

  ctx->config = config ? *config
                       : wf_apriltag_default_config(WF_FAMILY_TAG_STANDARD_41H12);
  if (ctx->config.min_consistent_frames < 1) {
    ctx->config.min_consistent_frames = 2;
  }
  if (ctx->config.max_oblique_angle_deg <= 0.0) {
    ctx->config.max_oblique_angle_deg = 65.0;
  }

  ctx->detector = apriltag_detector_create();
  if (!ctx->detector) {
    free(ctx);
    return NULL;
  }

  ctx->family = ctx->config.family == WF_FAMILY_TAG_36H11
                    ? tag36h11_create()
                    : tagStandard41h12_create();
  if (!ctx->family) {
    apriltag_detector_destroy(ctx->detector);
    free(ctx);
    return NULL;
  }

  apriltag_detector_add_family(ctx->detector, ctx->family);
  ctx->detector->quad_decimate =
      ctx->config.quad_decimate > 0.0f ? ctx->config.quad_decimate : 1.0f;
  ctx->detector->quad_sigma = 0.0f;
  ctx->detector->nthreads =
      ctx->config.nthreads > 0 ? ctx->config.nthreads : 1;
  ctx->detector->refine_edges = 1;

  return ctx;
}

void wf_apriltag_destroy(wf_apriltag_ctx_t *ctx) {
  if (!ctx) return;
  if (ctx->detector) {
    apriltag_detector_destroy(ctx->detector);
  }
  if (ctx->family) {
    if (ctx->config.family == WF_FAMILY_TAG_36H11) {
      tag36h11_destroy(ctx->family);
    } else {
      tagStandard41h12_destroy(ctx->family);
    }
  }
  free(ctx);
}

void wf_apriltag_reset_consistency(wf_apriltag_ctx_t *ctx) {
  if (!ctx) return;
  memset(ctx->tracks, 0, sizeof(ctx->tracks));
}

wf_detection_status_t wf_apriltag_estimate_pose_from_corners(
    wf_apriltag_ctx_t *ctx,
    int32_t tag_id,
    const double corners_px[4][2],
    double tag_size_meters,
    wf_camera_intrinsics_t intrinsics,
    wf_tag_pose_result_t *out_result) {
  if (!ctx || !corners_px || !out_result) {
    return WF_STATUS_REJECTED_INVALID;
  }

  /* Calcula homografia 2D a partir dos cantos canonicos do AprilTag para pixels. */
  float correspondences[4][4] = {
      {-1.0f,  1.0f, (float)corners_px[0][0], (float)corners_px[0][1]},
      { 1.0f,  1.0f, (float)corners_px[1][0], (float)corners_px[1][1]},
      { 1.0f, -1.0f, (float)corners_px[2][0], (float)corners_px[2][1]},
      {-1.0f, -1.0f, (float)corners_px[3][0], (float)corners_px[3][1]},
  };

  zarray_t *arr = zarray_create(sizeof(float[4]));
  for (int i = 0; i < 4; i++) {
    zarray_add(arr, correspondences[i]);
  }
  matd_t *H = homography_compute(arr, HOMOGRAPHY_COMPUTE_FLAG_SVD);
  zarray_destroy(arr);

  apriltag_detection_t det;
  memset(&det, 0, sizeof(det));
  det.family = ctx->family;
  det.id = tag_id;
  det.H = H;
  for (int i = 0; i < 4; i++) {
    det.p[i][0] = corners_px[i][0];
    det.p[i][1] = corners_px[i][1];
  }

  wf_detection_status_t status = wf_estimate_from_detection(
      ctx, &det, tag_size_meters, intrinsics, out_result);
  if (H) {
    matd_destroy(H);
  }
  return status;
}

int wf_apriltag_detect_y_plane(
    wf_apriltag_ctx_t *ctx,
    const uint8_t *y_plane,
    int width,
    int height,
    int stride_bytes,
    double tag_size_meters,
    wf_camera_intrinsics_t intrinsics,
    wf_tag_pose_result_t *out_results,
    int max_results) {
  if (!ctx || !y_plane || width <= 0 || height <= 0 || stride_bytes < width ||
      !out_results || max_results <= 0) {
    return 0;
  }

  image_u8_t img = {
      .width = width,
      .height = height,
      .stride = stride_bytes,
      .buf = (uint8_t *)y_plane,
  };

  zarray_t *detections = apriltag_detector_detect(ctx->detector, &img);
  int count = zarray_size(detections);
  int written = 0;

  for (int i = 0; i < count && written < max_results; i++) {
    apriltag_detection_t *det = NULL;
    zarray_get(detections, i, &det);
    if (!det) continue;

    wf_estimate_from_detection(
        ctx, det, tag_size_meters, intrinsics, &out_results[written]);
    written++;
  }

  apriltag_detections_destroy(detections);
  return written;
}
