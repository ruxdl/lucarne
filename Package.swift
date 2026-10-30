// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Lucarne",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", .upToNextMajor(from: "1.2.0"))
    ],
    targets: [
        .executableTarget(
            name: "Lucarne",
            dependencies: [.product(name: "SwiftTerm", package: "SwiftTerm")],
            path: "Sources/Lucarne"
        )
    ]
)
