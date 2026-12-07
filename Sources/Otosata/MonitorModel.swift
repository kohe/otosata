import AppKit
import AVFoundation
import CoreAudio
import OtosataCore
import SwiftUI

@MainActor
final class MonitorModel: ObservableObject {
    enum Status: Equatable {
        case paused, requesting, starting, monitoring, warning, denied, unavailable, failed, sleeping

        var title: String {
            switch self {
            case .paused: return "一時停止中"
            case .requesting: return "マイクの許可を確認中"
            case .starting: return "マイクに接続中"
            case .monitoring: return "マイク監視中"
            case .warning: return "基準より大きな音"
            case .denied: return "マイクの使用が許可されていません"
            case .unavailable: return "入力マイクが見つかりません"
            case .failed: return "マイク入力を開始できません"
            case .sleeping: return "スリープ中・監視待機"
            }
        }
        var symbol: String {
            switch self {
            case .paused, .sleeping: return "pause.circle"
            case .requesting, .starting: return "hourglass"
            case .monitoring: return "waveform"
            case .warning: return "waveform"
            case .denied: return "mic.slash"
            case .unavailable, .failed: return "exclamationmark.circle"
            }
        }
        var menuText: String {
            if self == .monitoring || self == .warning { return "監視中" }
            switch self {
            case .paused: return "停止"
            case .denied, .failed, .unavailable: return "要確認"
            default: return "待機"
            }
        }
    }

    @Published private(set) var status: Status = .paused
    @Published private(set) var wantsMonitoring = false
    @Published private(set) var dbfs = VolumeLevel.floorDBFS
    @Published private(set) var rms = 0.0
    @Published private(set) var progress = 0.0
    @Published private(set) var centroidHz: Double?
    @Published private(set) var deviceName = "システムの標準入力"
    @Published private(set) var errorDetail: String?
    @Published private(set) var inputIsSilent = false
    @Published private(set) var inputDevices: [InputDevice] = []
    @Published private(set) var selectedInputName = "選択したマイク"
    @Published var selectedInputUID: String {
        didSet {
            guard selectedInputUID != oldValue else { return }
            defaults.set(selectedInputUID, forKey: "inputDeviceUID")
            inputHealth = AudioInputHealth()
            refreshInputDevices()
            if wantsMonitoring { scheduleRestart() }
        }
    }
    var selectedInputMissing: Bool {
        !selectedInputUID.isEmpty && !inputDevices.contains { $0.uid == selectedInputUID }
    }
    @Published var showsMenuBarTint: Bool {
        didSet {
            defaults.set(showsMenuBarTint, forKey: "showsMenuBarTint")
            updateOverlay()
        }
    }
    @Published var showsMenuBarBackground: Bool {
        didSet {
            defaults.set(showsMenuBarBackground, forKey: "showsMenuBarBackground")
            updateOverlay()
        }
    }
    @Published var showsInFullScreen: Bool {
        didSet {
            defaults.set(showsInFullScreen, forKey: "showsInFullScreen")
            updateOverlay()
        }
    }
    @Published var menuBarOpacityPercent: Int {
        didSet {
            defaults.set(menuBarOpacityPercent, forKey: "menuBarOpacityPercent")
            updateOverlay()
        }
    }
    var showsAnyMenuBarColor: Bool { showsMenuBarTint || showsMenuBarBackground }
    @Published var theme: DisplayTheme {
        didSet {
            defaults.set(theme.rawValue, forKey: "displayTheme")
            updateOverlay()
        }
    }
    @Published var soundDisplayMode: SoundDisplayMode {
        didSet {
            defaults.set(soundDisplayMode.rawValue, forKey: "soundDisplayMode")
            updateOverlay()
        }
    }
    @Published private(set) var visibleBands = SoundBands()
    @Published private(set) var isPreviewingTint = false
    @Published var sensitivityDB: Double { didSet { settingsChanged() } }
    @Published private(set) var backgroundDBFS: Double?
    @Published private(set) var customBaselineDBFS: Double?
    @Published private(set) var usesCustomBaseline = false
    @Published private(set) var backgroundProgress = 0.0
    @Published private(set) var increaseDB = 0.0
    @Published private(set) var inputActivity = 0.0
    @Published private(set) var displayActivity = 0.0
    @Published private(set) var previewActivity = 0.0
    @Published private(set) var previewInputActivity = 0.0
    @Published private(set) var previewIncreaseDB = 0.0
    @Published var duration: Double { didSet { settingsChanged() } }

