// Gaze provider: one place that answers "where is the player looking?".
//
// Sources, best first:
//   1. 'eyes'  - a WebXR input source with targetRayMode 'gaze' whose ray
//                actually moves independently of the head (real eye tracking).
//   2. 'head'  - the viewer pose's forward vector (head gaze). Always works in XR.
//   3. 'mouse' - desktop preview: the mouse cursor ray.
//
// How the Frame's Chromium exposes eye tracking to WebXR is not documented,
// so this module logs every input source it sees (mode + profiles) and
// whether a 'gaze' source diverges from the head. Check logs/xr.log after the
// first session to learn what the headset actually provides.
//
// Hit testing is angle-based, not raycast-based: eye trackers are accurate to
// roughly 1-2 degrees, so "is the target within N degrees of the gaze ray" is
// far more forgiving and predictable than a mesh intersection.

import * as THREE from 'three';

// ---- One Euro filter (Casiez et al.): steady during fixations, fast during saccades ----
class LowPass {
  constructor() { this.y = null; }
  filter(x, a) { this.y = this.y === null ? x : a * x + (1 - a) * this.y; return this.y; }
}
class OneEuro {
  constructor(minCutoff = 1.2, beta = 0.6, dCutoff = 1.0) {
    Object.assign(this, { minCutoff, beta, dCutoff });
    this.x = new LowPass(); this.dx = new LowPass(); this.prev = null;
  }
  static alpha(cutoff, dt) { const tau = 1 / (2 * Math.PI * cutoff); return 1 / (1 + tau / dt); }
  filter(v, dt) {
    const d = this.prev === null ? 0 : (v - this.prev) / dt;
    this.prev = v;
    const ed = this.dx.filter(d, OneEuro.alpha(this.dCutoff, dt));
    return this.x.filter(v, OneEuro.alpha(this.minCutoff + this.beta * Math.abs(ed), dt));
  }
  reset() { this.x.y = null; this.dx.y = null; this.prev = null; }
}

const _v = new THREE.Vector3();
const _q = new THREE.Quaternion();
const FWD = new THREE.Vector3(0, 0, -1);

export class Gaze {
  constructor(renderer, camera, domElement) {
    this.renderer = renderer;
    this.camera = camera;
    this.origin = new THREE.Vector3(0, 1.6, 0);
    this.dir = new THREE.Vector3(0, 0, -1);
    this.headOrigin = new THREE.Vector3(0, 1.6, 0);
    this.headDir = new THREE.Vector3(0, 0, -1);
    this.source = 'mouse';          // 'eyes' | 'head' | 'mouse'
    this.eyesConfirmed = false;     // a gaze source has diverged from head pose
    this.forceHead = false;         // debug toggle
    this.filters = [new OneEuro(), new OneEuro(), new OneEuro()];
    this.gazeSource = null;         // XRInputSource with targetRayMode 'gaze'
    this.lastTransient = null;      // {origin, dir, t} from a transient-pointer selectstart

    // Desktop mouse gaze
    this.mouse = new THREE.Vector2(0, 0);
    this.raycaster = new THREE.Raycaster();
    domElement.addEventListener('pointermove', (e) => {
      const r = domElement.getBoundingClientRect();
      this.mouse.set(((e.clientX - r.left) / r.width) * 2 - 1, -((e.clientY - r.top) / r.height) * 2 + 1);
    });

    renderer.xr.addEventListener('sessionstart', () => this.#onSessionStart());
    renderer.xr.addEventListener('sessionend', () => {
      this.gazeSource = null; this.source = 'mouse';
      this.filters.forEach((f) => f.reset());
    });
  }

  #onSessionStart() {
    const session = this.renderer.xr.getSession();
    console.info(`[gaze] session enabledFeatures=${JSON.stringify(session.enabledFeatures ?? 'n/a')}`);
    const scan = (sources, label) => {
      for (const s of sources) {
        console.info(`[gaze] input ${label}: mode=${s.targetRayMode} hand=${s.handedness} profiles=${(s.profiles || []).join(',')} gamepad=${!!s.gamepad} hand-joints=${!!s.hand}`);
        if (s.targetRayMode === 'gaze') this.gazeSource = s;
      }
    };
    scan(session.inputSources, 'present');
    session.addEventListener('inputsourceschange', (e) => {
      scan(e.added, 'added');
      for (const s of e.removed) {
        console.info(`[gaze] input removed: mode=${s.targetRayMode} hand=${s.handedness}`);
        if (s === this.gazeSource) this.gazeSource = null;
      }
    });
    // transient-pointer (Vision Pro style "look + pinch"): its ray at selectstart is where the user looked.
    session.addEventListener('selectstart', (e) => {
      if (e.inputSource.targetRayMode !== 'transient-pointer') return;
      const pose = e.frame.getPose(e.inputSource.targetRaySpace, this.renderer.xr.getReferenceSpace());
      if (!pose) return;
      const p = pose.transform.position, o = pose.transform.orientation;
      this.lastTransient = {
        origin: new THREE.Vector3(p.x, p.y, p.z),
        dir: FWD.clone().applyQuaternion(_q.set(o.x, o.y, o.z, o.w)),
        t: performance.now(),
      };
      console.info(`[gaze] transient-pointer select dir=${this.lastTransient.dir.toArray().map((n) => n.toFixed(2))}`);
    });
  }

