import { statusText, type Language } from './site';
import { hueFor, readMicrophone, sampleSignal, type Signal } from './signal';

type Mode = 'off' | 'starting' | 'mic' | 'sample';
const copy = statusText[document.documentElement.lang as Language];
const el = <T extends Element>(selector: string) => document.querySelector<T>(selector)!;
const scope = el<HTMLElement>('.scope');
const toggle = el<HTMLButtonElement>('#mic');
const status = el<HTMLElement>('#status');
const detail = el<HTMLElement>('#status-detail');
const idleMessage = window.isSecureContext ? copy.off : copy.unavailable;
if (!window.isSecureContext) {
  status.textContent = idleMessage;
  const link = document.querySelector<HTMLAnchorElement>('#mic-https');
  el('#mic-hint').textContent = copy.secureRequired;
  toggle.disabled = true;
  if (link) {
    toggle.hidden = true;
    link.hidden = false;
  }
}
const demo = el<HTMLButtonElement>('#demo');
const sampleKind = el<HTMLSelectElement>('#sample-kind');
const inputButton = el<HTMLButtonElement>('#choose-mic');
const inputDialog = el<HTMLDialogElement>('#mic-dialog');
const inputChoices = el<HTMLElement>('#mic-choices');
let selectedInput = '';
let inputs: { id: string; label: string }[] = [];
const ring = el<SVGPathElement>('.master #ring');
const dot = el<SVGCircleElement>('.master #dot');
const bars = [...document.querySelectorAll<SVGRectElement>('.master #bars rect')];
const meter = [...document.querySelectorAll('.meter i')];
const frequency = el<HTMLElement>('#frequency');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const dark = matchMedia('(prefers-color-scheme: dark)');

// Each colored section occupies part of the original arc. Older samples
// move away from the opening while the master remains visible underneath.
const count = 24;
const svgNamespace = 'http://www.w3.org/2000/svg';
const segments = Array.from({ length: count }, (_, i) => {
  const arc = ring.cloneNode(false) as SVGPathElement;
  arc.removeAttribute('id');
  arc.setAttribute('pathLength', '100');
  arc.setAttribute('stroke-linecap', 'butt');
  arc.setAttribute('stroke-dasharray', `${100 / count + 0.02} 100`);
  arc.setAttribute('stroke-dashoffset', String((-i * 100) / count));
  const segment = document.createElementNS(svgNamespace, 'g');
  segment.append(arc);
  if (i === 0 || i === count - 1) {
    // Match the master's round ends. Group opacity keeps the cap and arc the same shade.
    const end = ring.getPointAtLength(i === 0 ? 0 : ring.getTotalLength());
    const cap = document.createElementNS(svgNamespace, 'circle');
    cap.setAttribute('cx', String(end.x));
    cap.setAttribute('cy', String(end.y));
    cap.setAttribute('r', String(Number(ring.getAttribute('stroke-width')) / 2));
    cap.setAttribute('fill', 'currentColor');
    segment.append(cap);
  }
  segment.style.opacity = '0';
  ring.parentNode!.insertBefore(segment, dot);
  return segment;
});

let mode: Mode = 'off';
let generation = 0;
let context: AudioContext | undefined;
let stream: MediaStream | undefined;
let source: MediaStreamAudioSourceNode | undefined;
let analyser: AnalyserNode | undefined;
let frame = 0;
let start = 0,
  lastDraw = 0,
  lastTrail = 0,
  lastSound = -Infinity;
let strength = 0,
  hue = 215;
let history: { hue: number; level: number }[] = [];

function tell(message: string) {
  if (status.textContent !== message) status.textContent = message;
}

function setMode(next: Mode, message: string, explanation = '') {
  mode = next;
  scope.dataset.mode = next;
  toggle.setAttribute('aria-checked', String(next === 'starting' || next === 'mic'));
  demo.setAttribute('aria-pressed', String(next === 'sample'));
  el('#demo-label').textContent = next === 'sample' ? copy.stop : copy.play;
  el<HTMLElement>('#samples').hidden = next !== 'sample';
  inputButton.hidden = next === 'sample' || !inputs.length;
  detail.textContent = explanation;
  detail.hidden = !explanation;
  tell(message);
}

