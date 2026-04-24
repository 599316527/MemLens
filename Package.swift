// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "memviewer",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "MemviewerCore", targets: ["MemviewerCore"]),
        .executable(name: "memlens", targets: ["memviewer"]),
        .executable(name: "memlens-gui", targets: ["MemviewerGUI"])
    ],
    targets: [
        .target(name: "MemviewerCore"),
        .executableTarget(name: "memviewer", dependencies: ["MemviewerCore"]),
        .executableTarget(
            name: "MemviewerGUI",
            dependencies: ["MemviewerCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "MemviewerCoreTests", dependencies: ["MemviewerCore"]),
        .testTarget(name: "MemviewerGUITests", dependencies: ["MemviewerGUI", "MemviewerCore"])
    ]
)
