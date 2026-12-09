// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Krylo",
    // macOS 15 for Translation.framework, which the translate tab runs on.
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Krylo", targets: ["Krylo"])
    ],
    targets: [
        .executableTarget(
            name: "Krylo",
            path: "Sources/Krylo",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // Только чистые сторы — разбор файла, дедупликация, порядок. Панель
        // сюда не входит и не должна: вырез, наведение и раскладка рельса
        // проверяются глазами, а тест на них врал бы чаще, чем ловил (#65).
        .testTarget(
            name: "KryloTests",
            dependencies: ["Krylo"],
            path: "Tests/KryloTests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
