// swift-tools-version: 6.4
import PackageDescription

let strictSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .treatAllWarnings(as: .error),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility")
]

/// `AEMILSP_LOCAL=1` builds against the sibling checkouts `../aemi` and `../AemiJSON` instead of the pins, to work on a
/// change that spans them before the family's repin lands it.
let local = Context.environment["AEMILSP_LOCAL"] != nil

let collections: Package.Dependency = .package(
    url: "https://github.com/apple/swift-collections.git",
    "1.7.1" ..< "1.8.0"
)

let packageDependencies: [Package.Dependency] =
    local
    ? [.package(path: "../aemi"), .package(path: "../AemiJSON"), collections]
    : [
        .package(url: "https://github.com/g-cqd/Aemi.git", from: "0.1.14"),
        .package(url: "https://github.com/g-cqd/AemiJSON.git", from: "0.2.12"),
        collections
    ]

let package = Package(
    name: "AemiLSP",
    platforms: [.macOS(.v15), .iOS(.v18), .tvOS(.v18), .watchOS(.v11), .visionOS(.v2)],
    products: [
        .library(name: "AemiLSP", targets: ["AemiLSP"])
    ],
    dependencies: packageDependencies,
    targets: [
        .target(
            name: "AemiLSP",
            dependencies: [
                .product(name: "AemiKernel", package: "Aemi"),
                .product(name: "AemiText", package: "Aemi"),
                .product(name: "AemiIO", package: "Aemi"),
                .product(name: "AemiRuntime", package: "Aemi"),
                .product(name: "AemiJSON", package: "AemiJSON"),
                .product(name: "AemiJSONRPC", package: "AemiJSON"),
                .product(name: "OrderedCollections", package: "swift-collections")
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "AemiLSPTests",
            dependencies: [
                "AemiLSP",
                .product(name: "AemiKernel", package: "Aemi")
            ],
            swiftSettings: strictSettings
        )
    ]
)
