// Lightweight in-world UI: canvas-texture text panels, a dwell ring, and a gaze cursor.
// Everything here is cheap (one draw call per panel) to keep the Frame's GPU happy.

import * as THREE from 'three';

/**
 * A flat text panel. Call panel.setText('line 1\nline 2') to redraw.
 * Width/height are in metres; the canvas resolution follows the aspect ratio.
 */
export function makePanel({ width = 1, height = 0.5, text = '', bg = 'rgba(20,24,32,0.85)', fg = '#e8ecf4',
  font = 'bold 48px system-ui, sans-serif', accent = null, align = 'center' } = {}) {
  const pxPerM = 512;
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(width * pxPerM);
  canvas.height = Math.round(height * pxPerM);
  const ctx = canvas.getContext('2d');
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.anisotropy = 4;
  const mesh = new THREE.Mesh(
    new THREE.PlaneGeometry(width, height),
    new THREE.MeshBasicMaterial({ map: tex, transparent: true }),
  );
  const state = { bg, fg, font, accent, align };
  mesh.setText = (t, overrides = {}) => {
    Object.assign(state, overrides);
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    if (state.bg) {
      ctx.fillStyle = state.bg;
      roundRect(ctx, 4, 4, canvas.width - 8, canvas.height - 8, 28);
      ctx.fill();
    }
    if (state.accent) {
      ctx.strokeStyle = state.accent; ctx.lineWidth = 8;
      roundRect(ctx, 8, 8, canvas.width - 16, canvas.height - 16, 24);
      ctx.stroke();
    }
    ctx.fillStyle = state.fg;
    ctx.textAlign = state.align;
    ctx.textBaseline = 'middle';
    const lines = String(t).split('\n');
    const size = parseInt(state.font.match(/(\d+)px/)?.[1] ?? 48, 10);
    const lh = size * 1.25;
    const x = state.align === 'left' ? 32 : canvas.width / 2;
    let y = canvas.height / 2 - ((lines.length - 1) * lh) / 2;
    for (const line of lines) {
      // First line bold/large if it starts with '#'
      const heading = line.startsWith('# ');
      const txt = heading ? line.slice(2) : line;
      let px = heading ? Math.round(size * 1.35) : size;
      ctx.font = state.font.replace(/(\d+)px/, `${px}px`);
      const maxW = canvas.width - 56;
      const w = ctx.measureText(txt).width;
      if (w > maxW) { // shrink to fit rather than clip
        px = Math.floor(px * maxW / w);
        ctx.font = state.font.replace(/(\d+)px/, `${px}px`);
      }
      ctx.fillText(txt, x, y);
      y += lh;
    }
    tex.needsUpdate = true;
  };
  mesh.setText(text);
  mesh.dispose = () => { tex.dispose(); mesh.geometry.dispose(); mesh.material.dispose(); };
  return mesh;
}

function roundRect(ctx, x, y, w, h, r) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}

/** A ring that fills clockwise; set ring.progress = 0..1. */
export function makeDwellRing(radius = 0.08, color = 0x7cf2ff) {
  const group = new THREE.Group();
  const bg = new THREE.Mesh(
    new THREE.RingGeometry(radius * 0.8, radius, 48),
    new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.15, depthTest: false }),
  );
  const fillMat = new THREE.MeshBasicMaterial({ color, transparent: true, opacity: 0.9, depthTest: false });
  let fill = null;
  group.add(bg);
  group.renderOrder = 10;
  bg.renderOrder = 10;
  let last = -1;
  Object.defineProperty(group, 'progress', {
    set(p) {
      p = Math.max(0, Math.min(1, p));
      const q = Math.round(p * 48) / 48; // only rebuild geometry when it visibly changes
      if (q === last) return;
      last = q;
      if (fill) { group.remove(fill); fill.geometry.dispose(); fill = null; }
      if (q > 0) {
        fill = new THREE.Mesh(new THREE.RingGeometry(radius * 0.8, radius, 48, 1, Math.PI / 2, -q * Math.PI * 2), fillMat);
        fill.renderOrder = 11;
        group.add(fill);
      }
      group.visible = q > 0;
    },
  });
  group.progress = 0;
  return group;
}

/** Small cursor that sits on the gaze ray. Subtle on purpose: a bright dot chasing your eyes is distracting. */
export function makeGazeCursor() {
  const m = new THREE.Mesh(
    new THREE.RingGeometry(0.008, 0.013, 24),
    new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.55, depthTest: false }),
  );
  m.renderOrder = 20;
  return m;
}

/** Make an object face a point (e.g. the player's head) - for flat panels and rings. */
export function faceToward(obj, point) {
  obj.lookAt(point);
}

/** Place an object on a sphere around `center` at yaw/pitch (degrees, yaw 0 = -Z, positive = right). */
export function placeAround(obj, center, yawDeg, pitchDeg, dist) {
  const yaw = THREE.MathUtils.degToRad(yawDeg), pitch = THREE.MathUtils.degToRad(pitchDeg);
  obj.position.set(
    center.x + Math.sin(yaw) * Math.cos(pitch) * dist,
    center.y + Math.sin(pitch) * dist,
    center.z - Math.cos(yaw) * Math.cos(pitch) * dist,
  );
  return obj;
}

export const best = {
  get(key) { try { return Number(localStorage.getItem(`best:${key}`)) || 0; } catch { return 0; } },
  set(key, v) { try { localStorage.setItem(`best:${key}`, String(v)); } catch {} },
};
