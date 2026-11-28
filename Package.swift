// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Followspot",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Followspot", targets: ["Followspot"]),
        .executable(name: "hidpp-probe", targets: ["hidpp-probe"]),
        .library(name: "HIDPP", targets: ["HIDPP"]),
    ],
    targets: [
        .target(
            name: "HIDPP",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .executableTarget(name: "hidpp-probe", dependencies: ["HIDPP"]),
        .executableTarget(
            name: "Followspot",
            dependencies: ["HIDPP"],
            linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("ApplicationServices")]
        ),
        .testTarget(name: "HIDPPTests", dependencies: ["HIDPP"]),
    ],
    swiftLanguageModes: [.v5]
)
