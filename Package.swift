// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "GridLess", platforms: [.macOS(.v14)],
  products: [
    .executable(name: "gridless", targets: ["gridless"]),
    .library(name: "GridLessCore", targets: ["GridLessCore"]),
    .library(name: "PluginAPI", targets: ["PluginAPI"]),
  ],
  targets: [
    .target(name: "GridLessCore", dependencies: []),
    .target(name: "PluginAPI", dependencies: ["GridLessCore"]),
    .target(name: "Dispatcher", dependencies: ["PluginAPI", "GridLessCore"]),
    .target(name: "GridLessHTTP", dependencies: ["PluginAPI"]),
    .target(name: "OctopusPlugin", dependencies: ["GridLessCore", "PluginAPI", "GridLessHTTP"]),
    .target(name: "TeslaPlugin", dependencies: ["GridLessCore", "PluginAPI", "GridLessHTTP"]),
    .target(name: "GridLessStorage", dependencies: ["GridLessCore", "Dispatcher"]),
    .target(name: "CloudKitAdapter", dependencies: ["GridLessCore"]),
    .target(name: "GridLessCredentials", dependencies: ["GridLessCore"]),
    .executableTarget(
      name: "gridless",
      dependencies: [
        "GridLessCredentials", "GridLessStorage", "Dispatcher", "OctopusPlugin", "TeslaPlugin",
        "PluginAPI",
        "GridLessCore",
      ]),
    .testTarget(
      name: "CommandTests", dependencies: ["gridless", "GridLessCore", "GridLessStorage"]),
    .testTarget(name: "GridLessCoreTests", dependencies: ["GridLessCore"]),
    .testTarget(
      name: "OctopusPluginTests",
      dependencies: ["OctopusPlugin", "PluginAPI", "GridLessCore", "Dispatcher", "GridLessStorage"]),
    .testTarget(
      name: "TeslaPluginTests", dependencies: ["TeslaPlugin", "PluginAPI", "GridLessCore"]),
    .testTarget(
      name: "DispatcherTests",
      dependencies: ["Dispatcher", "GridLessCore", "PluginAPI", "GridLessStorage"]),
    .testTarget(
      name: "StorageTests",
      dependencies: ["GridLessStorage", "CloudKitAdapter", "GridLessCore", "Dispatcher"]),
  ]
)