    private let defaults: UserDefaults
    private let overlay = MenuBarOverlay()
    private var previewTask: Task<Void, Never>?
    private var timeline = SoundTimeline()
    private var bandTimeline = BandTimeline()
    private var previewBands: BandTimeline?
    private var background = AmbientChangeDetector()
    private var previewTimeline: SoundTimeline?
    private var lastVisualUpdate: TimeInterval = 0
    private var engine: AVAudioEngine?
    private var mailbox: AudioMailbox?
    private var activeInputDeviceID: AudioDeviceID?
    private var activeCaptureFormat: AVAudioFormat?
    private var inputHealth = AudioInputHealth()
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var hardwareListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var retryAt: TimeInterval = 0
    private var startedAt: TimeInterval = 0
    private var indicator = WarningIndicator()
    private var sleeping = false
    private var permissionPending = false
    private var restartTask: Task<Void, Never>?

    var effectiveThresholdDBFS: Double { background.activationThresholdDBFS(marginDB: sensitivityDB) }
    var settings: MonitorSettings { MonitorSettings(thresholdDBFS: effectiveThresholdDBFS, requiredDuration: duration) }
    var isLearningBackground: Bool { hasLevel && backgroundDBFS == nil && !isPreviewingTint }
    private var selectedBaselineDBFS: Double {
        usesCustomBaseline ? customBaselineDBFS ?? AmbientChangeDetector.defaultBaselineDBFS : AmbientChangeDetector.defaultBaselineDBFS
    }
    var visibleActivity: Double { isPreviewingTint ? previewActivity : displayActivity }
    var visibleIncreaseDB: Double { isPreviewingTint ? previewIncreaseDB : increaseDB }
    var hasSalientInput: Bool { (isPreviewingTint ? previewInputActivity : inputActivity) > 0 }
    var hasLevel: Bool { status == .monitoring || status == .warning }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selectedInputUID = defaults.string(forKey: "inputDeviceUID") ?? ""
        selectedInputName = defaults.string(forKey: "inputDeviceName") ?? "選択したマイク"
        let savedDisplay = defaults.object(forKey: "showsMenuBarTint") as? Bool ?? true
        showsMenuBarTint = savedDisplay
        showsMenuBarBackground = defaults.object(forKey: "showsMenuBarBackground") as? Bool ?? savedDisplay
        showsInFullScreen = defaults.bool(forKey: "showsInFullScreen")
        let savedOpacity = defaults.object(forKey: "menuBarOpacityPercent") as? Int ?? 30
        let boundedOpacity = min(100, max(10, savedOpacity))
        menuBarOpacityPercent = Int((Double(boundedOpacity) / 10).rounded()) * 10
        soundDisplayMode = SoundDisplayMode(rawValue: defaults.string(forKey: "soundDisplayMode") ?? "") ?? .frequency
        theme = DisplayTheme(rawValue: defaults.string(forKey: "displayTheme") ?? "") ?? .color
        let savedSensitivity = defaults.object(forKey: "sensitivityMarginDB") as? Double ?? 6
        sensitivityDB = savedSensitivity.isFinite ? min(20, max(3, savedSensitivity)) : 6
        let saved = MonitorSettings(requiredDuration: defaults.object(forKey: "requiredDuration") as? Double ?? 0.5)
        duration = saved.requiredDuration
        let savedBaseline = defaults.object(forKey: "customBaselineDBFS") as? Double
        customBaselineDBFS = savedBaseline.flatMap { $0.isFinite && (-85...0).contains($0) ? $0 : nil }
        usesCustomBaseline = customBaselineDBFS != nil && defaults.bool(forKey: "usesCustomBaseline")
        let reference = usesCustomBaseline ? customBaselineDBFS! : AmbientChangeDetector.defaultBaselineDBFS
        background = AmbientChangeDetector(baselineDBFS: reference)
        backgroundDBFS = reference
        backgroundProgress = 1
        refreshInputDevices()
        installObservers()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.poll() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func refreshInputDevices() {
        let devices = InputDevice.available()
        if inputDevices != devices { inputDevices = devices }
        if let selected = devices.first(where: { $0.uid == selectedInputUID }), selectedInputName != selected.name {
            selectedInputName = selected.name
            defaults.set(selected.name, forKey: "inputDeviceName")
        }
        if let active = devices.first(where: { $0.id == activeInputDeviceID }) {
            deviceName = active.name
        } else if !wantsMonitoring {
            deviceName = selectedInputUID.isEmpty
                ? "標準入力：\(InputDevice.current()?.name ?? "未接続")"
                : selectedInputName + (selectedInputMissing ? "（未接続）" : "")
        }
    }

