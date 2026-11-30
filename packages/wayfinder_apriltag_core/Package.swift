// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WayfinderAprilTagCore",
    platforms: [
        .iOS(.v15),
    ],
    products: [
        .library(
            name: "WayfinderAprilTagCore",
            targets: ["WayfinderAprilTagCore"]
        ),
    ],
    targets: [
        .target(
            name: "WayfinderAprilTagCore",
            path: ".",
            exclude: [
                "tests",
                "Makefile",
                "CMakeLists.txt",
                "third_party/apriltag/LICENSE.md",
            ],
            sources: [
                "src/wayfinder_apriltag.c",
                "third_party/apriltag/apriltag.c",
                "third_party/apriltag/apriltag_pose.c",
                "third_party/apriltag/apriltag_quad_thresh.c",
                "third_party/apriltag/tag36h11.c",
                "third_party/apriltag/tagStandard41h12.c",
                "third_party/apriltag/common",
            ],
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("third_party/apriltag"),
                .headerSearchPath("third_party/apriltag/common"),
            ]
        ),
    ]
)
