// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BitMatch",
    // Core Audio only reports which apps are playing from macOS 14.2 on.
    platforms: [.macOS("14.2")],
    targets: [
        .binaryTarget(name: "Sparkle",
                      url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip",
                      checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"),
        .executableTarget(name: "BitMatch", dependencies: ["Sparkle"], path: "Sources/BitMatch",
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                                                        "-Xlinker", "-rpath", "-Xlinker", "@executable_path"])])
    ]
)