    private func resolvedInputDevice() -> InputDevice? {
        InputDevice.resolve(uid: selectedInputUID, devices: inputDevices,
                            systemDefault: selectedInputUID.isEmpty ? InputDevice.current() : nil)
    }

    private func hardwareDidChange(defaultInputChanged: Bool) {
        refreshInputDevices()
        guard wantsMonitoring else { return }
        if defaultInputChanged && selectedInputUID.isEmpty,
           resolvedInputDevice()?.id != activeInputDeviceID {
            scheduleRestart()
            return
        }
        if let device = resolvedInputDevice(), activeInputDeviceID == device.id,
           let engine, engine.isRunning {
            // Recheck the actual unit after hardware changes, not every UI tick.
            let hardware = engine.inputNode.inputFormat(forBus: 0)
            if activeCaptureFormat?.sampleRate == hardware.sampleRate,
               activeCaptureFormat?.channelCount == hardware.channelCount,
               (try? device.verifyBinding(to: engine.inputNode)) != nil { return }
        }
        scheduleRestart()
    }

    private func updateOverlay() {
        visibleBands = (previewBands ?? bandTimeline).current
        guard showsAnyMenuBarColor else {
            overlay.hide()
            return
        }
        if let previewTimeline {
            overlay.show(current: previewTimeline.current, history: previewTimeline.history, revision: previewTimeline.revision, theme: theme,
                         showsHistory: showsMenuBarTint, showsBackground: showsMenuBarBackground, backgroundOpacity: Double(menuBarOpacityPercent) / 100, showsInFullScreen: showsInFullScreen,
                         bands: soundDisplayMode == .bands ? (previewBands ?? bandTimeline) : nil)
        } else if hasLevel {
            overlay.show(current: timeline.current, history: timeline.history, revision: timeline.revision, theme: theme,
                         showsHistory: showsMenuBarTint, showsBackground: showsMenuBarBackground, backgroundOpacity: Double(menuBarOpacityPercent) / 100, showsInFullScreen: showsInFullScreen,
                         bands: soundDisplayMode == .bands ? (previewBands ?? bandTimeline) : nil)
        } else {
            overlay.hide()
        }
    }

    func measureBackground() {
        guard hasLevel, !isPreviewingTint else { return }
        applyBaseline(nil)
    }

    func useStandardBaseline() {
        usesCustomBaseline = false
        defaults.set(false, forKey: "usesCustomBaseline")
        applyBaseline(selectedBaselineDBFS)
    }

    func useSavedBaseline() {
        guard customBaselineDBFS != nil else { return }
        usesCustomBaseline = true
        defaults.set(true, forKey: "usesCustomBaseline")
        applyBaseline(selectedBaselineDBFS)
    }

