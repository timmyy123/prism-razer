// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Prism",
    platforms: [.macOS("26.0")],
    targets: [
        .target(
            name: "RazerC",
            path: "Sources/RazerC",
            exclude: ["vendor/LICENSE-librazermacos"],
            cSettings: [
                .headerSearchPath("vendor"),
                .unsafeFlags(["-w", "-Os"]), // vendored driver is noisy; keep it as upstream ships it
            ],
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation"), .linkedFramework("CoreGraphics")]
        ),
        .executableTarget(
            name: "Prism",
            dependencies: ["RazerC"],
            path: "Sources/Prism",
            swiftSettings: [.swiftLanguageMode(.v5), .unsafeFlags(["-Osize"])],
            linkerSettings: [.linkedFramework("ServiceManagement")]
        ),
    ]
)
