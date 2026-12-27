// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Lumiloop",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Lumiloop", targets: ["Lumiloop"])],
    targets: [
        .executableTarget(name: "Lumiloop", path: "Sources/Lumiloop"),
        .testTarget(name: "LumiloopTests", dependencies: ["Lumiloop"], path: "Tests/LumiloopTests")
    ]
)
