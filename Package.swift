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
        .executableTarget(
            name: "SwiftFan",
            path: "Sources/SwiftFan",
            exclude: ["Resources/Info.plist"],
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        )
    ]
)
