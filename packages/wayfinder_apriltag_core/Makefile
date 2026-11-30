CC ?= gcc
CFLAGS := -std=gnu99 -O2 -Wall -Wextra -Wno-shift-negative-value -Iinclude -Ithird_party/apriltag -Ithird_party/apriltag/common -pthread
LDFLAGS := -lm -pthread

APRILTAG_SRCS := \
	third_party/apriltag/apriltag.c \
	third_party/apriltag/apriltag_pose.c \
	third_party/apriltag/apriltag_quad_thresh.c \
	third_party/apriltag/tag36h11.c \
	third_party/apriltag/tagStandard41h12.c \
	third_party/apriltag/common/g2d.c \
	third_party/apriltag/common/getopt.c \
	third_party/apriltag/common/homography.c \
	third_party/apriltag/common/image_u8.c \
	third_party/apriltag/common/image_u8_parallel.c \
	third_party/apriltag/common/image_u8x3.c \
	third_party/apriltag/common/image_u8x4.c \
	third_party/apriltag/common/matd.c \
	third_party/apriltag/common/pam.c \
	third_party/apriltag/common/pjpeg-idct.c \
	third_party/apriltag/common/pjpeg.c \
	third_party/apriltag/common/pnm.c \
	third_party/apriltag/common/pthreads_cross.c \
	third_party/apriltag/common/string_util.c \
	third_party/apriltag/common/svd22.c \
	third_party/apriltag/common/time_util.c \
	third_party/apriltag/common/unionfind.c \
	third_party/apriltag/common/workerpool.c \
	third_party/apriltag/common/zarray.c \
	third_party/apriltag/common/zhash.c \
	third_party/apriltag/common/zmaxheap.c

CORE_SRCS := src/wayfinder_apriltag.c $(APRILTAG_SRCS)
TEST_BIN := build/test_wayfinder_apriltag

.PHONY: test clean

test: $(TEST_BIN)
	./$(TEST_BIN)

$(TEST_BIN): $(CORE_SRCS) tests/test_wayfinder_apriltag.c include/wayfinder_apriltag.h
	@mkdir -p build
	$(CC) $(CFLAGS) $(CORE_SRCS) tests/test_wayfinder_apriltag.c -o $(TEST_BIN) $(LDFLAGS)

clean:
	rm -f $(TEST_BIN)
