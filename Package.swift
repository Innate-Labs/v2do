// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "V2Do",
    platforms: [
        // SpeechAnalyzer（本地听写新 API）需要 macOS 26
        .macOS(.v26)
    ],
    targets: [
        .executableTarget(
            name: "V2Do",
            path: "Sources",
            swiftSettings: [
                // 先用 Swift 5 语言模式，避免严格并发检查拖慢 MVP 迭代
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
