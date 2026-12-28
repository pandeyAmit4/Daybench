// swift-tools-version: 6.0
import PackageDescription

// Optional SwiftPM manifest for Xcode, VS Code and SourceKit-LSP autocomplete / navigation.
// Production app bundles are still built with ./build.sh (no external dependencies).
let package = Package(
    name: "Daybench",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "Daybench", targets: ["Daybench"]),
    ],
    targets: [
        .executableTarget(
            name: "Daybench",
            path: "Sources",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ],
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
                .linkedFramework("AppIntents"),
                .linkedFramework("CoreImage"),
                .linkedFramework("IOKit"),
                .linkedFramework("Vision"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("QuickLookUI"),
                .linkedLibrary("sqlite3"),
            ]
        ),
    ]
)
