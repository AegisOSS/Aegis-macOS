// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Aegis",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Aegis", targets: ["Aegis"]),
    ],
    targets: [
        .executableTarget(name: "Aegis", resources: [.copy("Resources/workstation.py"), .copy("Resources/weights.json"), .copy("Resources/Icons")]),
        .testTarget(
            name: "AegisTests",
            dependencies: ["Aegis"]
        ),
    ]
)
