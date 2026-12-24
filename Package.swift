// swift-tools-version:5.9
import PackageDescription

// libmpv and its dependencies are collected into .deps/lib by ./build.sh.
let deps = "\(Context.packageDirectory)/.deps/lib"

let package = Package(
    name: "NanoPlayer",
    platforms: [.macOS("15.0")],
    targets: [
        .target(name: "Cmpv"),
        .target(name: "NanoCore"),
        .executableTarget(
            name: "NanoPlayer",
            dependencies: ["Cmpv", "NanoCore"],
            linkerSettings: [
                .unsafeFlags(["\(deps)/libmpv.2.dylib",
                              "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .testTarget(name: "NanoCoreTests", dependencies: ["NanoCore"]),
        .testTarget(
            name: "NanoPlayerTests",
            dependencies: ["NanoPlayer"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", deps])]
        ),
    ],
    swiftLanguageVersions: [.v5]
)
