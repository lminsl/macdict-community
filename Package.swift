// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacDict",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MacDict", targets: ["MacDictApp"]),
        .executable(name: "macdict-probe", targets: ["macdict-probe"]),
        .library(name: "MacDictKit", targets: ["MacDictKit"]),
    ],
    targets: [
        .target(
            name: "DictionaryShim",
            publicHeadersPath: "include",
            linkerSettings: [.linkedFramework("CoreServices")]
        ),
        .target(
            name: "MacDictKit",
            dependencies: ["DictionaryShim"]
        ),
        .executableTarget(
            name: "macdict-probe",
            dependencies: ["MacDictKit", "DictionaryShim"]
        ),
        .executableTarget(
            name: "MacDictApp",
            dependencies: ["MacDictKit"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("WebKit"),
            ]
        ),
        .testTarget(
            name: "MacDictKitTests",
            dependencies: ["MacDictKit"]
        ),
    ]
)
