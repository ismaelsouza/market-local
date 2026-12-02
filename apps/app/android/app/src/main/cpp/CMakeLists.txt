cmake_minimum_required(VERSION 3.22.1)
project(wayfinder_apriltag_jni LANGUAGES C CXX)

get_filename_component(WAYFINDER_APRILTAG_CORE_DIR
  "${CMAKE_CURRENT_LIST_DIR}/../../../../../../../packages/wayfinder_apriltag_core"
  ABSOLUTE
)

add_subdirectory(
  "${WAYFINDER_APRILTAG_CORE_DIR}"
  "${CMAKE_CURRENT_BINARY_DIR}/wayfinder_apriltag_core_build"
)

add_library(wayfinder_apriltag_jni SHARED
  wayfinder_apriltag_jni.cpp
)

set_target_properties(wayfinder_apriltag_jni PROPERTIES
  CXX_STANDARD 17
  CXX_STANDARD_REQUIRED ON
)

target_link_libraries(wayfinder_apriltag_jni PRIVATE
  wayfinder_apriltag_core
  log
  m
)