    private func applyBaseline(_ reference: Double?) {
        background.reset(baselineDBFS: reference)
        backgroundDBFS = reference
        backgroundProgress = reference == nil ? 0 : 1
        increaseDB = 0
        inputActivity = 0
        displayActivity = 0
        timeline.breakContinuity()
        bandTimeline.breakContinuity()
        visibleBands = SoundBands()
        mailbox?.updateSettings(settings)
        indicator.reset()
        progress = 0
        if status == .warning { status = .monitoring }
        if !isPreviewingTint { updateOverlay() }
    }

    private static func demoInput(at time: Double) -> (level: Double, frequency: Double) {
        let phase = time.truncatingRemainder(dividingBy: 12)
        if time >= 5, (2..<4).contains(phase) { return (-29, 250) }
        if time >= 5, (4..<6).contains(phase) { return (-29, 900) }
        if time >= 5, (8..<9.5).contains(phase) { return (-24, 4000) }
        return (-50 + 0.6 * sin(time * 1.7), 1500 + 700 * sin(time))
    }

    /// Synthetic feature values only: never captures or produces audio.
    func previewTint() {
        previewTask?.cancel()
        isPreviewingTint = true
        previewTask = Task { @MainActor [weak self] in
            var demo = SoundTimeline()
            var demoBands = BandTimeline()
            var reference = AmbientChangeDetector()
            guard let self else { return }
            for tick in 0..<600 {
                let time = Double(tick) * SoundTimeline.interval
                let input = Self.demoInput(at: time)
                reference.consume(dbfs: input.level, backgroundSample: input.level, now: time, marginDB: self.sensitivityDB)
                demo.consume(dbfs: input.level, centroidHz: input.frequency, now: time, activity: reference.activity)
                let phase = time.truncatingRemainder(dividingBy: 12)
                let bands = phase < 4 ? SoundBands(low: 1) : phase < 8 ? SoundBands(mid: 1) : SoundBands(low: 0.7, high: 0.7)
                demoBands.consume(bands, activity: reference.activity, now: time)
            }
            let start = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                guard elapsed < 12 else { break }
                let time = 60 + elapsed
                let input = Self.demoInput(at: time)
                reference.consume(dbfs: input.level, backgroundSample: input.level, now: time, marginDB: self.sensitivityDB)
                demo.consume(dbfs: input.level, centroidHz: input.frequency, now: time, activity: reference.activity)
                let phase = time.truncatingRemainder(dividingBy: 12)
                let bands = phase < 4 ? SoundBands(low: 1) : phase < 8 ? SoundBands(mid: 1) : SoundBands(low: 0.7, high: 0.7)
                demoBands.consume(bands, activity: reference.activity, now: time)
                self.previewTimeline = demo
                self.previewBands = demoBands
                self.previewActivity = demo.current.intensity
                self.previewInputActivity = reference.activity
                self.previewIncreaseDB = reference.increaseDB
                self.updateOverlay()
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard !Task.isCancelled else { return }
            self.previewTimeline = nil
            self.previewBands = nil
            self.previewActivity = 0
            self.previewInputActivity = 0
            self.previewIncreaseDB = 0
            self.isPreviewingTint = false
            self.updateOverlay()
        }
    }

    func toggleMonitoring() {
        if wantsMonitoring {
            wantsMonitoring = false
            restartTask?.cancel()
            stopEngine()
            status = .paused
        } else {
            wantsMonitoring = true
            inputHealth = AudioInputHealth()
            authorizeAndStart()
        }
    }

