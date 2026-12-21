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
        .library(name: "PassStorage", targets: ["PassStorage"]),
        .library(name: "PassServices", targets: ["PassServices"]),
        .library(name: "PassUI", targets: ["PassUI"]),
        .library(name: "PassTestKeys", targets: ["PassTestKeys"]),
    ],
    dependencies: [
        .package(url: "https://github.com/mattrubin/Base32", branch: "1.1.2+spm"),
        .package(url: "https://github.com/mssun/OneTimePassword", revision: "8d59e4abba762d0f1e9aed161081f7b3fe21daa0"),
        .package(url: "https://github.com/krzyzanowskim/ObjectivePGP", from: "0.99.2"),
        .package(url: "https://github.com/Yubico/yubikit-ios.git", from: "4.7.0"),
        .package(url: "https://github.com/SimplyDanny/objective-git-swift-package", branch: "0.18-passforios"),
        .package(url: "https://github.com/kishikawakatsumi/KeychainAccess", from: "4.2.2"),
        .package(url: "https://github.com/sunshinejr/SwiftyUserDefaults", from: "5.3.0"),
        .package(url: "https://github.com/apple/swift-collections.git", from: "1.6.0"),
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
                "PassStorage",
                "PassCryptoObjC",
                "Gopenpgp",
                "ObjectivePGP",
                .product(name: "YubiKit", package: "yubikit-ios"),
            ]
        ),
        .target(name: "PassCryptoObjC"),
        .target(
            name: "PassGit",
            dependencies: ["PassCore", "PassStorage", .product(name: "ObjectiveGit", package: "objective-git-swift-package")]
        ),
        .target(
            name: "PassStorage",
            dependencies: [
                "PassCore",
                "KeychainAccess",
                "SwiftyUserDefaults",
                .product(name: "DequeModule", package: "swift-collections"),
            ],
            resources: [.process("Resources/pass.xcdatamodeld")]
        ),
        .target(name: "PassServices", dependencies: ["PassCore", "PassCrypto", "PassGit", "PassStorage"]),
        .target(
            name: "PassUI",
            dependencies: ["PassCore", "PassCrypto", "PassServices", "PassStorage"],
            resources: [.process("Resources/Assets.xcassets")]
        ),
        .binaryTarget(name: "Gopenpgp", path: "../go/dist/Gopenpgp.xcframework"),
        .target(name: "PassTestKeys", path: "Tests/PassTestKeys"),
        .target(name: "PassTestSupport", dependencies: ["PassCore", "PassTestKeys"], path: "Tests/PassTestSupport"),
        .testTarget(
            name: "PassCoreTests",
            dependencies: ["PassCore", "Base32", "OneTimePassword"]
        ),
        .testTarget(
            name: "PassCryptoTests",
            dependencies: [
                "PassCrypto",
                "PassStorage",
                "PassTestKeys",
                "PassTestSupport",
                "Gopenpgp",
                "ObjectivePGP",
                .product(name: "YubiKit", package: "yubikit-ios"),
            ]
        ),
        .testTarget(
            name: "PassGitTests",
            dependencies: [
                "PassGit",
                "PassCore",
                "PassStorage",
                "PassTestSupport",
                .product(name: "ObjectiveGit", package: "objective-git-swift-package"),
            ]
        ),
        .testTarget(
            name: "PassServicesTests",
            dependencies: ["PassServices", "PassCore", "PassCrypto", "PassGit", "PassStorage", "PassTestKeys", "PassTestSupport"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "PassStorageTests",
            dependencies: ["PassStorage", "PassCore"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
