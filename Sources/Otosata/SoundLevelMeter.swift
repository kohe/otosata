import SwiftUI

/// A relative input meter, not a calibrated sound-pressure measurement.
struct SoundLevelMeter: View {
    let increaseDB: Double
    let sensitivityDB: Double
    let isActive: Bool
    let isSalient: Bool
    let theme: DisplayTheme

    private let maximumDB = 40.0
    private var level: Double {
        isActive && increaseDB.isFinite ? min(maximumDB, max(0, increaseDB)) : 0
    }

    var body: some View {
        Canvas { context, size in
            let bar = CGRect(x: 0, y: 8, width: size.width, height: 18)
            let outline = RoundedRectangle(cornerRadius: 4).path(in: bar)
            context.fill(outline, with: .color(.secondary.opacity(0.15)))
            var fill = context
            fill.clip(to: outline)
            fill.fill(Path(CGRect(x: 0, y: bar.minY, width: size.width * level / maximumDB, height: bar.height)),
                      with: .color(theme == .grayscale ? .primary.opacity(0.65)
                                   : isSalient ? .accentColor : .secondary.opacity(0.5)))

            var ticks = Path()
            for db in stride(from: 0, through: 40, by: 2) {
                let x = min(size.width - 0.5, max(0.5, size.width * Double(db) / maximumDB))
                ticks.move(to: CGPoint(x: x, y: 30))
                ticks.addLine(to: CGPoint(x: x, y: db.isMultiple(of: 10) ? 37 : 33))
            }
            context.stroke(ticks, with: .color(.secondary.opacity(0.65)), lineWidth: 1)
            for db in stride(from: 0, through: 40, by: 10) {
                let label = db == 0 ? "0" : db == 40 ? "+40 dB〜" : "+\(db)"
                context.draw(Text(label).font(.caption2).foregroundColor(.secondary),
                             at: CGPoint(x: size.width * Double(db) / maximumDB, y: 41),
                             anchor: db == 0 ? .topLeading : db == 40 ? .topTrailing : .top)
            }

            let sensitivity = sensitivityDB.isFinite ? min(maximumDB, max(0, sensitivityDB)) : 6
            let x = size.width * sensitivity / maximumDB
            var marker = Path()
            marker.move(to: CGPoint(x: x - 4, y: 0))
            marker.addLine(to: CGPoint(x: x + 4, y: 0))
            marker.addLine(to: CGPoint(x: x, y: 5))
            marker.closeSubpath()
            context.fill(marker, with: .color(.primary))
            var line = Path()
            line.move(to: CGPoint(x: x, y: 8))
            line.addLine(to: CGPoint(x: x, y: 26))
            context.stroke(line, with: .color(.primary), lineWidth: 1.5)
        }
        .frame(height: 56)
        .accessibilityLabel("設定した基準からの音量差のメーター")
        .accessibilityValue(isActive ? String(format: "%.1f dB、感度の設定位置 %.0f dB", max(0, increaseDB), sensitivityDB) : "未測定")
        .help("設定した基準が0 dBです。基準との差が40 dBを超えると右端になります。三角と縦線は感度の設定位置です。騒音値（dB SPL）ではありません。")
    }
}
