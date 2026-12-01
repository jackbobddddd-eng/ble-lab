// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ble-lab",
    platforms: [.macOS(.v12)],
    products: [
        .executable(name: "ble-lab", targets: ["ble-lab"])
    ],
    targets: [
        .executableTarget(
            name: "ble-lab",
            path: "Sources/ble-lab"
        )
    ]
)
