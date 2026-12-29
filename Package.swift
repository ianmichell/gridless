// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "GridLess", platforms: [.macOS(.v14)],
  products: [
    .executable(name: "GridLessApp", targets: ["GridLessApp"]),
    .executable(name: "gridless", targets: ["gridless"]),
    .library(name: "GridLessCore", targets: ["GridLessCore"]),
    .library(name: "PluginAPI", targets: ["PluginAPI"]),
  ],
  targets: [
    .target(name: "LoadInsights", dependencies: ["PluginAPI"]),
    .testTarget(name: "LoadInsightsTests", dependencies: ["LoadInsights"]),
    .target(name: "LocalEnergyPlugin", dependencies: ["PluginAPI", "GridLessCore"]),
    .testTarget(name: "LocalEnergyTests", dependencies: ["LocalEnergyPlugin", "GridLessCore"]),
    .target(name: "WeatherPlugin", dependencies: ["GridLessHTTP", "PluginAPI", "GridLessCore"]),
    .executableTarget(
      name: "GridLessApp",
      dependencies: [
        "GridLessStorage", "GridLessCore", "WeatherPlugin", "Dispatcher", "CommandAPI", "PluginAPI",
        "LoadInsights", "OctopusCommands", "TeslaCommands", "LocalEnergyPlugin",
        "GridLessCredentials",
      ]),
    .testTarget(
      name: "WeatherTests", dependencies: ["WeatherPlugin", "PluginAPI", "GridLessCore"]),
    .testTarget(
      name: "DashboardTests",
      dependencies: ["GridLessApp", "GridLessStorage", "GridLessCore", "TeslaPlugin", "Dispatcher"]),
    .target(name: "GridLessCore", dependencies: []),
    .target(name: "PluginAPI", dependencies: ["GridLessCore"]),
    .target(name: "Dispatcher", dependencies: ["PluginAPI", "GridLessCore"]),
    .target(name: "GridLessHTTP", dependencies: ["PluginAPI"]),
    .target(name: "OctopusPlugin", dependencies: ["GridLessCore", "PluginAPI", "GridLessHTTP"]),
    .target(name: "TeslaPlugin", dependencies: ["GridLessCore", "PluginAPI", "GridLessHTTP"]),
    .target(name: "GridLessStorage", dependencies: ["GridLessCore", "Dispatcher"]),
    .target(name: "CloudKitAdapter", dependencies: ["GridLessCore"]),
    .target(name: "GridLessCredentials", dependencies: ["GridLessCore"]),
    .target(
      name: "CommandAPI",
      dependencies: ["PluginAPI", "Dispatcher", "GridLessCore", "GridLessStorage"]),
    .target(
      name: "OctopusCommands",
      dependencies: [
        "CommandAPI", "OctopusPlugin", "GridLessCore", "Dispatcher", "GridLessStorage",
        "GridLessCredentials", "PluginAPI",
      ]),
    .target(
      name: "TeslaCommands",
      dependencies: [
        "CommandAPI", "TeslaPlugin", "GridLessCore", "Dispatcher", "GridLessStorage",
        "GridLessCredentials", "PluginAPI",
      ]),
    .executableTarget(
      name: "gridless",
      dependencies: [
        "CommandAPI", "OctopusCommands", "TeslaCommands", "GridLessStorage", "Dispatcher",
        "GridLessCredentials", "PluginAPI",
      ]),
    .testTarget(
      name: "CommandTests",
      dependencies: [
        "CommandAPI", "OctopusCommands", "TeslaCommands", "PluginAPI", "GridLessCore",
        "GridLessStorage",
      ]),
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
