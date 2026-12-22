// swift-tools-version:6.0

import PackageDescription

let package = Package(
    name: "BuildTools",
    targets: [
        .binaryTarget(
            name: "SwiftFormatBinary",
            url: "https://github.com/nicklockwood/SwiftFormat/releases/download/0.64.8/swiftformat.artifactbundle.zip",
            checksum: "f1facdc9efbeb9cad2af7e91836178ca9854f909e86347385b263cd85ab44c3b"
        ),
    ]
)
