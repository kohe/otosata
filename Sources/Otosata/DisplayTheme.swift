import AppKit
import OtosataCore

enum DisplayTheme: String, CaseIterable, Identifiable {
    case color
    case grayscale

    var id: String { rawValue }

    var title: String {
        switch self {
        case .color: return "カラー"
        case .grayscale: return "グレースケール"
        }
    }

    func historyColor(for sample: SoundColor) -> NSColor {
        sample.intensity > 0 ? color(for: sample, alpha: 0.9 * sample.intensity) : .clear
    }

    func backgroundColor(for sample: SoundColor, opacity: Double = 0.3) -> NSColor {
        let maximum = opacity.isFinite ? min(1, max(0, opacity)) : 0.3
        // Keep the selected opacity during a sound and fade only its quiet tail.
        return sample.intensity > 0
            ? color(for: sample, alpha: maximum * min(1, sample.intensity / 0.2)) : .clear
    }

    func color(for sample: SoundColor, alpha: Double) -> NSColor {
        let color = NSColor(calibratedHue: sample.hue, saturation: 0.78,
                            brightness: 0.3 + 0.7 * sample.intensity, alpha: alpha)
        switch self {
        case .color: return color
        case .grayscale:
            // Preserve the color's perceived brightness while removing all chroma.
            return color.usingColorSpace(.genericGray)
                ?? NSColor(calibratedWhite: 0.3 + 0.7 * sample.intensity, alpha: alpha)
        }
    }
}


enum SoundDisplayMode: String, CaseIterable {
    case frequency, bands
    var title: String {
        self == .frequency ? "周波数（ひとつの色）" : "音域別（青・緑・オレンジ）"
    }
}
