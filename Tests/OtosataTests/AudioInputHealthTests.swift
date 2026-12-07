import AVFoundation
import XCTest
import OtosataCore
@testable import Otosata

final class AudioInputHealthTests: XCTestCase {
    func testZeroInputRetriesOnceAndDoesNotLoopAcrossEngineRecreation() {
        var health = AudioInputHealth()
        XCTAssertEqual(health.evaluate(lastUpdate: 14, lastNonzeroUpdate: 0, startedAt: 10, now: 14), .none)
        XCTAssertEqual(health.evaluate(lastUpdate: 15, lastNonzeroUpdate: 0, startedAt: 10, now: 15), .reconnect)
        // The replacement engine must get a grace period, without replenishing retries.
        XCTAssertEqual(health.evaluate(lastUpdate: 19, lastNonzeroUpdate: 0, startedAt: 16, now: 19), .none)
        for now in [21.0, 22, 60, 600] {
            XCTAssertEqual(health.evaluate(lastUpdate: now, lastNonzeroUpdate: 0, startedAt: 16, now: now), .explainSilence)
        }
    }

    func testNoBuffersAreHandledByTheExistingTimeoutRatherThanSilenceRecovery() {
        var health = AudioInputHealth()
        XCTAssertEqual(health.evaluate(lastUpdate: 0, lastNonzeroUpdate: 0, startedAt: 10, now: 30), .none)
    }

    func testRealSignalClearsNoticeWithoutReplenishingAutomaticRetries() {
        var health = AudioInputHealth()
        XCTAssertEqual(health.evaluate(lastUpdate: 15, lastNonzeroUpdate: 0, startedAt: 10, now: 15), .reconnect)
        XCTAssertEqual(health.evaluate(lastUpdate: 22, lastNonzeroUpdate: 22, startedAt: 16, now: 22), .none)
        XCTAssertEqual(health.evaluate(lastUpdate: 26, lastNonzeroUpdate: 22, startedAt: 16, now: 26), .none)
        XCTAssertEqual(health.evaluate(lastUpdate: 27, lastNonzeroUpdate: 22, startedAt: 16, now: 27), .explainSilence)
        XCTAssertEqual(health.evaluate(lastUpdate: 40, lastNonzeroUpdate: 0, startedAt: 28, now: 40), .explainSilence)
    }

    func testRepeatedDelayedStartupNotificationsDoNotRestartAHealthyEngine() {
        for _ in 0..<100 {
            XCTAssertFalse(AudioInputHealth.shouldRestartForConfigurationChange(
                isRunning: true, bindingMatches: true, formatMatches: true))
        }
    }

    func testStoppedEngineOrChangedDeviceOrFormatStillReconnects() {
        for state in [(false, true, true), (true, false, true), (true, true, false)] {
            XCTAssertTrue(AudioInputHealth.shouldRestartForConfigurationChange(
                isRunning: state.0, bindingMatches: state.1, formatMatches: state.2))
        }
    }

    func testMailboxDistinguishesNoBuffersFromDeliveredZeroBuffers() {
        let mailbox = AudioMailbox(settings: MonitorSettings())
        XCTAssertEqual(mailbox.snapshot().lastUpdate, 0)
        consume(0, into: mailbox, sampleTime: 0)
        let zero = mailbox.snapshot()
        XCTAssertGreaterThan(zero.lastUpdate, 0)
        XCTAssertEqual(zero.lastNonzeroUpdate, 0)
        XCTAssertEqual(zero.rms, 0)
    }

    func testMailboxPreservesQuietNonzeroSignalBetweenUIPolls() {
        let mailbox = AudioMailbox(settings: MonitorSettings())
        // Far below the display floor: still not exact digital silence.
        consume(0.00000001, into: mailbox, sampleTime: 0)
        let signal = mailbox.snapshot().lastNonzeroUpdate
        XCTAssertGreaterThan(signal, 0)
        consume(0, into: mailbox, sampleTime: 1024)
        let zero = mailbox.snapshot()
        XCTAssertEqual(zero.rms, 0)
        XCTAssertEqual(zero.lastNonzeroUpdate, signal)
        XCTAssertEqual(mailbox.snapshot().lastNonzeroUpdate, signal)
    }

    private func consume(_ sample: Float, into mailbox: AudioMailbox, sampleTime: AVAudioFramePosition) {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
        buffer.frameLength = 1024
        for index in 0..<1024 { buffer.floatChannelData![0][index] = sample }
        mailbox.consume(buffer, at: AVAudioTime(sampleTime: sampleTime, atRate: 48000))
    }
}
