// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "FolioGrove", platforms: [.macOS(.v14)], products: [
    .executable(name: "FolioGrove", targets: ["GroveApp"]),
    .executable(name: "grove", targets: ["GroveCLI"])
], targets: [
    .target(name: "GroveCore"), .target(name: "GroveReader", dependencies: ["GroveCore"]),
    .executableTarget(name: "GroveApp", dependencies: ["GroveCore", "GroveReader"]),
    .executableTarget(name: "GroveCLI", dependencies: ["GroveCore", "GroveReader"]),
    .testTarget(name: "GroveTests", dependencies: ["GroveCore", "GroveReader"])
])
