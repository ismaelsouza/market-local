cmake_minimum_required(VERSION 3.16)
project(wayfinder_apriltag_core C)

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)

file(GLOB APRILTAG_COMMON_SRCS
  "${CMAKE_CURRENT_SOURCE_DIR}/third_party/apriltag/common/*.c"
)

add_library(wayfinder_apriltag_core STATIC
  src/wayfinder_apriltag.c
  third_party/apriltag/apriltag.c
  third_party/apriltag/apriltag_pose.c
  third_party/apriltag/apriltag_quad_thresh.c
  third_party/apriltag/tag36h11.c
  third_party/apriltag/tagStandard41h12.c
  ${APRILTAG_COMMON_SRCS}
)

target_include_directories(wayfinder_apriltag_core PUBLIC
  "${CMAKE_CURRENT_SOURCE_DIR}/include"
  "${CMAKE_CURRENT_SOURCE_DIR}/third_party/apriltag"
)

target_compile_options(wayfinder_apriltag_core PRIVATE
  -Wno-shift-negative-value
)

if(ANDROID)
  target_link_libraries(wayfinder_apriltag_core PUBLIC m)
else()
  find_package(Threads REQUIRED)
  target_link_libraries(wayfinder_apriltag_core PUBLIC m Threads::Threads)
endif()
