// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SwiftFan",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "SwiftFan", targets: ["SwiftFan"])
    ],
    targets: [
        .target(
            name: "CSMC",
            path: "Sources/CSMC",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "SwiftFan",
            dependencies: ["CSMC"],
            path: "Sources/SwiftFan",
            exclude: ["Resources/Info.plist"],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .executableTarget(
            name: "SMCProbe",
            dependencies: ["CSMC"],
            path: "Sources/SMCProbe",
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        )
    ]
)
