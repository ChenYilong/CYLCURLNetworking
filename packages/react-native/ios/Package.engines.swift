// swift-tools-version: 6.1
// UNVERIFIED. The same package as Package.swift plus the CylHttpClient bridge. To use it, copy this file over
// Package.swift in a checkout of this package (the engines are not in release 0.3.0: pin a commit of master).
// Choose the engine with the CYLCURLNetworking trait: `libcurl` (default) or `Cronet`.
import PackageDescription

let package = Package(
    name: "CylCurlNetworkingReactNative",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "CylCurlNetworkingReactNative", targets: ["CylCurlNetworkingReactNative", "CylCurlNetworkingReactNativeRegistration", "CylCurlNetworkingReactNativeEnginesRegistration"]),
    ],
    dependencies: [
        .package(name: "ReactNative", path: "../../../../xcframeworks"),
        .package(name: "React-GeneratedCode", path: "../../../ios"),
        // Replace the revision with the commit you tested; add `traits: ["Cronet"]` for Cronet.
        .package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", revision: "d614282db1c59812d82575ec76bb55d382e515ef"),
    ],
    targets: [
        .target(
            name: "CylCurlNetworkingReactNative",
            dependencies: [
                .product(name: "ReactHeaders", package: "ReactNative"),
                .product(name: "ReactNativeHeaders", package: "ReactNative"),
                .product(name: "CYLCronet", package: "CYLCURLNetworking"),
                .product(name: "CYLNetworkEngine", package: "CYLCURLNetworking"),
            ],
            path: "Swift",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "CylCurlNetworkingReactNativeEngines",
            dependencies: [
                .product(name: "ReactHeaders", package: "ReactNative"),
                .product(name: "ReactNativeHeaders", package: "ReactNative"),
                .product(name: "CYLNetworkEngine", package: "CYLCURLNetworking"),
            ],
            path: "Engines/Swift",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "CylCurlNetworkingReactNativeRegistration",
            dependencies: [
                "CylCurlNetworkingReactNative",
                .product(name: "ReactHeaders", package: "ReactNative"),
                .product(name: "ReactNativeHeaders", package: "ReactNative"),
                .product(name: "ReactNativeDependenciesHeaders", package: "ReactNative"),
                .product(name: "ReactAppHeaders", package: "React-GeneratedCode"),
            ],
            path: "ObjC",
            publicHeadersPath: "."
        ),
        .target(
            name: "CylCurlNetworkingReactNativeEnginesRegistration",
            dependencies: [
                "CylCurlNetworkingReactNativeEngines",
                .product(name: "ReactHeaders", package: "ReactNative"),
                .product(name: "ReactNativeHeaders", package: "ReactNative"),
                .product(name: "ReactNativeDependenciesHeaders", package: "ReactNative"),
                .product(name: "ReactAppHeaders", package: "React-GeneratedCode"),
            ],
            path: "Engines/ObjC",
            publicHeadersPath: "."
        ),
    ]
)
