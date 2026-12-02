#include <jni.h>
#include <algorithm>
#include <cstdint>
#include <vector>

extern "C" {
#include "wayfinder_apriltag.h"
}

namespace {

constexpr int kResultStride = 17;
constexpr int kMaxAllowedResults = 16;

wf_tag_family_t family_from_code(jint code) {
  return code == 1 ? WF_FAMILY_TAG_36H11 : WF_FAMILY_TAG_STANDARD_41H12;
}

}  // namespace

extern "C" JNIEXPORT jlong JNICALL
Java_br_com_marketlocal_wayfinder_1app_ar_WayfinderAprilTagBridge_nativeCreate(
    JNIEnv * /*env*/,
    jobject /*thiz*/,
    jint family_code,
    jint min_consistent_frames) {
  wf_detector_config_t cfg =
      wf_apriltag_default_config(family_from_code(family_code));
  if (min_consistent_frames > 0) {
    cfg.min_consistent_frames = static_cast<int>(min_consistent_frames);
  }
  wf_apriltag_ctx_t *ctx = wf_apriltag_create(&cfg);
  return reinterpret_cast<jlong>(ctx);
}

extern "C" JNIEXPORT void JNICALL
Java_br_com_marketlocal_wayfinder_1app_ar_WayfinderAprilTagBridge_nativeDestroy(
    JNIEnv * /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  if (handle == 0) {
    return;
  }
  auto *ctx = reinterpret_cast<wf_apriltag_ctx_t *>(handle);
  wf_apriltag_destroy(ctx);
}

extern "C" JNIEXPORT void JNICALL
Java_br_com_marketlocal_wayfinder_1app_ar_WayfinderAprilTagBridge_nativeResetConsistency(
    JNIEnv * /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  if (handle == 0) {
    return;
  }
  auto *ctx = reinterpret_cast<wf_apriltag_ctx_t *>(handle);
  wf_apriltag_reset_consistency(ctx);
}

extern "C" JNIEXPORT jdoubleArray JNICALL
Java_br_com_marketlocal_wayfinder_1app_ar_WayfinderAprilTagBridge_nativeDetectYPlane(
    JNIEnv *env,
    jobject /*thiz*/,
    jlong handle,
    jbyteArray y_plane,
    jint width,
    jint height,
    jint stride,
    jdouble tag_size_meters,
    jdouble fx,
    jdouble fy,
    jdouble cx,
    jdouble cy,
    jint max_results) {
  if (env == nullptr) {
    return nullptr;
  }

  auto *ctx = reinterpret_cast<wf_apriltag_ctx_t *>(handle);
  if (ctx == nullptr || y_plane == nullptr || width <= 0 || height <= 0 ||
      stride < width || tag_size_meters <= 0.0) {
    return env->NewDoubleArray(0);
  }

  const jsize byte_len = env->GetArrayLength(y_plane);
  const int64_t required_bytes =
      static_cast<int64_t>(stride) * static_cast<int64_t>(height);
  if (byte_len < required_bytes) {
    return env->NewDoubleArray(0);
  }

  const int clamped_max =
      std::max(1, std::min(static_cast<int>(max_results), kMaxAllowedResults));

  jboolean is_copy = JNI_FALSE;
  jbyte *bytes = env->GetByteArrayElements(y_plane, &is_copy);
  if (bytes == nullptr) {
    return env->NewDoubleArray(0);
  }

  std::vector<wf_tag_pose_result_t> results(static_cast<size_t>(clamped_max));
  const wf_camera_intrinsics_t intrinsics{
      static_cast<double>(fx),
      static_cast<double>(fy),
      static_cast<double>(cx),
      static_cast<double>(cy),
  };

  const int count = wf_apriltag_detect_y_plane(
      ctx,
      reinterpret_cast<const uint8_t *>(bytes),
      static_cast<int>(width),
      static_cast<int>(height),
      static_cast<int>(stride),
      static_cast<double>(tag_size_meters),
      intrinsics,
      results.data(),
      clamped_max);

  env->ReleaseByteArrayElements(y_plane, bytes, JNI_ABORT);

  if (count <= 0) {
    return env->NewDoubleArray(0);
  }

  const int out_count = std::min(count, clamped_max);
  std::vector<jdouble> packed(static_cast<size_t>(out_count * kResultStride));
  for (int i = 0; i < out_count; ++i) {
    const wf_tag_pose_result_t &r = results[static_cast<size_t>(i)];
    const size_t base = static_cast<size_t>(i * kResultStride);
    packed[base + 0] = static_cast<jdouble>(r.tag_id);
    packed[base + 1] = static_cast<jdouble>(r.status);
    packed[base + 2] = static_cast<jdouble>(r.consistent_frames);
    packed[base + 3] = static_cast<jdouble>(r.t_cam_tag[0]);
    packed[base + 4] = static_cast<jdouble>(r.t_cam_tag[1]);
    packed[base + 5] = static_cast<jdouble>(r.t_cam_tag[2]);
    for (int k = 0; k < 9; ++k) {
      packed[base + 6 + static_cast<size_t>(k)] =
          static_cast<jdouble>(r.r_cam_tag[k]);
    }
    packed[base + 15] = static_cast<jdouble>(r.pose_error);
    packed[base + 16] = static_cast<jdouble>(r.oblique_angle_deg);
  }

  jdoubleArray out = env->NewDoubleArray(out_count * kResultStride);
  if (out == nullptr) {
    return nullptr;
  }
  env->SetDoubleArrayRegion(
      out,
      0,
      static_cast<jsize>(packed.size()),
      packed.data());
  return out;
}