function stop(explanation = '') {
  generation++;
  cancelAnimationFrame(frame);
  stream?.getTracks().forEach((track) => track.stop());
  source?.disconnect();
  analyser?.disconnect();
  if (context && context.state !== 'closed') void context.close().catch(() => {});
  stream = undefined;
  source = undefined;
  analyser = undefined;
  context = undefined;
  lastDraw = lastTrail = strength = 0;
  lastSound = -Infinity;
  hue = 215;
  history = [];
  frequency.textContent = '— Hz';
  for (const part of [ring, dot, ...bars]) part.removeAttribute('style');
  for (const segment of segments) segment.style.opacity = '0';
  for (const tick of meter) tick.classList.remove('on');
  setMode('off', explanation ? copy.unavailable : idleMessage, explanation);
}

function tint(h: number, value: number) {
  const light = dark.matches ? 48 + 24 * value : 29 + 24 * value;
  return `hsl(${h.toFixed(1)} 78% ${light.toFixed(1)}%)`;
}

function paint(signal: Signal, now: number, dt: number) {
  const smooth = (seconds: number) => 1 - Math.exp(-dt / seconds);
  strength += (signal.level - strength) * smooth(signal.level > strength ? 0.18 : 0.55);
  if (signal.hz > 0) hue += (hueFor(signal.hz) - hue) * smooth(0.3);
  const blend = Math.min(1, strength * 2);
  const color = (h: number) =>
    `color-mix(in srgb, currentColor, ${tint(h, strength)} ${(blend * 100).toFixed(1)}%)`;
  const reading = signal.hz > 0 && signal.level > 0.025 ? Math.round(signal.hz / 10) * 10 + ' Hz' : '— Hz';
  if (reading !== frequency.textContent) frequency.textContent = reading;
  const still = reduced.matches;
  bars.forEach((bar, i) => {
    bar.style.fill = color(hue + (i - 2) * 3);
    const closeness = 1 - Math.abs(hue / 234 - (4 - i) / 4);
    bar.style.transform = still ? '' : `scaleY(${1 + strength * (closeness * 1.4 - 0.35)})`;
  });
  dot.style.fill = color(hue);
  dot.style.transform = still ? '' : `scale(${1 + strength * 0.18})`;
  ring.style.stroke = still ? color(hue) : '';
  meter.forEach((tick, i) => tick.classList.toggle('on', i < Math.round(strength * meter.length)));

  if (now - lastTrail >= 85 || still) {
    lastTrail = now;
    history.unshift({ hue, level: strength });
    history.length = Math.min(history.length, count);
    segments.forEach((segment, i) => {
      const past = history[i];
      segment.style.opacity = still || !past ? '0' : String(Math.min(1, past.level * 2.4) * (1 - i / count));
      if (past && !still) segment.style.color = tint(past.hue, past.level);
    });
  }
}

function run(read: (elapsed: number) => Signal, startup: boolean) {
  start = performance.now();
  const draw = (now: number) => {
    const interval = reduced.matches ? 250 : 45;
    if (now - lastDraw >= interval) {
      const elapsed = (now - start) / 1000;
      const dt = lastDraw ? Math.min(0.5, (now - lastDraw) / 1000) : 0.05;
      lastDraw = now;
      if (startup && elapsed < 0.75 && !reduced.matches) {
        // One gentle wash after permission. Real-input status begins below.
        const wash = Math.round(90 * Math.sin((Math.PI * elapsed) / 0.75));
        bars.forEach((bar, i) => {
          bar.style.fill = `color-mix(in srgb, currentColor, ${tint(230 - i * 50, 0.5)} ${wash}%)`;
        });
      } else {
        if (mode === 'starting') setMode('mic', copy.quiet);
        const signal = read(elapsed);
        paint(signal, now, dt);
        if (mode === 'mic') {
          if (signal.level > 0.1) lastSound = now;
          tell(now - lastSound < 1000 ? copy.sound : copy.quiet);
        }
      }
    }
    frame = requestAnimationFrame(draw);
  };
  frame = requestAnimationFrame(draw);
}

