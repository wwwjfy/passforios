// swift-tools-version:6.0

import PackageDescription

let package = Package(
    name: "PassPackages",
    platforms: [
        .iOS("27.0"),
    ],
    products: [
        .library(name: "PassCore", targets: ["PassCore"]),
        .library(name: "PassCrypto", targets: ["PassCrypto"]),
        .library(name: "PassGit", targets: ["PassGit"]),
        .library(name: "PassTestKeys", targets: ["PassTestKeys"]),
    ],
    dependencies: [
        .package(url: "https://github.com/mattrubin/Base32", branch: "1.1.2+spm"),
        .package(url: "https://github.com/mssun/OneTimePassword", revision: "8d59e4abba762d0f1e9aed161081f7b3fe21daa0"),
        .package(url: "https://github.com/krzyzanowskim/ObjectivePGP", from: "0.99.2"),
        .package(url: "https://github.com/Yubico/yubikit-ios.git", from: "4.7.0"),
        .package(url: "https://github.com/SimplyDanny/objective-git-swift-package", branch: "0.18-passforios"),
    ],
    targets: [
        .target(
            name: "PassCore",
            dependencies: ["Base32", "OneTimePassword"],
            resources: [.copy("Resources/eff_long_wordlist.txt"), .copy("Resources/eff_short_wordlist.txt")]
        ),
        .target(
            name: "PassCrypto",
            dependencies: [
                "PassCore",
                "PassCryptoObjC",
                "Gopenpgp",
                "ObjectivePGP",
                .product(name: "YubiKit", package: "yubikit-ios"),
            ]
        ),
        .target(name: "PassCryptoObjC"),
        .target(
            name: "PassGit",
            dependencies: ["PassCore", .product(name: "ObjectiveGit", package: "objective-git-swift-package")]
        ),
        .binaryTarget(name: "Gopenpgp", path: "../go/dist/Gopenpgp.xcframework"),
        .target(name: "PassTestKeys", path: "Tests/PassTestKeys"),
        .testTarget(
            name: "PassCoreTests",
            dependencies: ["PassCore", "Base32", "OneTimePassword"]
        ),
        .testTarget(
            name: "PassCryptoTests",
            dependencies: ["PassCrypto", "PassTestKeys", "Gopenpgp", "ObjectivePGP", .product(name: "YubiKit", package: "yubikit-ios")]
        ),
        .testTarget(
            name: "PassGitTests",
            dependencies: ["PassGit", "PassCore", .product(name: "ObjectiveGit", package: "objective-git-swift-package")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