  update(dt) {
    const xr = this.renderer.xr;
    if (xr.isPresenting) {
      const frame = xr.getFrame();
      const ref = xr.getReferenceSpace();
      if (!frame || !ref) return;
      const viewer = frame.getViewerPose(ref);
      if (viewer) {
        const p = viewer.transform.position, o = viewer.transform.orientation;
        this.headOrigin.set(p.x, p.y, p.z);
        this.headDir.copy(FWD).applyQuaternion(_q.set(o.x, o.y, o.z, o.w));
      }
      let rawOrigin = this.headOrigin, rawDir = this.headDir, src = 'head';
      if (this.gazeSource && !this.forceHead) {
        const pose = frame.getPose(this.gazeSource.targetRaySpace, ref);
        if (pose) {
          const p = pose.transform.position, o = pose.transform.orientation;
          const eyeDir = _v.copy(FWD).applyQuaternion(_q.set(o.x, o.y, o.z, o.w));
          const deviation = THREE.MathUtils.radToDeg(eyeDir.angleTo(this.headDir));
          if (!this.eyesConfirmed && deviation > 3) {
            this.eyesConfirmed = true;
            console.info(`[gaze] EYE TRACKING CONFIRMED: gaze source deviates ${deviation.toFixed(1)}deg from head`);
          }
          rawOrigin = new THREE.Vector3(p.x, p.y, p.z);
          rawDir = eyeDir.clone();
          src = this.eyesConfirmed ? 'eyes' : 'head';
        }
      }
      this.origin.copy(rawOrigin);
      this.#smooth(rawDir, dt, src === 'eyes');
      this.source = src;
    } else {
      this.raycaster.setFromCamera(this.mouse, this.camera);
      this.origin.copy(this.raycaster.ray.origin);
      this.dir.copy(this.raycaster.ray.direction);
      this.headOrigin.copy(this.camera.position);
      this.camera.getWorldDirection(this.headDir);
      this.source = 'mouse';
    }
  }

  #smooth(raw, dt, isEyes) {
    if (!isEyes) { this.dir.copy(raw).normalize(); return; } // head pose is already smooth
    const t = Math.max(dt, 1 / 240);
    this.dir.set(
      this.filters[0].filter(raw.x, t),
      this.filters[1].filter(raw.y, t),
      this.filters[2].filter(raw.z, t),
    ).normalize();
  }

  /** Angle in degrees between the gaze ray and the direction to a world point. */
  angleTo(worldPos) {
    return THREE.MathUtils.radToDeg(this.dir.angleTo(_v.copy(worldPos).sub(this.origin)));
  }

  /** True if the gaze ray passes within the sphere (radius in metres) plus a tolerance in degrees. */
  isLookingAt(worldPos, radius = 0.1, toleranceDeg = this.source === 'eyes' ? 2.5 : 1.5) {
    const dist = _v.copy(worldPos).sub(this.origin).length();
    const angularRadius = THREE.MathUtils.radToDeg(Math.atan2(radius, dist));
    return this.angleTo(worldPos) <= angularRadius + toleranceDeg;
  }

  /** Point along the gaze ray at the given distance. */
  pointAt(distance, target = new THREE.Vector3()) {
    return target.copy(this.dir).multiplyScalar(distance).add(this.origin);
  }

  get label() {
    return { eyes: 'EYE TRACKING', head: 'HEAD GAZE (no eye data)', mouse: 'MOUSE (desktop)' }[this.source];
  }
}
