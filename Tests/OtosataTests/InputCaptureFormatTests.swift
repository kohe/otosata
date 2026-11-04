import AVFoundation
import XCTest
@testable import Otosata

final class InputCaptureFormatTests: XCTestCase {
    func testTapMatchesHardwareWhenSwitchingFromStereo48kToMono16k() throws {
        let previous = try InputCaptureFormat.make(sampleRate: 48000, channels: 2)
        let next = try InputCaptureFormat.make(sampleRate: 16000, channels: 1)
        XCTAssertEqual(previous.channelCount, 2)
        XCTAssertEqual(next.sampleRate, 16000)
        XCTAssertEqual(next.channelCount, 1)
        XCTAssertEqual(next.commonFormat, .pcmFormatFloat32)
        XCTAssertFalse(next.isInterleaved)
    }

    func testMono44100AndStereo48000StayAtTheirNativeRate() throws {
        for (rate, channels) in [(44100.0, 1), (48000.0, 2)] {
            let format = try InputCaptureFormat.make(sampleRate: rate, channels: AVAudioChannelCount(channels))
            XCTAssertEqual(format.sampleRate, rate)
            XCTAssertEqual(format.channelCount, AVAudioChannelCount(channels))
        }
    }

    func testUnavailableHardwareFormatsAreRejectedBeforeInstallingATap() {
        for rate in [Double.nan, .infinity, 0, -1] {
            XCTAssertThrowsError(try InputCaptureFormat.make(sampleRate: rate, channels: 1))
        }
        XCTAssertThrowsError(try InputCaptureFormat.make(sampleRate: 48000, channels: 0))
    }

    func testErrorDetailsIncludeTheFullCodeDeviceStageAndFormat() throws {
        let format = try InputCaptureFormat.make(sampleRate: 16000, channels: 1)
        let error = NSError(domain: "com.apple.coreaudio.avfaudio", code: -10868)
        let text = AudioInputErrorDescription.describe(error, deviceName: "テストマイク", stage: "音声エンジンの起動", format: format)
        for value in ["テストマイク", "-10868", "com.apple.coreaudio.avfaudio", "音声エンジンの起動", "16000 Hz / 1 ch"] {
            XCTAssertTrue(text.contains(value))
        }
    }
}
