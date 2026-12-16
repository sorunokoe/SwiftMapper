// swift-tools-version: 6.0
import CompilerPluginSupport
import PackageDescription

let package = Package(
    name: "SwiftMapper",
    platforms: [.macOS(.v10_15), .iOS(.v13), .tvOS(.v13), .watchOS(.v6), .macCatalyst(.v13)],
    products: [
        .library(name: "SwiftMapper", targets: ["SwiftMapper"]),
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-syntax.git", "600.0.0"..<"700.0.0"),
    ],
    targets: [
        .macro(
            name: "SwiftMapperMacros",
            dependencies: [
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "SwiftSyntaxBuilder", package: "swift-syntax"),
            ]
        ),
        .target(name: "SwiftMapper", dependencies: ["SwiftMapperMacros"]),
        // `swift run -c release Bench`. Not part of the library product.
        .executableTarget(name: "Bench", dependencies: ["SwiftMapper"]),
        .testTarget(
            name: "SwiftMapperTests",
            dependencies: [
                "SwiftMapper",
                "SwiftMapperMacros",
                .product(name: "SwiftSyntaxMacrosTestSupport", package: "swift-syntax"),
            ]
        ),
    ]
)