    func retry() {
        restartTask?.cancel()
        inputHealth = AudioInputHealth()
        stopEngine()
        if wantsMonitoring { authorizeAndStart() }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    private func authorizeAndStart() {
        guard wantsMonitoring, !sleeping, !permissionPending else { return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: startEngine()
        case .notDetermined:
            permissionPending = true
            status = .requesting
            NSApp.activate(ignoringOtherApps: true)
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.permissionPending = false
                    if self.wantsMonitoring { self.authorizeAndStart() }
                }
            }
        case .denied, .restricted:
            stopEngine()
            status = .denied
        @unknown default:
            stopEngine()
            status = .denied
        }
    }

    private func startEngine() {
        guard wantsMonitoring, !sleeping, engine == nil else { return }
        retryAt = ProcessInfo.processInfo.systemUptime + 3
        errorDetail = nil
        refreshInputDevices()
        guard let device = resolvedInputDevice() else {
            deviceName = selectedInputUID.isEmpty ? "入力マイクなし" : selectedInputName + "（未接続）"
            status = .unavailable
            if !selectedInputUID.isEmpty {
                errorDetail = "指定したマイク「\(selectedInputName)」の再接続を待っています。別のマイクを使う場合は「監視するマイク」で選び直してください。"
            }
            return
        }
        deviceName = device.name
        status = .starting
        let engine = AVAudioEngine()
        let input = engine.inputNode
        do {
            try device.bind(to: input)
        } catch {
            engine.stop()
            status = .failed
            errorDetail = AudioInputErrorDescription.describe(error, deviceName: device.name, stage: "マイクへの接続")
            return
        }
        let hardware = input.inputFormat(forBus: 0)
        let format: AVAudioFormat
        do {
            format = try InputCaptureFormat.make(sampleRate: hardware.sampleRate, channels: hardware.channelCount)
        } catch {
            engine.stop()
            status = .unavailable
            errorDetail = AudioInputErrorDescription.describe(error, deviceName: device.name, stage: "マイクの入力形式の確認")
            return
        }
        let mailbox = AudioMailbox(settings: settings)
        // Input only: no connection to the mixer/output, no recording or playback.
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, time in
            mailbox.consume(buffer, at: time)
        }
        var stage = "音声エンジンの起動"
        do {
            engine.prepare()
            try engine.start()
            stage = "使用中のマイクの確認"
            try device.verifyBinding(to: input)
            activeInputDeviceID = device.id
            activeCaptureFormat = format
            self.engine = engine
            self.mailbox = mailbox
            startedAt = ProcessInfo.processInfo.systemUptime
        } catch {
            input.removeTap(onBus: 0)
            engine.stop()
            status = .failed
            errorDetail = AudioInputErrorDescription.describe(error, deviceName: device.name, stage: stage, format: format)
        }
    }

    private func stopEngine() {
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            engine.reset()
        }
        engine = nil
        activeInputDeviceID = nil
        activeCaptureFormat = nil
        mailbox = nil
        inputIsSilent = false
        lastVisualUpdate = 0
        dbfs = VolumeLevel.floorDBFS
        rms = 0
        centroidHz = nil
        timeline.breakContinuity()
        bandTimeline.breakContinuity()
        visibleBands = SoundBands()
        background.reset(baselineDBFS: selectedBaselineDBFS)
        backgroundDBFS = selectedBaselineDBFS
        backgroundProgress = 1
        increaseDB = 0
        inputActivity = 0
        displayActivity = 0
        overlay.hide()
        progress = 0
        indicator.reset()
        errorDetail = nil
    }

    private func poll() {
        guard wantsMonitoring, !sleeping, !permissionPending else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            if status != .denied { authorizeAndStart() }
            return
        }
        guard let engine, let mailbox else {
            if now >= retryAt { authorizeAndStart() }
            return
        }
        let snapshot = mailbox.snapshot()
        let last = snapshot.lastUpdate > 0 ? snapshot.lastUpdate : startedAt
        guard engine.isRunning, now - last < 2 else {
            stopEngine()
            status = .failed
            errorDetail = "入力が途切れました。自動的に再接続します。"
            retryAt = now + 1
            return
        }
        guard snapshot.lastUpdate > 0 else { return }
        let health = inputHealth.evaluate(lastUpdate: snapshot.lastUpdate,
                                          lastNonzeroUpdate: snapshot.lastNonzeroUpdate,
                                          startedAt: startedAt, now: now)
        if health == .reconnect {
            scheduleRestart()
            return
        }
        if inputIsSilent != (health == .explainSilence) { inputIsSilent = health == .explainSilence }
        dbfs = snapshot.dbfs
        rms = snapshot.rms
        progress = snapshot.progress
        status = indicator.update(triggered: snapshot.warning, now: now) ? .warning : .monitoring
        centroidHz = snapshot.centroidHz
        if snapshot.lastUpdate != lastVisualUpdate {
            background.consume(dbfs: snapshot.visualDBFS, backgroundSample: snapshot.dbfs, now: now, marginDB: sensitivityDB)
            if backgroundDBFS != background.baselineDBFS {
                if let measured = background.baselineDBFS {
                    customBaselineDBFS = measured
                    usesCustomBaseline = true
                    defaults.set(measured, forKey: "customBaselineDBFS")
                    defaults.set(true, forKey: "usesCustomBaseline")
                }
                backgroundDBFS = background.baselineDBFS
                mailbox.updateSettings(settings)
            }
            if backgroundProgress != background.calibrationProgress { backgroundProgress = background.calibrationProgress }
            increaseDB = background.increaseDB
            inputActivity = background.activity
            timeline.consume(dbfs: snapshot.visualDBFS, centroidHz: snapshot.visualCentroidHz, now: now, activity: background.activity)
            bandTimeline.consume(snapshot.visualBands, activity: background.activity, now: now)
            displayActivity = timeline.current.intensity
            lastVisualUpdate = snapshot.lastUpdate
            if !isPreviewingTint { updateOverlay() }
        }
    }

    private func settingsChanged() {
        defaults.set(sensitivityDB, forKey: "sensitivityMarginDB")
        defaults.set(settings.requiredDuration, forKey: "requiredDuration")
        // Reset the warning interval without interrupting the microphone.
        mailbox?.updateSettings(settings)
        indicator.reset()
        progress = 0
        if status == .warning { status = .monitoring }
    }

    private func scheduleRestart() {
        guard wantsMonitoring, !sleeping else { return }
        stopEngine()
        status = .starting
        restartTask?.cancel()
        restartTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.authorizeAndStart()
        }
    }

    private func installObservers() {
        observers.append(NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] note in
            let changed = note.object as? AVAudioEngine
            Task { @MainActor [weak self] in
                guard let self, let current = self.engine, changed === current else { return }
                // Device binding can enqueue notifications delivered after start.
                // Check the live route and format rather than notification timing.
                let device = self.resolvedInputDevice()
                let matches = device.map { (try? $0.verifyBinding(to: current.inputNode)) != nil } ?? false
                let hardware = current.inputNode.inputFormat(forBus: 0)
                let formatMatches = self.activeCaptureFormat?.sampleRate == hardware.sampleRate
                    && self.activeCaptureFormat?.channelCount == hardware.channelCount
                guard AudioInputHealth.shouldRestartForConfigurationChange(
                    isRunning: current.isRunning, bindingMatches: matches, formatMatches: formatMatches
                ) else { return }
                self.scheduleRestart()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshInputDevices()
                self?.poll()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.stopEngine() }
        })
        for selector in [kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDevices] {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.hardwareDidChange(defaultInputChanged: selector == kAudioHardwarePropertyDefaultInputDevice)
                }
            }
            if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block) == noErr {
                hardwareListeners.append((address, block))
            }
        }
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.sleeping = true
                self.restartTask?.cancel()
                self.stopEngine()
                if self.wantsMonitoring { self.status = .sleeping }
            }
        })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sleeping = false
                self?.inputHealth = AudioInputHealth()
                self?.scheduleRestart()
            }
        })
    }

    deinit {
        timer?.invalidate()
        restartTask?.cancel()
        previewTask?.cancel()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        for (var address, block) in hardwareListeners {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
        }
    }
}
