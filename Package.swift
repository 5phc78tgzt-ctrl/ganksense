// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Companion",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "CompanionCore", targets: ["CompanionCore"]),
    ],
    targets: [
        .target(
            name: "CompanionCore",
            resources: [.copy("Resources/Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "CompanionCoreTests",
            dependencies: ["CompanionCore"],
            exclude: ["Fixtures"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)

// the app itself needs swiftui and appkit; elsewhere (ci on linux) only the core and its tests are built.
#if os(macOS)
package.products.insert(.executable(name: "ganksense", targets: ["Companion"]), at: 0)
package.targets.append(
    .executableTarget(
        name: "Companion",
        dependencies: ["CompanionCore"],
        swiftSettings: [.swiftLanguageMode(.v6)]
    )
)
#endif
