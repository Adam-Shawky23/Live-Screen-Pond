// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "KoiPond", platforms: [.macOS("15.0")], targets: [
    .target(name: "KoiCore"),
    .executableTarget(name: "KoiPond", dependencies: ["KoiCore"]),
    .testTarget(name: "KoiCoreTests", dependencies: ["KoiCore"]),
])
