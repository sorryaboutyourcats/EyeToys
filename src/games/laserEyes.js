// LASER EYES - your gaze is a burning beam. Drones fly at you from the front;
// hold your eyes on one to melt it before it gets close. Three hits and you're out.
import * as THREE from 'three';
import { placeAround } from '../ui.js';

export default {
  id: 'laser',
  title: 'Laser Eyes',
  blurb: 'Your gaze is a laser. Stare drones\ndown before they reach you. 3 lives.',
  create(ctx) {
    const { root, gaze, sfx } = ctx;
    const center = gaze.headOrigin.clone();
    const geo = new THREE.OctahedronGeometry(0.12, 0);
    const drones = [];
    let time = 0, kills = 0, lives = 3, spawnTimer = 1, hurtFlash = 0, burnSfx = 0;

    // Beam: a thin line from just under the eyes to the target.
    const beamGeo = new THREE.BufferGeometry().setFromPoints([new THREE.Vector3(), new THREE.Vector3()]);
    const beam = new THREE.Line(beamGeo, new THREE.LineBasicMaterial({ color: 0xff3355, transparent: true, opacity: 0.9 }));
    beam.frustumCulled = false;
    root.add(beam);

    // Red vignette sphere around the head for damage feedback.
    const hurt = new THREE.Mesh(
      new THREE.SphereGeometry(0.4, 16, 12),
      new THREE.MeshBasicMaterial({ color: 0xff0000, transparent: true, opacity: 0, side: THREE.BackSide, depthTest: false }),
    );
    hurt.renderOrder = 30;
    root.add(hurt);

    function spawn() {
      const level = 1 + time / 20;
      const mat = new THREE.MeshStandardMaterial({ color: 0x55e0ff, emissive: 0x000000, flatShading: true, metalness: 0.3, roughness: 0.4 });
      const d = new THREE.Mesh(geo, mat);
      placeAround(d, center, THREE.MathUtils.randFloat(-55, 55), THREE.MathUtils.randFloat(-10, 25), 9);
      const toward = center.clone().sub(d.position).normalize();
      root.add(d);
      drones.push({
        mesh: d, hp: 1, toward,
        speed: THREE.MathUtils.randFloat(0.7, 1.1) * Math.min(level, 3),
        wobble: Math.random() * 10,
        dying: 0,
      });
    }

    return {
      update(dt) {
        time += dt;
        spawnTimer -= dt;
        if (spawnTimer <= 0) { spawn(); spawnTimer = Math.max(0.6, 2.4 - time / 25); }

        // Pick the target: the drone closest to the gaze ray (within tolerance).
        let target = null, bestAngle = Infinity;
        for (const d of drones) {
          if (d.dying) continue;
          if (gaze.isLookingAt(d.mesh.position, 0.14)) {
            const a = gaze.angleTo(d.mesh.position);
            if (a < bestAngle) { bestAngle = a; target = d; }
          }
        }

        for (let i = drones.length - 1; i >= 0; i--) {
          const d = drones[i];
          if (d.dying) {
            d.dying += dt;
            d.mesh.scale.setScalar(1 + d.dying * 8);
            d.mesh.material.opacity = 1 - d.dying * 4;
            if (d.dying > 0.25) { root.remove(d.mesh); d.mesh.material.dispose(); drones.splice(i, 1); }
            continue;
          }
          d.mesh.position.addScaledVector(d.toward, d.speed * dt);
          d.mesh.position.y += Math.sin(time * 3 + d.wobble) * 0.004;
          d.mesh.rotation.y += dt * 2;
          d.mesh.rotation.x += dt * 1.3;

          if (d === target) {
            d.hp -= dt / 0.7; // ~0.7s of sustained gaze to destroy
            burnSfx -= dt;
            if (burnSfx <= 0) { sfx('burn'); burnSfx = 0.12; }
          }
          d.mesh.material.color.setHSL(0.53 * Math.max(d.hp, 0), 0.9, 0.55);
          d.mesh.material.emissive.setScalar(d === target ? 0.35 : 0);

          if (d.hp <= 0) {
            kills++; sfx('pop', 1 + (kills % 5));
            d.dying = 0.001; d.mesh.material.transparent = true;
          } else if (d.mesh.position.distanceTo(gaze.headOrigin) < 0.9) {
            lives--; hurtFlash = 1; sfx('bad');
            root.remove(d.mesh); d.mesh.material.dispose(); drones.splice(i, 1);
          }
        }

        // Beam visuals
        beam.visible = !!target;
        if (target) {
          const start = gaze.headOrigin.clone().add(new THREE.Vector3(0, -0.08, 0));
          beamGeo.attributes.position.setXYZ(0, start.x, start.y, start.z);
          const p = target.mesh.position;
          beamGeo.attributes.position.setXYZ(1, p.x, p.y, p.z);
          beamGeo.attributes.position.needsUpdate = true;
          beam.material.opacity = 0.6 + Math.random() * 0.4;
        }
        hurt.position.copy(gaze.headOrigin);
        hurtFlash = Math.max(0, hurtFlash - dt * 2);
        hurt.material.opacity = hurtFlash * 0.45;

        ctx.hud(`# ${kills}\n${'♥ '.repeat(Math.max(lives, 0))}  ${Math.floor(time)}s`);
        if (lives <= 0) ctx.finish(kills, `Survived ${Math.floor(time)} seconds.`);
      },
      dispose() { geo.dispose(); beamGeo.dispose(); hurt.geometry.dispose(); },
    };
  },
};
