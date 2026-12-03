// swift-tools-version: 6.2
/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 声明 LedgerCore 本地 Swift Package 和测试目标。
*/
import PackageDescription

let package = Package(
    name: "LedgerCore",
    platforms: [
        .iOS(.v26),
        .macOS(.v14)
    ],
    products: [
        .library(name: "LedgerCore", targets: ["LedgerCore"])
    ],
    targets: [
        .target(
            name: "LedgerCore",
            path: "Sources/LedgerCore"
        ),
        .testTarget(
            name: "LedgerCoreTests",
            dependencies: ["LedgerCore"],
            path: "Tests/LedgerCoreTests"
        )
    ]
)
