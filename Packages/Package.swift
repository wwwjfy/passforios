// swift-tools-version:6.0

import PackageDescription

let package = Package(
    name: "PassPackages",
    platforms: [
        .iOS("27.0"),
    ],
    products: [
        .library(name: "PassCore", targets: ["PassCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/mattrubin/Base32", branch: "1.1.2+spm"),
        .package(url: "https://github.com/mssun/OneTimePassword", revision: "8d59e4abba762d0f1e9aed161081f7b3fe21daa0"),
    ],
    targets: [
        .target(
            name: "PassCore",
            dependencies: ["Base32", "OneTimePassword"],
            resources: [.copy("Resources/eff_long_wordlist.txt"), .copy("Resources/eff_short_wordlist.txt")]
        ),
        .testTarget(
            name: "PassCoreTests",
            dependencies: ["PassCore", "Base32", "OneTimePassword"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
