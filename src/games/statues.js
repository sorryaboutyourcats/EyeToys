// STATUES - they only move when you're not looking at them. They surround you
// (turn around!), and more appear over time. With real eye tracking, peripheral
// vision doesn't count: a statue at the edge of your view still creeps closer.
import * as THREE from 'three';

const START_DIST = 6;
const CATCH_DIST = 0.85;

export default {
  id: 'statues',
  title: 'Statues',
  blurb: 'They move only when unseen.\nThey are behind you too. Survive.',
  create(ctx) {
    const { root, gaze, sfx } = ctx;
    const center = gaze.headOrigin.clone();
    const stone = new THREE.MeshStandardMaterial({ color: 0x9a968c, roughness: 0.95, flatShading: true });
    const eyeMat = new THREE.MeshBasicMaterial({ color: 0xff2a2a });
    const bodyGeo = new THREE.CylinderGeometry(0.16, 0.24, 1.3, 7);
    const headGeo = new THREE.IcosahedronGeometry(0.15, 0);
    const eyeGeo = new THREE.SphereGeometry(0.022, 6, 4);
    const statues = [];
    let time = 0, nextSpawn = 0, heartbeat = 0;

    function spawn(yawDeg) {
      const g = new THREE.Group();
      const body = new THREE.Mesh(bodyGeo, stone); body.position.y = 0.65;
      const head = new THREE.Mesh(headGeo, stone); head.position.y = 1.45;
      const eyes = new THREE.Group();
      for (const x of [-0.055, 0.055]) {
        const e = new THREE.Mesh(eyeGeo, eyeMat); e.position.set(x, 1.48, 0.13); eyes.add(e);
      }
      g.add(body, head, eyes);
      const yaw = THREE.MathUtils.degToRad(yawDeg);
      g.position.set(center.x + Math.sin(yaw) * START_DIST, 0, center.z - Math.cos(yaw) * START_DIST);
      root.add(g);
      statues.push({ g, eyes, seen: false, speed: 0.45 + statues.length * 0.05 });
    }

    // Start with three spread around you, one of them behind.
    spawn(0); spawn(130); spawn(-130);
    nextSpawn = 15;

    const look = new THREE.Vector3();
    return {
      update(dt) {
        time += dt;
        nextSpawn -= dt;
        if (nextSpawn <= 0 && statues.length < 7) {
          // Spawn where the player isn't looking.
          const headYaw = THREE.MathUtils.radToDeg(Math.atan2(gaze.headDir.x, -gaze.headDir.z));
          spawn(headYaw + 180 + THREE.MathUtils.randFloat(-60, 60));
          nextSpawn = 13;
          sfx('blink');
        }

        let closest = Infinity;
        const head = gaze.headOrigin;
        for (const s of statues) {
          look.set(s.g.position.x, 0.9, s.g.position.z);
          // Generous body-sized target; with eye tracking it's a tight cone on purpose.
          s.seen = gaze.isLookingAt(look, 0.45, gaze.source === 'eyes' ? 6 : 12);
          const flat = new THREE.Vector3(head.x - s.g.position.x, 0, head.z - s.g.position.z);
          const dist = flat.length();
          closest = Math.min(closest, dist);
          if (!s.seen) {
            const accel = 1 + time / 40;
            s.g.position.addScaledVector(flat.normalize(), s.speed * accel * dt);
          }
          s.g.lookAt(head.x, 0, head.z);
          s.eyes.visible = !s.seen; // eyes glow only while they're moving
          if (dist < CATCH_DIST) {
            sfx('bad');
            ctx.finish(Math.floor(time), `Caught after ${time.toFixed(1)} seconds.\n${statues.length} statues were hunting you.`);
            return;
          }
        }

        // Heartbeat speeds up as the nearest statue closes in.
        heartbeat -= dt;
        const urgency = THREE.MathUtils.clamp(1 - (closest - CATCH_DIST) / (START_DIST - CATCH_DIST), 0, 1);
        if (heartbeat <= 0) { sfx('heart', urgency); heartbeat = THREE.MathUtils.lerp(1.1, 0.3, urgency); }

        ctx.hud(`# ${Math.floor(time)}s\nnearest ${closest.toFixed(1)}m   statues ${statues.length}`);
      },
      dispose() { [stone, eyeMat, bodyGeo, headGeo, eyeGeo].forEach((x) => x.dispose()); },
    };
  },
};
