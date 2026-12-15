// swift-tools-version: 6.0
import PackageDescription

// Read by React Native's SwiftPM autolinking (react-native 0.87 and later), which resolves the two React Native
// packages relative to build/generated/autolinking/libs/CylCurlNetworkingReactNative in the app.
let package = Package(
    name: "CylCurlNetworkingReactNative",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "CylCurlNetworkingReactNative", targets: ["CylCurlNetworkingReactNative", "CylCurlNetworkingReactNativeRegistration"]),
    ],
    dependencies: [
        .package(name: "ReactNative", path: "../../../../xcframeworks"),
        .package(name: "React-GeneratedCode", path: "../../../ios"),
        .package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", exact: "0.3.0"),
    ],
    targets: [
        .target(
            name: "CylCurlNetworkingReactNative",
            dependencies: [
                .product(name: "ReactHeaders", package: "ReactNative"),
                .product(name: "ReactNativeHeaders", package: "ReactNative"),
                .product(name: "CYLCronet", package: "CYLCURLNetworking"),
            ],
            path: "Swift",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // The one Objective-C file: React Native registers a Swift module only through its macros, and SwiftPM does
        // not mix languages in one target. It depends on the Swift target for the class it extends, never back.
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
    ]
)
