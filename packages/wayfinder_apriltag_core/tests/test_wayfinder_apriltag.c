#include "wayfinder_apriltag.h"

#include <assert.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "apriltag.h"
#include "tag36h11.h"
#include "tagStandard41h12.h"

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

static void make_rot_y(double angle_deg, double r[9]) {
  double a = angle_deg * (M_PI / 180.0);
  double c = cos(a);
  double s = sin(a);
  r[0] = c;  r[1] = 0.0; r[2] = s;
  r[3] = 0.0; r[4] = 1.0; r[5] = 0.0;
  r[6] = -s; r[7] = 0.0; r[8] = c;
}

static void project_corners(
    double tag_size_m,
    const double t[3],
    const double r[9],
    wf_camera_intrinsics_t intr,
    double out_corners[4][2]) {
  double half = tag_size_m * 0.5;
  double obj[4][3] = {
      {-half,  half, 0.0},
      { half,  half, 0.0},
      { half, -half, 0.0},
      {-half, -half, 0.0},
  };

  for (int i = 0; i < 4; i++) {
    double xc = r[0] * obj[i][0] + r[1] * obj[i][1] + r[2] * obj[i][2] + t[0];
    double yc = r[3] * obj[i][0] + r[4] * obj[i][1] + r[5] * obj[i][2] + t[1];
    double zc = r[6] * obj[i][0] + r[7] * obj[i][1] + r[8] * obj[i][2] + t[2];
    out_corners[i][0] = intr.fx * (xc / zc) + intr.cx;
    out_corners[i][1] = intr.fy * (yc / zc) + intr.cy;
  }
}

/* Renderiza uma familia oficial do AprilTag 3 num plano Y sintetico com pose 3D conhecida. */
static void render_synthetic_tag_image(
    apriltag_family_t *fam,
    int tag_index,
    uint8_t *buf,
    int width,
    int height,
    double tag_size_m,
    const double t[3],
    const double r[9],
    wf_camera_intrinsics_t intr) {
  memset(buf, 220, (size_t)width * (size_t)height);

  image_u8_t *canonical = apriltag_to_image(fam, (uint32_t)tag_index);
  int total_w = canonical->width;
  int border = fam->width_at_border;

  double r_inv_t[3] = {
      r[0] * t[0] + r[3] * t[1] + r[6] * t[2],
      r[1] * t[0] + r[4] * t[1] + r[7] * t[2],
      r[2] * t[0] + r[5] * t[1] + r[8] * t[2],
  };

  for (int py = 0; py < height; py++) {
    for (int px = 0; px < width; px++) {
      double rx = ((double)px + 0.5 - intr.cx) / intr.fx;
      double ry = ((double)py + 0.5 - intr.cy) / intr.fy;
      double rz = 1.0;

      /* dir_tag = R^T * [rx, ry, rz], origin_tag = -R^T * t */
      double dx = r[0] * rx + r[3] * ry + r[6] * rz;
      double dy = r[1] * rx + r[4] * ry + r[7] * rz;
      double dz = r[2] * rx + r[5] * ry + r[8] * rz;
      if (fabs(dz) < 1e-9) continue;

      double s = r_inv_t[2] / dz;
      if (s <= 0.0) continue;

      double x_tag = -r_inv_t[0] + s * dx;
      double y_tag = -r_inv_t[1] + s * dy;

      /* Largura fisica `tag_size_m` corresponde a `width_at_border` celulas (+Y da tela para baixo). */
      double cell_m = tag_size_m / (double)border;
      double gx_f = x_tag / cell_m + (double)total_w * 0.5;
      double gy_f = y_tag / cell_m + (double)total_w * 0.5;
      int gx = (int)floor(gx_f);
      int gy = (int)floor(gy_f);
      if (gx >= 0 && gx < total_w && gy >= 0 && gy < total_w) {
        uint8_t val = canonical->buf[gy * canonical->stride + gx];
        buf[py * width + px] = val > 128 ? 245 : 15;
      }
    }
  }

  image_u8_destroy(canonical);
}

static void test_estimate_pose_from_corners_and_oblique_rejection(void) {
  wf_detector_config_t cfg = wf_apriltag_default_config(WF_FAMILY_TAG_STANDARD_41H12);
  wf_apriltag_ctx_t *ctx = wf_apriltag_create(&cfg);
  assert(ctx != NULL);

  wf_camera_intrinsics_t intr = {.fx = 600.0, .fy = 600.0, .cx = 320.0, .cy = 240.0};
  double tag_size = 0.14;
  double t_true[3] = {0.12, -0.05, 1.50};
  double r_true[9];
  make_rot_y(20.0, r_true);

  double corners[4][2];
  project_corners(tag_size, t_true, r_true, intr, corners);

  wf_tag_pose_result_t res;
  wf_detection_status_t s1 = wf_apriltag_estimate_pose_from_corners(
      ctx, 1, corners, tag_size, intr, &res);
  assert(s1 == WF_STATUS_PENDING_CONSISTENCY);
  assert(res.consistent_frames == 1);

  wf_detection_status_t s2 = wf_apriltag_estimate_pose_from_corners(
      ctx, 1, corners, tag_size, intr, &res);
  assert(s2 == WF_STATUS_ACCEPTED);
  assert(res.consistent_frames == 2);

  double err_x = res.t_cam_tag[0] - t_true[0];
  double err_y = res.t_cam_tag[1] - t_true[1];
  double err_z = res.t_cam_tag[2] - t_true[2];
  double trans_err = sqrt(err_x * err_x + err_y * err_y + err_z * err_z);
  printf("[C99 test] corners 20deg trans_err=%.5f m, oblique=%.2f deg\n",
         trans_err, res.oblique_angle_deg);
  assert(trans_err < 0.015);
  assert(fabs(res.oblique_angle_deg - 20.0) < 2.0);

  /* Angulo rasante (78 graus > limite 65 graus) deve ser rejeitado. */
  double r_grazing[9];
  make_rot_y(78.0, r_grazing);
  project_corners(tag_size, t_true, r_grazing, intr, corners);
  wf_detection_status_t s_oblique = wf_apriltag_estimate_pose_from_corners(
      ctx, 1, corners, tag_size, intr, &res);
  assert(s_oblique == WF_STATUS_REJECTED_OBLIQUE);

  wf_apriltag_destroy(ctx);
}

