// FIREFLY - smooth pursuit. Keep your eyes on the firefly as it drifts, speeds up,
// and occasionally blinks to a new spot. Points accrue every moment you're on it.
import * as THREE from 'three';
import { placeAround } from '../ui.js';

const ROUND = 50;

function glowTexture() {
  const c = document.createElement('canvas');
  c.width = c.height = 128;
  const g = c.getContext('2d');
  const grad = g.createRadialGradient(64, 64, 0, 64, 64, 64);
  grad.addColorStop(0, 'rgba(255,255,220,1)');
  grad.addColorStop(0.2, 'rgba(255,230,120,0.8)');
  grad.addColorStop(1, 'rgba(255,200,60,0)');
  g.fillStyle = grad;
  g.fillRect(0, 0, 128, 128);
  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace;
  return t;
}

export default {
  id: 'firefly',
  title: 'Firefly',
  blurb: 'Keep your eyes on the firefly.\nIt speeds up, and sometimes it jumps.',
  create(ctx) {
    const { root, gaze, sfx } = ctx;
    const center = gaze.headOrigin.clone();
    const tex = glowTexture();
    const glow = new THREE.Sprite(new THREE.SpriteMaterial({ map: tex, blending: THREE.AdditiveBlending, depthWrite: false, color: 0xffffff }));
    glow.scale.setScalar(0.25);
    const core = new THREE.Mesh(new THREE.SphereGeometry(0.018, 12, 8), new THREE.MeshBasicMaterial({ color: 0xfff6c0 }));
    const fly = new THREE.Group();
    fly.add(glow, core);
    root.add(fly);

    // Trail of fading dots so the path reads in peripheral vision.
    const trail = [];
    for (let i = 0; i < 14; i++) {
      const s = new THREE.Sprite(new THREE.SpriteMaterial({ map: tex, blending: THREE.AdditiveBlending, depthWrite: false, opacity: 0.4 * (1 - i / 14) }));
      s.scale.setScalar(0.06 * (1 - i / 14));
      root.add(s); trail.push(s);
    }
    const history = [];

    let time = 0, phase = 0, onTime = 0, streak = 0, bestStreak = 0, jumpTimer = 6, offsetYaw = 0, offsetPitch = 0, wasOn = false;

    return {
      update(dt) {
        time += dt;
        const progress = Math.min(time / ROUND, 1);
        const speed = THREE.MathUtils.lerp(0.35, 1.25, progress);
        phase += dt * speed;

        jumpTimer -= dt;
        if (jumpTimer <= 0 && progress > 0.2) {
          offsetYaw = THREE.MathUtils.randFloat(-25, 25);
          offsetPitch = THREE.MathUtils.randFloat(-8, 10);
          jumpTimer = THREE.MathUtils.randFloat(3, 6);
          history.length = 0;
          sfx('blink');
        }
        // Lissajous drift within ~±40 deg yaw, ±18 deg pitch.
        const yaw = THREE.MathUtils.clamp(offsetYaw + Math.sin(phase * 1.3) * 30 + Math.sin(phase * 0.47) * 10, -45, 45);
        const pitch = THREE.MathUtils.clamp(offsetPitch + Math.sin(phase * 1.9 + 1) * 14, -20, 25);
        placeAround(fly, center, yaw, pitch, 2.2);

        history.unshift(fly.position.clone());
        if (history.length > trail.length * 3) history.pop();
        trail.forEach((s, i) => {
          const p = history[i * 3];
          s.visible = !!p;
          if (p) s.position.copy(p);
        });

        const on = gaze.isLookingAt(fly.position, 0.05, gaze.source === 'eyes' ? 3.5 : 2.5);
        if (on) {
          onTime += dt; streak += dt; bestStreak = Math.max(bestStreak, streak);
          if (!wasOn) sfx('tick');
        } else {
          streak = 0;
        }
        wasOn = on;
        const pulse = 1 + Math.sin(time * 12) * 0.08;
        glow.scale.setScalar((on ? 0.32 : 0.22) * pulse);
        glow.material.color.setHex(on ? 0xffffff : 0xb0a070);

        const score = Math.round(onTime * 10);
        ctx.hud(`# ${score}\n${on ? 'ON IT' : 'find it'}   ${Math.ceil(ROUND - time)}s`);
        if (time >= ROUND) {
          const pct = Math.round((onTime / ROUND) * 100);
          ctx.finish(score, `On target ${pct}% of the time.\nLongest streak ${bestStreak.toFixed(1)}s`);
        }
      },
      dispose() { tex.dispose(); core.geometry.dispose(); },
    };
  },
};
