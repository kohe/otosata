import AppKit
import SwiftUI

struct MonitorView: View {
    @ObservedObject var model: MonitorModel
    @State private var showsDetails = false

    private var statusColor: Color {
        if model.theme == .grayscale { return model.hasLevel ? .primary : .secondary }
        return model.hasLevel ? .accentColor : .secondary
    }

    private var hasMeasuredLevel: Bool {
        model.isPreviewingTint || (model.hasLevel && !model.isLearningBackground)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Otosata").font(.title2.bold())
                Spacer()
                monitoringControl.disabled(model.status == .requesting)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Label(model.status.title, systemImage: model.status.symbol)
                            .font(.headline).foregroundStyle(statusColor).layoutPriority(1)
                        Spacer(minLength: 12)
                        if model.hasLevel {
                            Text(model.deviceName)
                                .font(.caption).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .help(model.deviceName)
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("音量メーター").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if model.isPreviewingTint { Text("デモ").font(.caption).foregroundStyle(.secondary) }
                            Text(hasMeasuredLevel ? String(format: "+%.1f dB", model.visibleIncreaseDB) : "— dB")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        SoundLevelMeter(increaseDB: model.visibleIncreaseDB, sensitivityDB: model.sensitivityDB,
                                        isActive: hasMeasuredLevel, isSalient: model.hasSalientInput, theme: model.theme)
                        Text("▼ 感度の設定位置").font(.caption2).foregroundStyle(.secondary)
                        Text(model.isPreviewingTint ? "小さな音は色を抑え、大きな音の時に色が出ます。"
                             : "設定した基準より大きい音を色で表示します。")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(model.isPreviewingTint ? "表示テスト中（マイクは使いません）"
                             : model.isLearningBackground ? "基準の音量を5秒測っています"
                             : model.usesCustomBaseline ? "保存した基準を使用"
                             : "標準の固定基準を使用")
                            .font(.caption).foregroundStyle(.secondary)
                        if model.isLearningBackground {
                            ProgressView(value: model.backgroundProgress).frame(height: 4)
                        }
                    }
                    if model.soundDisplayMode == .bands {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("音域別" + (model.isPreviewingTint ? "（デモ）" : "")).font(.caption)
                            bandMeter("高音", range: "2–12 kHz", value: model.visibleBands.high, hue: 1.0 / 12)
                            bandMeter("中音", range: "500 Hz–2 kHz", value: model.visibleBands.mid, hue: 1.0 / 3)
                            bandMeter("低音", range: "80–500 Hz", value: model.visibleBands.low, hue: 0.60)
                            Text("履歴は上から高音・中音・低音。右端が現在です。")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    if model.status == .denied {
                        Text("システム設定の「プライバシーとセキュリティ」→「マイク」でOtosataを許可してください。変更後に再起動が必要な場合があります。")
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                        Button("マイクのプライバシー設定を開く") { model.openPrivacySettings() }
                    }
                    if model.inputIsSilent {
                        Text("マイクから完全に無音のデータが続いています。入力マイクやミュートを確認してください。仮想入力では音声が流れていない場合もあります。")
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                        Button("マイクを再接続") { model.retry() }
                    }
                    if model.status == .unavailable || model.status == .failed {
                        Text(model.errorDetail ?? "入力マイクを確認してください。監視中は自動的に再接続を試みます。")
                            .font(.callout).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        if let errorDetail = model.errorDetail {
                            Button("エラー詳細をコピー") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(errorDetail, forType: .string)
                            }
                        }
                        Button("再接続") { model.retry() }
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("感度")
                            Spacer()
                            Text("基準より +\(model.sensitivityDB, specifier: "%.0f") dBで反応").monospacedDigit()
                        }
                        Slider(value: $model.sensitivityDB, in: 3 ... 20, step: 1) {
                            Text("感度、基準より何dB大きくなったら反応するか")
                        }.labelsHidden()
                        HStack {
                            Text("高感度 ＋3")
                            Spacer()
                            Text("低感度 ＋20")
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                    DisclosureGroup("入力の詳細", isExpanded: $showsDetails) {
                        inputDetails.padding(.top, 8)
                    }
                    Label("音声の保存・送信・再生は行いません", systemImage: "lock.shield").font(.caption)
                }
            }
            Divider()
            HStack {
                MonitorSettingsMenu(model: model).frame(width: 78, height: 24)
                Spacer()
                Button("終了する") { NSApplication.shared.terminate(nil) }
            }
        }
        .tint(model.theme == .grayscale ? Color.gray : Color.accentColor)
        .padding(20)
        .frame(width: 380, height: min(540, max(360, (NSScreen.main?.visibleFrame.height ?? 620) - 80)))
        .onAppear { model.refreshInputDevices() }
    }

    @ViewBuilder
    private var monitoringControl: some View {
        if model.wantsMonitoring {
            Button { model.toggleMonitoring() } label: {
                Label("一時停止", systemImage: "pause.fill")
            }
            .buttonStyle(.bordered).controlSize(.regular)
        } else {
            Button { model.toggleMonitoring() } label: {
                Label("監視を開始", systemImage: "play.fill").font(.headline)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    private func bandMeter(_ title: String, range: String, value: Double, hue: Double) -> some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 28, alignment: .leading)
            ProgressView(value: value)
                .tint(model.theme == .grayscale ? .gray : Color(hue: hue, saturation: 0.78, brightness: 0.85))
                .accessibilityLabel("\(title)、\(range)")
                .accessibilityValue("表示の強さ \(Int(value * 100))パーセント")
            Text(range).frame(width: 96, alignment: .trailing).foregroundStyle(.secondary)
        }.font(.caption)
    }

    private var inputDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("入力レベル")
                Spacer()
                Text(model.hasLevel ? String(format: "%.1f dBFS", model.dbfs) : "— dBFS").monospacedDigit()
            }
            ProgressView(value: model.hasLevel ? max(0, min(1, (model.dbfs + 60) / 60)) : 0)
                .accessibilityLabel("入力レベル、−60〜0 dBFS")
            Text(model.backgroundDBFS.map { String(format: "音量の基準：%.1f dBFS", $0) } ?? "音量の基準：測定中")
            Text(model.hasLevel ? String(format: "RMS %.4f", model.rms) : "RMS —")
            Text(model.centroidHz.map { String(format: "周波数の重心：約 %.0f Hz", $0) } ?? "周波数の重心：— Hz")
            Divider()
            if model.soundDisplayMode == .bands {
                Text("音域別：低音・中音・高音の成分の強さを3段で表示します。全体の色は従来の周波数表示です。")
                Text("各音域の比率と全体の音量変化で明るさが変わります。感度以下の音は表示を抑えます。")
            }
            Text(model.theme == .grayscale
                 ? "メニューバー：変化の強さを白黒の明暗で表示。下の帯は直近60秒（右が現在）。"
                 : "メニューバー：低い成分は青系、高い成分は赤系。明るさは基準からの音量差。下の帯は直近60秒（右が現在）。")
            Text("周囲の音を見る場合、macOSのマイクモードは「標準」でお試しください。")
            Text("dBFSはデジタル入力の大きさです。基準との差のdBも騒音レベル（dB SPL）ではなく、音の種類や原因は判断しません。")
                .foregroundStyle(.secondary)
        }
        .font(.caption).fixedSize(horizontal: false, vertical: true)
    }
}
