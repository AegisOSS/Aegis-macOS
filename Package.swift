// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AegisEdgeApp",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "AegisEdgeApp", targets: ["AegisEdgeApp"]),
    ],
    targets: [
        .executableTarget(name: "AegisEdgeApp", resources: [.copy("Resources/workstation.py"), .copy("Resources/Icons")]),
        .testTarget(
            name: "AegisEdgeAppTests",
            dependencies: ["AegisEdgeApp"]
        ),
    ]
)
