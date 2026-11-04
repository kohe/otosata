import AVFoundation

enum InputCaptureFormat {
    /// Changing CurrentDevice can leave the node's output format cached for the
    /// previous device. Set the tap explicitly from the new hardware input format.
    static func make(sampleRate: Double, channels: AVAudioChannelCount) throws -> AVAudioFormat {
        guard sampleRate.isFinite, sampleRate > 0, channels > 0,
              let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels) else {
            throw InvalidFormat()
        }
        return format
    }

    struct InvalidFormat: LocalizedError {
        var errorDescription: String? { "マイクから有効な入力形式を取得できませんでした。" }
    }
}

enum AudioInputErrorDescription {
    static func describe(_ error: Error, deviceName: String, stage: String, format: AVAudioFormat? = nil) -> String {
        let error = error as NSError
        var text = "マイク：\(deviceName)\n失敗した処理：\(stage)\nエラー：\(error.code)（\(error.domain)）\n\(error.localizedDescription)"
        if let format {
            text += "\n入力形式：\(Int(format.sampleRate)) Hz / \(format.channelCount) ch / Float32"
        }
        return text
    }
}
