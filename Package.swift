// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Limelight",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Limelight", targets: ["Limelight"]),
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
            name: "Limelight",
            dependencies: ["HIDPP"],
            linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("ApplicationServices")]
        ),
        .testTarget(name: "HIDPPTests", dependencies: ["HIDPP"]),
    ],
    swiftLanguageModes: [.v5]
)
