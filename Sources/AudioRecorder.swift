import AVFoundation

/// 麦克风录音器：AVAudioEngine tap → 临时 .caf 文件
final class AudioRecorder {
    private let engine = AVAudioEngine()
    private var file: AVAudioFile?
    private(set) var currentURL: URL?
    private(set) var startedAt: Date?

    /// 录音电平回调（0~1），用于 HUD 波形显示；在音频线程回调，UI 更新需自行切主线程
    var onLevel: ((Float) -> Void)?

    static func requestMicPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    func start() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("v2do-\(UUID().uuidString).caf")
        file = try AVAudioFile(forWriting: url, settings: format.settings)
        currentURL = url
        startedAt = Date()

        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            try? self.file?.write(from: buffer)
            self.onLevel?(Self.rmsLevel(of: buffer))
        }
        engine.prepare()
        try engine.start()
    }

    /// 停止录音，返回 (文件 URL, 录音时长)
    func stop() -> (url: URL, duration: TimeInterval)? {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        file = nil
        guard let url = currentURL, let started = startedAt else { return nil }
        let duration = Date().timeIntervalSince(started)
        currentURL = nil
        startedAt = nil
        return (url, duration)
    }

    /// 计算 buffer 的 RMS 电平并粗略映射到 0~1
    private static func rmsLevel(of buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData?[0] else { return 0 }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<frames { sum += data[i] * data[i] }
        let rms = sqrt(sum / Float(frames))
        // 人声 RMS 一般在 0.01~0.3，做个对数映射让小音量也可见
        let db = 20 * log10(max(rms, 1e-6))
        return max(0, min(1, (db + 50) / 50))
    }
}
