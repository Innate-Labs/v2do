import Foundation
import AVFoundation
import Speech

enum TranscribeError: LocalizedError {
    case localeNotSupported
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .localeNotSupported: return "系统听写不支持中文（zh-CN），请在系统设置检查语言资源"
        case .emptyResult: return "没有识别到任何语音内容"
        }
    }
}

/// 本地语音转文字：macOS 26 SpeechAnalyzer / SpeechTranscriber（完全离线）
final class Transcriber {
    private let locale = Locale(identifier: "zh-CN")

    /// 转写音频文件，返回纯文本
    func transcribe(fileURL: URL) async throws -> String {
        // 确认 locale 支持
        let supported = await SpeechTranscriber.supportedLocales
        guard supported.contains(where: {
            $0.identifier(.bcp47) == locale.identifier(.bcp47)
        }) else {
            throw TranscribeError.localeNotSupported
        }

        let transcriber = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [],
            attributeOptions: []
        )

        // 首次使用时下载语言模型资源（之后是空操作）
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let audioFile = try AVAudioFile(forReading: fileURL)

        // 先挂上结果收集，再喂音频（results 是 AsyncSequence）
        async let collected: String = {
            var text = ""
            for try await result in transcriber.results {
                text += String(result.text.characters)
            }
            return text
        }()

        if let lastSample = try await analyzer.analyzeSequence(from: audioFile) {
            try await analyzer.finalizeAndFinish(through: lastSample)
        } else {
            await analyzer.cancelAndFinishNow()
        }

        let text = (try await collected).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw TranscribeError.emptyResult }
        return text
    }
}
