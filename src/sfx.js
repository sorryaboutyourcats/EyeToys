// Tiny synth sound effects via WebAudio. No asset files, nothing to download.
let ac = null;

export function unlockAudio() {
  try {
    ac ??= new AudioContext();
    if (ac.state === 'suspended') ac.resume();
  } catch {}
}

function tone({ freq = 440, to = freq, dur = 0.12, type = 'sine', gain = 0.15, delay = 0 }) {
  if (!ac || ac.state !== 'running') return;
  const t = ac.currentTime + delay;
  const o = ac.createOscillator();
  const g = ac.createGain();
  o.type = type;
  o.frequency.setValueAtTime(freq, t);
  o.frequency.exponentialRampToValueAtTime(Math.max(to, 1), t + dur);
  g.gain.setValueAtTime(gain, t);
  g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
  o.connect(g).connect(ac.destination);
  o.start(t);
  o.stop(t + dur + 0.02);
}

export function sfx(name, n = 1) {
  switch (name) {
    case 'pop': tone({ freq: 500 + Math.min(n, 12) * 60, to: 1400, dur: 0.09, type: 'triangle' }); break;
    case 'tick': tone({ freq: 900, dur: 0.04, gain: 0.06 }); break;
    case 'blink': tone({ freq: 1500, to: 600, dur: 0.15, gain: 0.07 }); break;
    case 'burn': tone({ freq: 120 + Math.random() * 40, dur: 0.1, type: 'sawtooth', gain: 0.04 }); break;
    case 'bad': tone({ freq: 220, to: 70, dur: 0.4, type: 'square', gain: 0.12 }); break;
    case 'heart':
      tone({ freq: 60, to: 40, dur: 0.12, gain: 0.15 + n * 0.25 });
      tone({ freq: 55, to: 38, dur: 0.12, gain: 0.1 + n * 0.2, delay: 0.16 });
      break;
    case 'start': [523, 659, 784].forEach((f, i) => tone({ freq: f, dur: 0.12, type: 'triangle', delay: i * 0.08 })); break;
    case 'end': [523, 392].forEach((f, i) => tone({ freq: f, dur: 0.2, type: 'triangle', delay: i * 0.15 })); break;
    case 'win': [523, 659, 784, 1047].forEach((f, i) => tone({ freq: f, dur: 0.18, type: 'triangle', delay: i * 0.1 })); break;
  }
}