// Device names become available after permission. Keep the choice in this tab only.
async function showInputs(track: MediaStreamTrack, token: number) {
  const devices = await navigator.mediaDevices.enumerateDevices?.().catch(() => []);
  if (token !== generation) return;

  const defaultLabel = !selectedInput && track.label ? copy.defaultInput + ' · ' + track.label : copy.defaultInput;
  const available = [{ id: '', label: defaultLabel }];
  for (const device of devices ?? []) {
    if (device.kind !== 'audioinput' || !device.deviceId || device.deviceId === 'default') continue;
    available.push({ id: device.deviceId, label: device.label || copy.inputName + ' ' + available.length });
  }
  if (selectedInput && !available.some((input) => input.id === selectedInput)) {
    const previous = inputs.find((input) => input.id === selectedInput);
    available.push({ id: selectedInput, label: track.label || previous?.label || copy.inputName });
  }
  inputs = available;
  inputButton.hidden = false;
}

async function startMicrophone() {
  stop();
  const token = generation;
  if (!navigator.mediaDevices?.getUserMedia || !window.AudioContext) {
    setMode('off', copy.unavailable, copy.unsupported);
    return;
  }
  setMode('starting', copy.starting);
  try {
    // Start the context inside the user gesture, including on mobile Safari.
    const audio = new AudioContext();
    context = audio;
    const resumed = audio.resume().then(
      () => true,
      () => false,
    );
    const input = await navigator.mediaDevices.getUserMedia({
      audio: selectedInput ? { deviceId: { exact: selectedInput } } : true,
      video: false,
    });
    if (token !== generation) {
      input.getTracks().forEach((track) => track.stop());
      return;
    }
    stream = input;
    for (const track of input.getAudioTracks()) {
      track.addEventListener(
        'ended',
        () => {
          if (token === generation) stop(copy.error);
        },
        { once: true },
      );
    }
    const track = input.getAudioTracks()[0];
    if (!track) throw new DOMException('No audio track', 'NotFoundError');
    void showInputs(track, token);
    if (!(await resumed)) throw new Error('Audio context unavailable');
    if (token !== generation) return;
    source = audio.createMediaStreamSource(input);
    analyser = audio.createAnalyser();
    analyser.fftSize = 1024;
    source.connect(analyser);
    run(readMicrophone(analyser, audio.sampleRate), true);
  } catch (error) {
    if (token !== generation) return;
    const key = error instanceof DOMException ? error.name : '';
    let message = copy.error;
    if (key === 'NotAllowedError' || key === 'SecurityError') message = copy.denied;
    if (key === 'NotFoundError' || key === 'OverconstrainedError') {
      message = selectedInput ? copy.unavailableInput : copy.missing;
    }
    if (key === 'NotSupportedError') {
      // Some engines return this for a denied permission as well.
      const permission = await navigator.permissions
        ?.query({ name: 'microphone' as PermissionName })
        .catch(() => undefined);
      if (token !== generation) return;
      message = permission?.state === 'denied' ? copy.denied : copy.unsupported;
    }
    stop(message);
  }
}

inputButton.addEventListener('click', () => {
  const choices = inputs.map(({ id, label }) => {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = label;
    button.setAttribute('aria-pressed', String(id === selectedInput));
    button.addEventListener('click', () => {
      inputDialog.close();
      if (selectedInput === id) return;
      selectedInput = id;
      if (mode === 'mic' || mode === 'starting') void startMicrophone();
    });
    return button;
  });
  inputChoices.replaceChildren(...choices);
  inputDialog.showModal();
  inputChoices.querySelector<HTMLButtonElement>('[aria-pressed="true"]')?.focus();
});
toggle.addEventListener('click', () => {
  if (mode === 'mic' || mode === 'starting') stop();
  else void startMicrophone();
});
demo.addEventListener('click', () => {
  const wasPlaying = mode === 'sample';
  stop();
  if (!wasPlaying) {
    setMode('sample', copy.sample);
    run((t) => sampleSignal(Number(sampleKind.value), t), false);
  }
});
sampleKind.addEventListener('change', () => {
  start = performance.now();
  history = [];
});
document.addEventListener('visibilitychange', () => {
  if (document.hidden) stop();
});
window.addEventListener('pagehide', () => stop());
