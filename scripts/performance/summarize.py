#!/usr/bin/env python3
"""Summarize the recorded two-trial renderer measurements without changing data."""
import json
import statistics
import sys
from pathlib import Path

if len(sys.argv) != 2:
    raise SystemExit(f"Usage: {sys.argv[0]} <measurements-directory>")

folder = Path(sys.argv[1])
result = {"cpuDefinition": "one logical core = 100%", "modes": {}}
for mode in ("color", "grayscale", "paused"):
    stages = {}
    for stage in ("before", "after"):
        rows = [json.loads(p.read_text()) for p in sorted(folder.glob(f"{stage}-{mode}-[12].json"))]
        if len(rows) != 2:
            raise SystemExit(f"Expected 2 trials: {stage}/{mode}")
        stages[stage] = {
            key: statistics.mean(row[key] for row in rows)
            for key in ("cpuPercentOneCore", "renderMedianMs", "renderP95Ms",
                        "residentMeanBytes", "footprintMeanBytes", "colorConversionsPerRender")
        }
    before, after = stages["before"], stages["after"]
    stages["cpuReductionPercent"] = 100 * (1 - after["cpuPercentOneCore"] / before["cpuPercentOneCore"])
    if before["renderMedianMs"]:
        stages["renderMedianReductionPercent"] = 100 * (1 - after["renderMedianMs"] / before["renderMedianMs"])
    result["modes"][mode] = stages
before = json.loads((folder / "before-verify.json").read_text())["fingerprints"]
after = json.loads((folder / "after-verify.json").read_text())["fingerprints"]
result["gradientVerification"] = {"frames": len(before), "equal": before == after}
if before != after:
    raise SystemExit("Gradient outputs differ")
print(json.dumps(result, indent=2))
