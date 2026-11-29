// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AeroSwipe",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "aeroswipe", targets: ["AeroSwipe"])],
    targets: [
        .executableTarget(name: "AeroSwipe", path: "Sources/AeroSwipe"),
        .testTarget(name: "AeroSwipeTests", dependencies: ["AeroSwipe"], path: "Tests/AeroSwipeTests"),
    ]
)
