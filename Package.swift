// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftFan",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "SwiftFan", targets: ["SwiftFan"]),
        .executable(name: "SwiftFanHelper", targets: ["SwiftFanHelper"]),
        .executable(name: "SMCProbe", targets: ["SMCProbe"])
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
            exclude: ["Resources/Info.plist", "Resources/Assets.xcassets", "Resources/en.lproj", "Resources/zh-Hans.lproj"],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .executableTarget(
            name: "SwiftFanHelper",
            dependencies: ["CSMC"],
            path: "Sources/SwiftFanHelper",
            linkerSettings: [
                .linkedFramework("IOKit")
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
    ],
    swiftLanguageModes: [.v6]
)
