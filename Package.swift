// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "GridLess",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "gridless", targets: ["gridless"]),
    .library(name: "GridLessCore", targets: ["GridLessCore"]),
  ],
  targets: [
    .target(name: "GridLessCore"),
    .executableTarget(name: "gridless", dependencies: ["GridLessCore"]),
    .testTarget(name: "GridLessCoreTests", dependencies: ["GridLessCore"]),
  ]
)
