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
        .target(name: "PresentationKit"),
        .executableTarget(name: "hidpp-probe", dependencies: ["HIDPP"]),
        .executableTarget(
            name: "Followspot",
            dependencies: ["HIDPP", "PresentationKit"],
            linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("ApplicationServices")]
        ),
        .testTarget(name: "HIDPPTests", dependencies: ["HIDPP"]),
        .testTarget(name: "PresentationKitTests", dependencies: ["PresentationKit"]),
    ],
    swiftLanguageModes: [.v5]
)
