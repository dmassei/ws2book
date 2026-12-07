// swift-tools-version:6.1
import PackageDescription

let package = Package(
    name: "ws2book",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ws2book",
            path: "Sources/ws2book"
            // Sin dependencias externas: usa SQLite3 y Vision del sistema.
            // Binario único, apto para launchd.
        )
    ]
)
