// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AetherApple",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "AetherWorkspace", targets: ["AetherWorkspace"]),
        .library(name: "AetherLocalML", targets: ["AetherLocalML"]),
    ],
    dependencies: [
        .package(url: "https://github.com/dambertmunoz/dm-swift-swiftui-liquid-glass", revision: "184938a056ef5546c105faef4a30ad58c6b0c1c5"),
        .package(url: "https://github.com/roberthein/Kinetics", revision: "d40356797fcd047287c69fb3521dff31e75ff619"),
        .package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.25.6"),
    ],
    targets: [
        .target(name: "AetherWorkspace", dependencies: [
            .product(name: "Kinetics", package: "Kinetics"),
            .product(name: "LiquidGlass", package: "dm-swift-swiftui-liquid-glass", condition: .when(platforms: [.iOS])),
        ]),
        .target(name: "AetherLocalML", dependencies: [.product(name: "MLX", package: "mlx-swift")]),
    ]
)
