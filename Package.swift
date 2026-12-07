// swift-tools-version:6.1
import PackageDescription

let package = Package(
    name: "whatsappdm",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "whatsappdm",
            path: "Sources/whatsappdm"
            // Sin dependencias externas: usa SQLite3 y Vision del sistema.
            // Binario único, apto para launchd.
        )
    ]
)
