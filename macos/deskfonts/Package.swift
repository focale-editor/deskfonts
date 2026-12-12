// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "deskfonts",
    platforms: [.macOS("12.0")],
    products: [.library(name: "deskfonts", targets: ["deskfonts"])],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "deskfonts",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            linkerSettings: [.linkedFramework("CoreText")]
        )
    ]
)
