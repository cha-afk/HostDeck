// swift-tools-version:5.9
import PackageDescription

// FreeRDP is built into ./vendor/freerdp by scripts/build-freerdp.sh.
let freerdp = Context.packageDirectory + "/vendor/freerdp"

let package = Package(
    name: "HostDeck",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.2.0"),
    ],
    targets: [
        .target(name: "HostDeckCore"),
        .target(
            name: "RDPBridge",
            cSettings: [.unsafeFlags(["-I\(freerdp)/include/freerdp3", "-I\(freerdp)/include/winpr3"])],
            linkerSettings: [
                .unsafeFlags(["-L\(freerdp)/lib", "-Xlinker", "-rpath", "-Xlinker", "\(freerdp)/lib"]),
                .linkedLibrary("freerdp-client3"), .linkedLibrary("freerdp3"), .linkedLibrary("winpr3"),
            ]
        ),
        .executableTarget(name: "HostDeck", dependencies: ["HostDeckCore", "RDPBridge", "SwiftTerm"]),
        .testTarget(name: "HostDeckCoreTests", dependencies: ["HostDeckCore"]),
        .testTarget(name: "RDPBridgeTests", dependencies: ["RDPBridge"]),
    ]
)