static void test_synthetic_y_plane_detection_and_6dof(
    wf_tag_family_t family, int tag_index) {
  wf_detector_config_t cfg = wf_apriltag_default_config(family);
  wf_apriltag_ctx_t *ctx = wf_apriltag_create(&cfg);
  assert(ctx != NULL);

  apriltag_family_t *fam = family == WF_FAMILY_TAG_36H11
                               ? tag36h11_create()
                               : tagStandard41h12_create();

  const int w = 640;
  const int h = 480;
  uint8_t *img = (uint8_t *)malloc((size_t)w * (size_t)h);
  assert(img != NULL);

  wf_camera_intrinsics_t intr = {.fx = 600.0, .fy = 600.0, .cx = 320.0, .cy = 240.0};
  double tag_size = 0.14;
  double t_true[3] = {0.15, -0.08, 1.60};
  double r_true[9];
  make_rot_y(12.0, r_true);

  render_synthetic_tag_image(fam, tag_index, img, w, h, tag_size, t_true, r_true, intr);

  wf_tag_pose_result_t results[4];
  int n1 = wf_apriltag_detect_y_plane(
      ctx, img, w, h, w, tag_size, intr, results, 4);
  assert(n1 == 1);
  assert(results[0].tag_id == tag_index);
  assert(results[0].status == WF_STATUS_PENDING_CONSISTENCY);

  int n2 = wf_apriltag_detect_y_plane(
      ctx, img, w, h, w, tag_size, intr, results, 4);
  assert(n2 == 1);
  assert(results[0].status == WF_STATUS_ACCEPTED);
  assert(results[0].consistent_frames == 2);

  double dx = results[0].t_cam_tag[0] - t_true[0];
  double dy = results[0].t_cam_tag[1] - t_true[1];
  double dz = results[0].t_cam_tag[2] - t_true[2];
  double err = sqrt(dx * dx + dy * dy + dz * dz);
  printf("[C99 test] family=%d id=%d trans_err=%.4f m\n",
         (int)family, results[0].tag_id, err);
  assert(err < 0.04);

  free(img);
  if (family == WF_FAMILY_TAG_36H11) {
    tag36h11_destroy(fam);
  } else {
    tagStandard41h12_destroy(fam);
  }
  wf_apriltag_destroy(ctx);
}

static void test_temporal_consistency_resets_on_sudden_jump(void) {
  wf_detector_config_t cfg = wf_apriltag_default_config(WF_FAMILY_TAG_STANDARD_41H12);
  cfg.min_consistent_frames = 3;
  wf_apriltag_ctx_t *ctx = wf_apriltag_create(&cfg);
  assert(ctx != NULL);

  wf_camera_intrinsics_t intr = {.fx = 600.0, .fy = 600.0, .cx = 320.0, .cy = 240.0};
  double tag_size = 0.14;
  double r_id[9];
  make_rot_y(0.0, r_id);

  double t1[3] = {0.0, 0.0, 1.50};
  double c1[4][2];
  project_corners(tag_size, t1, r_id, intr, c1);

  wf_tag_pose_result_t res;
  assert(wf_apriltag_estimate_pose_from_corners(ctx, 7, c1, tag_size, intr, &res) ==
         WF_STATUS_PENDING_CONSISTENCY);
  assert(wf_apriltag_estimate_pose_from_corners(ctx, 7, c1, tag_size, intr, &res) ==
         WF_STATUS_PENDING_CONSISTENCY);

  /* Salto de 0.9m reinicia consistencia para 1 */
  double t2[3] = {0.0, 0.0, 2.40};
  double c2[4][2];
  project_corners(tag_size, t2, r_id, intr, c2);
  assert(wf_apriltag_estimate_pose_from_corners(ctx, 7, c2, tag_size, intr, &res) ==
         WF_STATUS_PENDING_CONSISTENCY);
  assert(res.consistent_frames == 1);

  assert(wf_apriltag_estimate_pose_from_corners(ctx, 7, c2, tag_size, intr, &res) ==
         WF_STATUS_PENDING_CONSISTENCY);
  assert(res.consistent_frames == 2);

  assert(wf_apriltag_estimate_pose_from_corners(ctx, 7, c2, tag_size, intr, &res) ==
         WF_STATUS_ACCEPTED);
  assert(res.consistent_frames == 3);

  wf_apriltag_destroy(ctx);
}

int main(void) {
  test_estimate_pose_from_corners_and_oblique_rejection();
  test_synthetic_y_plane_detection_and_6dof(WF_FAMILY_TAG_STANDARD_41H12, 3);
  test_synthetic_y_plane_detection_and_6dof(WF_FAMILY_TAG_36H11, 5);
  test_temporal_consistency_resets_on_sudden_jump();
  printf("All wayfinder_apriltag_core C99 tests passed (4/4).\n");
  return 0;
}
