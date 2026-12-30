// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TabletPen",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "TabletPen")
    ]
)
