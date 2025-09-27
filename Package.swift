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
            ]
        ),
        .testTarget(
            name: "NPlusOneTutorTests",
            dependencies: ["NPlusOneTutor"]
        )
    ]
)
