// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FondueAndFergie",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "FondueAndFergie", targets: ["FondueAndFergie"])
    ],
    targets: [
        .executableTarget(
            name: "FondueAndFergie",
            path: "Sources/FondueAndFergie",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SceneKit"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
