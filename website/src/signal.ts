export interface Signal {
  level: number;
  hz: number;
}

function clamp(value: number) {
  return Math.max(0, Math.min(1, value));
}

// Samples describe visual features only. There is no synthesized audio.
export function sampleSignal(kind: number, seconds: number): Signal {
  const pulse = (period: number, decay: number) => Math.exp(-(seconds % period) * decay);
  switch (kind) {
    case 1:
      return {
        level: 0.9 * pulse(0.61, 6) * (0.65 + 0.35 * pulse(2.44, 1.2)),
        hz: 1900 + 1300 * pulse(0.61, 4),
      };
    case 2:
      return { level: 0.95 * pulse(3.4, 1.35), hz: 2400 + 2400 * pulse(3.4, 1.4) };
    case 3:
      return {
        level: clamp(0.37 + 0.26 * Math.sin(seconds * 7) + 0.21 * Math.sin(seconds * 3.3)),
        hz: 480 + 420 * (1 + Math.sin(seconds * 3.1)),
      };
    default:
      return {
        level: (0.55 * pulse(0.37, 10) + 0.25 * pulse(0.83, 11)) * (seconds % 3 < 2.2 ? 1 : 0.12),
        hz: 850 + 1100 * pulse(0.83, 6),
      };
  }
}

export function readMicrophone(analyser: AnalyserNode, rate: number): () => Signal {
  const wave = new Float32Array(analyser.fftSize);
  const spectrum = new Float32Array(analyser.frequencyBinCount);
  const step = rate / analyser.fftSize;
  return () => {
    analyser.getFloatTimeDomainData(wave);
    let power = 0;
    for (const value of wave) power += value * value;
    const db = 10 * Math.log10(Math.max(1e-12, power / wave.length));
    const level = clamp((db + 57) / 42);
    if (!level) return { level: 0, hz: 0 };

    analyser.getFloatFrequencyData(spectrum);
    let total = 0,
      weighted = 0;
    for (let i = Math.ceil(80 / step); i < spectrum.length && i * step <= 12000; i++) {
      const magnitude = 10 ** (spectrum[i] / 20);
      total += magnitude;
      weighted += i * step * magnitude;
    }
    return { level, hz: total > 0 ? weighted / total : 0 };
  };
}

export function hueFor(hz: number) {
  return 234 * (1 - clamp(Math.log(Math.max(150, hz) / 150) / Math.log(6000 / 150)));
}
