// swift-tools-version: 5.9

import PackageDescription

// Swift Package Manager only: the Kodif Chat iOS SDK isn't on CocoaPods, whose trunk no longer takes new pods.
let package = Package(
    name: "kodif_chat",
    platforms: [
        .iOS("15.0"),
    ],
    products: [
        .library(name: "kodif-chat", targets: ["kodif_chat"]),
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        .package(url: "https://github.com/InvisibleCommerce/kodif-chat-mobile-sdk", from: "0.2.0"),
    ],
    targets: [
        .target(
            name: "kodif_chat",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "KodifChat", package: "kodif-chat-mobile-sdk"),
            ]
        ),
    ]
)
