// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "NotiCore",
  defaultLocalization: "en",
  platforms: [
    .iOS(.v17),
    .macOS(.v14),
    .watchOS(.v10),
  ],
  products: [
    .library(name: "NotiCore", targets: ["NotiCore"]),
  ],
  targets: [
    .target(
      name: "NotiCore",
      path: "Sources/NotiCore",
      // Fonts/ (THEME slice) and Localizable.xcstrings end up in Bundle.module.
      resources: [.process("Resources")]
    ),
    .testTarget(
      name: "NotiCoreTests",
      dependencies: ["NotiCore"],
      path: "Tests/NotiCoreTests",
      // A real schema v1 database, written by the v1 code (docs/CONTRACT-RICH.md, migration test).
      resources: [.copy("Fixtures")]
    ),
  ],
  swiftLanguageModes: [.v6]
)
