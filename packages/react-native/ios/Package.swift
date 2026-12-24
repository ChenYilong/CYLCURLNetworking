// swift-tools-version: 6.1
import PackageDescription

// Read by React Native's SwiftPM autolinking (react-native 0.87 and later), which resolves the two React Native
// packages relative to build/generated/autolinking/libs/CylCurlNetworkingReactNative in the app.
//
// The CylHttpClient bridge (createClient) is off by default. To build it, set the environment variable
// CYL_NETWORKING_ENGINES to `libcurl` or `cronet` (the engine of the CYLCURLNetworking package trait) in the shell that
// runs `react-native spm add` and xcodebuild; nothing in node_modules changes, so a reinstall keeps it. SwiftPM caches
// the evaluated manifest: after you change the variable, delete the app's DerivedData and `Package.resolved`.
// The engines are not in release 0.3.0, so with the variable set the package comes from a pinned commit of master
// (the merge of #29, #30 and #31 into the branch of PR #28: the engines, CYLBridgeClient, which only that branch has, and
// the host-mapping fix of PR #29).
let engines = Context.environment["CYL_NETWORKING_ENGINES"]?.lowercased() ?? ""
if !["", "libcurl", "cronet"].contains(engines) {
    fatalError("CYL_NETWORKING_ENGINES must be libcurl or cronet, not \(engines)")
}
let withEngines = !engines.isEmpty

let react: [Package.Dependency] = [
    .package(name: "ReactNative", path: "../../../../xcframeworks"),
    .package(name: "React-GeneratedCode", path: "../../../ios"),
]
let reactHeaders: [Target.Dependency] = [
    .product(name: "ReactHeaders", package: "ReactNative"),
    .product(name: "ReactNativeHeaders", package: "ReactNative"),
]
let registrationHeaders: [Target.Dependency] = reactHeaders + [
    .product(name: "ReactNativeDependenciesHeaders", package: "ReactNative"),
    .product(name: "ReactAppHeaders", package: "React-GeneratedCode"),
]

let package = Package(
    name: "CylCurlNetworkingReactNative",
    platforms: [.iOS(.v15)],
    products: [
        .library(
            name: "CylCurlNetworkingReactNative",
            targets: ["CylCurlNetworkingReactNative", "CylCurlNetworkingReactNativeRegistration"]
                + (withEngines ? ["CylCurlNetworkingReactNativeEnginesRegistration"] : [])),
    ],
    dependencies: react + [
        withEngines
            // Replace the revision with the commit you tested.
            ? .package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", revision: "bd8fc87e39d4d82e55985770e1bbb78dcbc2381d",
                       traits: [engines == "cronet" ? "Cronet" : "libcurl"])
            : .package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", exact: "0.3.0"),
    ],
    targets: [
        .target(
            name: "CylCurlNetworkingReactNative",
            dependencies: reactHeaders + [.product(name: "CYLCronet", package: "CYLCURLNetworking")],
            path: "Swift",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // The one Objective-C file: React Native registers a Swift module only through its macros, and SwiftPM does
        // not mix languages in one target. It depends on the Swift target for the class it extends, never back.
        .target(
            name: "CylCurlNetworkingReactNativeRegistration",
            dependencies: ["CylCurlNetworkingReactNative"] + registrationHeaders,
            path: "ObjC",
            publicHeadersPath: "."
        ),
    ] + (withEngines ? [
        .target(
            name: "CylCurlNetworkingReactNativeEngines",
            dependencies: reactHeaders + [
                .product(name: "CYLBridgeClient", package: "CYLCURLNetworking"),
            ],
            path: "Engines/Swift",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "CylCurlNetworkingReactNativeEnginesRegistration",
            dependencies: ["CylCurlNetworkingReactNativeEngines"] + registrationHeaders,
            path: "Engines/ObjC",
            publicHeadersPath: "."
        ),
    ] : [])
)
