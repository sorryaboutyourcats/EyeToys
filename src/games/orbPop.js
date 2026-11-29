// ORB POP - dwell selection. Look at an orb until its ring fills to pop it.
// Orbs shrink and dwell time drops as the round goes on. Popping quickly keeps a combo.
import * as THREE from 'three';
import { makeDwellRing, placeAround } from '../ui.js';

const ROUND = 45;

export default {
  id: 'orbpop',
  title: 'Orb Pop',
  blurb: 'Look at orbs to pop them.\n45 seconds. Chain pops for combo.',
  create(ctx) {
    const { root, gaze, sfx } = ctx;
    const geo = new THREE.IcosahedronGeometry(1, 2);
    const orbs = [];
    let time = 0, score = 0, combo = 0, spawnTimer = 0, lastPop = -9;
    const center = gaze.headOrigin.clone();

    function spawn() {
      const progress = time / ROUND;
      const radius = THREE.MathUtils.lerp(0.13, 0.06, progress);
      const mat = new THREE.MeshStandardMaterial({
        color: new THREE.Color().setHSL(Math.random(), 0.75, 0.55),
        emissive: 0x000000, roughness: 0.35,
      });
      const orb = new THREE.Mesh(geo, mat);
      orb.scale.setScalar(0.001);
      placeAround(orb, center, THREE.MathUtils.randFloat(-50, 50), THREE.MathUtils.randFloat(-18, 28), THREE.MathUtils.randFloat(1.8, 2.8));
      const ring = makeDwellRing(radius * 1.6);
      ring.position.copy(orb.position);
      root.add(orb, ring);
      orbs.push({ orb, ring, radius, dwell: 0, age: 0, life: THREE.MathUtils.lerp(6, 3.2, progress), popping: 0 });
    }

    for (let i = 0; i < 3; i++) spawn();

    return {
      update(dt) {
        time += dt;
        const progress = Math.min(time / ROUND, 1);
        const dwellNeeded = THREE.MathUtils.lerp(0.45, 0.25, progress);
        spawnTimer -= dt;
        const alive = orbs.filter((o) => !o.popping).length;
        if (spawnTimer <= 0 && alive < 6) { spawn(); spawnTimer = THREE.MathUtils.lerp(0.9, 0.45, progress); }

        for (let i = orbs.length - 1; i >= 0; i--) {
          const o = orbs[i];
          o.ring.lookAt(gaze.headOrigin);
          if (o.popping) {
            o.popping += dt;
            o.orb.scale.setScalar(o.radius * (1 + o.popping * 6));
            o.orb.material.opacity = 1 - o.popping * 5;
            if (o.popping > 0.2) { remove(i); }
            continue;
          }
          o.age += dt;
          const grow = Math.min(o.age * 5, 1);
          const fade = o.age > o.life - 0.5 ? (o.life - o.age) / 0.5 : 1;
          o.orb.scale.setScalar(o.radius * grow * Math.max(fade, 0.01));
          o.orb.position.y += Math.sin(time * 2 + i) * 0.0008;
          o.ring.position.copy(o.orb.position);

          const looking = gaze.isLookingAt(o.orb.position, o.radius);
          o.dwell = looking ? o.dwell + dt : Math.max(0, o.dwell - dt * 2);
          o.ring.progress = o.dwell / dwellNeeded;
          o.orb.material.emissive.setScalar(looking ? 0.25 : 0);

          if (o.dwell >= dwellNeeded) {
            combo = time - lastPop < 1.5 ? combo + 1 : 1;
            lastPop = time;
            score += combo;
            sfx('pop', combo);
            o.popping = 0.001;
            o.orb.material.transparent = true;
            o.ring.visible = false;
          } else if (o.age >= o.life) {
            combo = 0;
            remove(i);
          }
        }
        ctx.hud(`# ${score}\ncombo x${combo}   ${Math.ceil(ROUND - time)}s`);
        if (time >= ROUND) ctx.finish(score, `You popped your way to ${score}.`);
      },
      dispose() { geo.dispose(); },
    };

    function remove(i) {
      const o = orbs[i];
      root.remove(o.orb, o.ring);
      o.orb.material.dispose();
      orbs.splice(i, 1);
    }
  },
};
