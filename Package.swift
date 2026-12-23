// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "zeroframe-mac",
  platforms: [.macOS(.v15)],
  products: [
    .executable(name: "zeroframe", targets: ["zeroframe"]),
    .executable(name: "ZeroframeApp", targets: ["ZeroframeApp"]),
  ],
  targets: [
    .target(name: "ZeroframeKit"),
    .executableTarget(name: "zeroframe", dependencies: ["ZeroframeKit"]),
    .executableTarget(name: "ZeroframeApp", dependencies: ["ZeroframeKit"]),
    .testTarget(name: "ZeroframeTests", dependencies: ["ZeroframeKit", "ZeroframeApp"]),
  ]
)
