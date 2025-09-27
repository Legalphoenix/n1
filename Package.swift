// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NPlusOneTutor",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "NPlusOneTutor", targets: ["NPlusOneTutor"])
    ],
    targets: [
        .executableTarget(
            name: "NPlusOneTutor",
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .linkedFramework("NaturalLanguage")
            ]
        ),
        .testTarget(
            name: "NPlusOneTutorTests",
            dependencies: ["NPlusOneTutor"]
        )
    ]
)
