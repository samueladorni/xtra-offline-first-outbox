// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "OfflineFirstOutbox",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "LogbookKit", targets: ["LogbookDomain", "LogbookData", "LogbookPresentation"]),
    ],
    targets: [
        .target(name: "LogbookDomain"),
        .target(name: "LogbookData", dependencies: ["LogbookDomain"]),
        .target(
            name: "LogbookPresentation",
            dependencies: ["LogbookDomain"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "LogbookTests",
            dependencies: ["LogbookDomain", "LogbookData", "LogbookPresentation"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
