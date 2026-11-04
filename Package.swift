// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Otosata",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "Otosata", targets: ["Otosata"])],
    targets: [
        .target(name: "OtosataCore"),
        .executableTarget(name: "Otosata", dependencies: ["OtosataCore"]),
        .testTarget(name: "OtosataCoreTests", dependencies: ["OtosataCore"]),
        .testTarget(name: "OtosataTests", dependencies: ["Otosata", "OtosataCore"])
    ]
)
