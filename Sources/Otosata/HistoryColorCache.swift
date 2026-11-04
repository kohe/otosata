import AppKit
import OtosataCore

/// A bounded palette parallel to the feature history. Moving through time reuses
/// existing CGColors; only new/changed samples and a theme change need conversion.
struct HistoryColorCache {
    private var samples: [SoundColor?] = []
    private var palette: [CGColor] = []
    private var theme: DisplayTheme?
    private var revision: Int?
    private let emptyColor = NSColor.clear.cgColor

    mutating func colors(for history: [SoundColor?], revision: Int, theme: DisplayTheme) -> [CGColor] {
        let themeChanged = self.theme != theme
        if samples.count != history.count {
            samples = Array(repeating: nil, count: history.count)
            palette = Array(repeating: emptyColor, count: history.count)
        } else if let previous = self.revision, revision > previous {
            let advance = min(history.count, revision - previous)
            samples.removeFirst(advance)
            palette.removeFirst(advance)
            samples.append(contentsOf: repeatElement(nil, count: advance))
            palette.append(contentsOf: repeatElement(emptyColor, count: advance))
        }
        // Comparing features also covers same-bucket updates, gaps, timeline
        // resets and switching between measured and demo histories.
        for index in history.indices where themeChanged || samples[index] != history[index] {
            let sample = history[index]
            palette[index] = sample.map { theme.historyColor(for: $0).cgColor }
                ?? emptyColor
            samples[index] = sample
        }
        self.theme = theme
        self.revision = revision
        return palette
    }
}
