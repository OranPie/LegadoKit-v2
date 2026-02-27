// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LegadoKit",
    platforms: [
        .iOS(.v16),
        .watchOS(.v9),
        .macOS(.v13),
        .tvOS(.v16),
    ],
    products: [
        .library(name: "LegadoKit", targets: ["LegadoKit"]),
        .executable(name: "legado-cui", targets: ["LegadoCUI"]),
        .executable(name: "legado-cli", targets: ["LegadoCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/scinfu/SwiftSoup.git", from: "2.7.0"),
        .package(url: "https://github.com/KittyMac/Sextant.git", from: "0.4.0"),
        .package(url: "https://github.com/krzyzanowskim/CryptoSwift.git", from: "1.8.0"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.21.0"),
    ],
    targets: [
        .systemLibrary(
            name: "Clibxml2",
            path: "Sources/Clibxml2",
            pkgConfig: "libxml-2.0",
            providers: [
                .apt(["libxml2-dev"]),
                .brew(["libxml2"]),
            ]
        ),
        .target(
            name: "Fuzi",
            dependencies: ["Clibxml2"],
            path: "Sources/Fuzi",
            swiftSettings: [
                .unsafeFlags(["-suppress-warnings"]),
            ]
        ),
        .target(
            name: "CQuickJS",
            path: "Sources/CQuickJS",
            publicHeadersPath: "include",
            cSettings: [
                .define("CONFIG_VERSION", to: "\"2025-04-26\""),
                .define("_GNU_SOURCE", .when(platforms: [.linux])),
                .unsafeFlags(["-w"]),
            ]
        ),
        .target(
            name: "LegadoKit",
            dependencies: [
                "CQuickJS",
                "Fuzi",
                "SwiftSoup",
                "Sextant",
                "CryptoSwift",
                .product(
                    name: "GRDB",
                    package: "GRDB.swift",
                    condition: .when(platforms: [.iOS, .macOS, .tvOS, .watchOS])
                ),
                .product(
                    name: "AsyncHTTPClient",
                    package: "async-http-client",
                    condition: .when(platforms: [.linux])
                ),
            ]
        ),
        .executableTarget(
            name: "LegadoCUI",
            dependencies: ["LegadoKit"]
        ),
        .executableTarget(
            name: "LegadoCLI",
            dependencies: ["LegadoKit"]
        ),
        .testTarget(
            name: "LegadoKitTests",
            dependencies: ["LegadoKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
