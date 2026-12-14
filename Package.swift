// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SwiftMTP",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "SwiftMTP", targets: ["SwiftMTP"])
    ],
    targets: [
        .target(
            name: "CIOKitUSB",
            path: "Sources/CIOKitUSB",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation")
            ]
        ),
        .executableTarget(
            name: "SwiftMTP",
            dependencies: ["CIOKitUSB"],
            path: "Sources/SwiftMTP",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        )
    ]
)
