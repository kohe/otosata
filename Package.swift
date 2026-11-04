// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Otosata",
    platforms: [.macOS(.v13)],
    products: [.library(name: "OtosataCore", targets: ["OtosataCore"])],
    targets: [
        .target(name: "OtosataCore"),
        .testTarget(name: "OtosataCoreTests", dependencies: ["OtosataCore"])
    ]
)
