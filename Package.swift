// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "zeroframe-mac",
  platforms: [.macOS(.v13)],
  products: [
    .executable(name: "zeroframe", targets: ["zeroframe"])
  ],
  targets: [
    .target(name: "ZeroframeKit"),
    .executableTarget(name: "zeroframe", dependencies: ["ZeroframeKit"]),
    .testTarget(name: "ZeroframeKitTests", dependencies: ["ZeroframeKit"]),
  ]
)
