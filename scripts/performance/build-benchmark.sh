#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
source_root="${1:-$PWD}"
label="${2:-current}"
if [[ ! "$label" =~ ^[a-zA-Z0-9-]+$ ]]; then echo 'Invalid label' >&2; exit 2; fi
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-module-cache"
swift build --build-system native -c release --cache-path "$PWD/.build/swiftpm-cache" --disable-sandbox
bin_dir="$(swift build --build-system native -c release --show-bin-path --disable-sandbox)"
stage="$PWD/.build/performance-$label"
mkdir -p "$stage"
cp "$source_root/Sources/Otosata/MenuBarOverlay.swift" "$stage/MenuBarOverlay.swift"
cp "$source_root/Sources/Otosata/DisplayTheme.swift" "$stage/DisplayTheme.swift"
cp "$source_root/Sources/Otosata/AudioMailbox.swift" "$stage/AudioMailbox.swift"
if [[ -f "$source_root/Sources/Otosata/MenuBarPlacement.swift" ]]; then
    cp "$source_root/Sources/Otosata/MenuBarPlacement.swift" "$stage/MenuBarPlacement.swift"
else
    rm -f "$stage/MenuBarPlacement.swift"
fi
if [[ -f "$source_root/Sources/Otosata/HistoryColorCache.swift" ]]; then
    cp "$source_root/Sources/Otosata/HistoryColorCache.swift" "$stage/HistoryColorCache.swift"
else
    rm -f "$stage/HistoryColorCache.swift"
fi
python3 - "$stage" <<'PY'
from pathlib import Path
import sys
stage=Path(sys.argv[1])
p=stage/'DisplayTheme.swift'
s=p.read_text()
assert 'func color(for sample: SoundColor, alpha: Double) -> NSColor {' in s, 'Color measurement hook not found'
s=s.replace('func color(for sample: SoundColor, alpha: Double) -> NSColor {','func color(for sample: SoundColor, alpha: Double) -> NSColor {\n        if BenchmarkProbe.measuring { BenchmarkProbe.colorConversions += 1 }')
p.write_text(s)
p=stage/'MenuBarOverlay.swift'
s=p.read_text()
assert 'private func render(advance: Int) {' in s, 'Render measurement hook not found'
assert 'func update(color: NSColor, history: [CGColor], advance: Int) {' in s, 'Verification hook not found'
s=s.replace('private func render(advance: Int) {','private func render(advance: Int) {\n        let measurementStart = DispatchTime.now().uptimeNanoseconds\n        defer { BenchmarkProbe.recordRender(since: measurementStart) }')
s=s.replace('func update(color: NSColor, history: [CGColor], advance: Int) {','func update(color: NSColor, history: [CGColor], advance: Int) {\n        BenchmarkProbe.observe(history)')
p.write_text(s)
PY
swiftc -O -parse-as-library -module-name OtosataPerformance \
    -I "$bin_dir/Modules" "$stage"/*.swift scripts/performance/Benchmark.swift \
    "$bin_dir/OtosataCore.build/"*.swift.o -o "$stage/OtosataBenchmark"
echo "$stage/OtosataBenchmark"
