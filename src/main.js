import './debug.js';
import * as THREE from 'three';
import { VRButton } from 'three/addons/webxr/VRButton.js';
import { XRControllerModelFactory } from 'three/addons/webxr/XRControllerModelFactory.js';
import { Gaze } from './gaze.js';
import { makePanel, makeDwellRing, makeGazeCursor, best } from './ui.js';
import { sfx, unlockAudio } from './sfx.js';
import orbPop from './games/orbPop.js';
import firefly from './games/firefly.js';
import laserEyes from './games/laserEyes.js';
import statues from './games/statues.js';

const GAMES = [orbPop, firefly, laserEyes, statues];
const status = document.getElementById('status');

// ---------- WebXR capability report ----------
async function reportSupport() {
  if (!window.isSecureContext) {
    status.textContent = 'Not a secure context: WebXR needs https:// or localhost (see README).';
    console.warn('Not a secure context', location.href);
    return;
  }
  if (!navigator.xr) {
    status.textContent = 'navigator.xr missing: browser has no WebXR (Frame needs SteamOS 0.5.7+ / Chromium 157+). Desktop: move mouse to look, click to act, A/D to turn.';
    console.warn('navigator.xr missing');
    return;
  }
  const vr = await navigator.xr.isSessionSupported('immersive-vr').catch(() => false);
  const ar = await navigator.xr.isSessionSupported('immersive-ar').catch(() => false);
  status.textContent = `immersive-vr: ${vr} | immersive-ar: ${ar} — desktop: mouse = gaze, click = act, A/D = turn, Esc = menu`;
  console.info(`WebXR support: immersive-vr=${vr} immersive-ar=${ar}`);
}
reportSupport();

// ---------- Renderer / scene ----------
const renderer = new THREE.WebGLRenderer({ antialias: true });
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
renderer.setSize(window.innerWidth, window.innerHeight);
renderer.xr.enabled = true;
document.body.appendChild(renderer.domElement);
document.body.appendChild(
  VRButton.createButton(renderer, { optionalFeatures: ['local-floor', 'bounded-floor', 'hand-tracking'] }),
);

const scene = new THREE.Scene();
scene.background = new THREE.Color(0x10131a);
scene.fog = new THREE.Fog(0x10131a, 8, 22);

const camera = new THREE.PerspectiveCamera(70, window.innerWidth / window.innerHeight, 0.01, 100);
camera.position.set(0, 1.6, 0); // desktop preview: standing at the origin facing -Z, like the headset
camera.rotation.order = 'YXZ';

scene.add(new THREE.HemisphereLight(0xdde6ff, 0x30303a, 2.2));
const sun = new THREE.DirectionalLight(0xffffff, 1.6);
sun.position.set(2, 4, 1);
scene.add(sun);

const floor = new THREE.Mesh(new THREE.CircleGeometry(14, 48), new THREE.MeshStandardMaterial({ color: 0x1c2029, roughness: 1, depthWrite: false }));
floor.rotation.x = -Math.PI / 2;
floor.renderOrder = -2; // drawn first without depth: nothing in these games is ever under the floor
scene.add(floor);
const grid = new THREE.GridHelper(28, 56, 0x3a4252, 0x262b36);
grid.material.depthWrite = false;
grid.renderOrder = -1;
scene.add(grid);

// Distant stars for depth cues (one draw call).
{
  const pts = [];
  for (let i = 0; i < 600; i++) {
    const v = new THREE.Vector3().randomDirection().multiplyScalar(18);
    if (v.y < -1) v.y *= -1;
    pts.push(v);
  }
  scene.add(new THREE.Points(new THREE.BufferGeometry().setFromPoints(pts), new THREE.PointsMaterial({ color: 0x8899bb, size: 0.06, fog: false })));
}

// ---------- Gaze ----------
const gaze = new Gaze(renderer, camera, renderer.domElement);
const cursor = makeGazeCursor();
scene.add(cursor);
let cursorOn = true;

// ---------- Controllers (trigger = "act", squeeze = back to menu) ----------
const modelFactory = new XRControllerModelFactory();
for (let i = 0; i < 2; i++) {
  const grip = renderer.xr.getControllerGrip(i);
  grip.add(modelFactory.createControllerModel(grip));
  scene.add(grip);
}
renderer.xr.addEventListener('sessionstart', () => {
  console.info('XR session started');
  unlockAudio();
  const session = renderer.xr.getSession();
  session.addEventListener('select', (e) => {
    if (e.inputSource.targetRayMode === 'tracked-pointer' || e.inputSource.targetRayMode === 'transient-pointer') onAction();
  });
  session.addEventListener('squeeze', () => showMenu());
  showMenu();
  pendingFace = true; // head pose isn't known until the first XR frame
});
renderer.xr.addEventListener('sessionend', () => { console.info('XR session ended'); showMenu(); });

// ---------- HUD: lazily follows the head, sits low in view ----------
const hud = makePanel({ width: 0.6, height: 0.22, font: 'bold 40px system-ui, sans-serif', bg: 'rgba(10,12,18,0.55)' });
hud.visible = false;
scene.add(hud);
const hudTarget = new THREE.Vector3();
function updateHud(dt) {
  const fwd = new THREE.Vector3(gaze.headDir.x, 0, gaze.headDir.z).normalize();
  hudTarget.copy(gaze.headOrigin).addScaledVector(fwd, 1.4);
  hudTarget.y = gaze.headOrigin.y - 0.55;
  hud.position.lerp(hudTarget, 1 - Math.exp(-dt * 3));
  hud.lookAt(gaze.headOrigin);
}

// ---------- Selectable cards (dwell or trigger) ----------
const menu = new THREE.Group();
scene.add(menu);
const cards = []; // { mesh, ring, dwell, dwellTime, onSelect }

function addCard(parent, panel, dwellTime, onSelect) {
  const ring = makeDwellRing(0.06);
  ring.position.set(0, 0, 0.01);
  panel.add(ring);
  const card = { mesh: panel, ring, dwell: 0, dwellTime, onSelect, enabledAt: 0 };
  parent.add(panel);
  cards.push(card);
  return card;
}

function buildMenu() {
  const title = makePanel({ width: 1.6, height: 0.42, bg: null, font: 'bold 44px system-ui, sans-serif',
    text: '# EYE GAMES\nLook at a game for 1 second to start (or look + trigger)' });
  title.position.set(0, 2.15, -2.2);
  menu.add(title);

  const statusPanel = makePanel({ width: 1.2, height: 0.16, bg: 'rgba(10,12,18,0.6)', font: '30px system-ui, sans-serif' });
  statusPanel.position.set(0, 1.86, -2.2);
  menu.add(statusPanel);
  menu.userData.statusPanel = statusPanel;

  GAMES.forEach((g, i) => {
    const panel = makePanel({ width: 0.7, height: 0.5, font: '28px system-ui, sans-serif', accent: '#3a4660' });
    const yaw = THREE.MathUtils.degToRad((i - 1.5) * 19);
    panel.position.set(Math.sin(yaw) * 2.2, 1.45, -Math.cos(yaw) * 2.2);
    panel.lookAt(0, 1.45, 0);
    panel.userData.game = g;
    addCard(menu, panel, 1.0, () => startGame(g));
  });

  const toggles = [
    { label: () => `Cursor: ${cursorOn ? 'ON' : 'OFF'}`, act: () => { cursorOn = !cursorOn; } },
    { label: () => `Gaze: ${gaze.forceHead ? 'HEAD (forced)' : 'auto'}`, act: () => { gaze.forceHead = !gaze.forceHead; console.info(`[gaze] forceHead=${gaze.forceHead}`); } },
  ];
  toggles.forEach((t, i) => {
    const panel = makePanel({ width: 0.5, height: 0.14, font: 'bold 28px system-ui, sans-serif', text: t.label() });
    panel.position.set((i - 0.5) * 0.6, 1.02, -2.0);
    panel.lookAt(0, 1.5, 0);
    addCard(menu, panel, 0.8, () => { t.act(); panel.setText(t.label()); sfx('tick'); });
  });
}
buildMenu();

function refreshMenuCards() {
  for (const c of cards) {
    const g = c.mesh.userData.game;
    if (g) c.mesh.setText(`# ${g.title}\n${g.blurb}\nbest: ${best.get(g.id)}`);
  }
}

// ---------- Game manager ----------
let pendingFace = false;
let mode = 'menu'; // 'menu' | 'game' | 'result'
let game = null, gameRoot = null, current = null;
const result = new THREE.Group();
scene.add(result);

function facePlayer(group) {
  // Rotate a group about the player so its -Z content appears in front of where they're facing.
  const yaw = Math.atan2(-gaze.headDir.x, -gaze.headDir.z);
  group.position.set(gaze.headOrigin.x, 0, gaze.headOrigin.z);
  group.rotation.set(0, yaw, 0);
}

function clearGame() {
  if (game?.dispose) game.dispose();
  if (gameRoot) {
    gameRoot.traverse((o) => { if (o.dispose && o !== gameRoot) o.dispose(); });
    scene.remove(gameRoot);
  }
  game = null; gameRoot = null;
  clearResult();
}

function clearResult() {
  for (let i = cards.length - 1; i >= 0; i--) {
    if (cards[i].mesh.parent === result) cards.splice(i, 1);
  }
  result.children.slice().forEach((c) => { c.dispose?.(); result.remove(c); });
}

function showMenu() {
  clearGame();
  mode = 'menu';
  menu.visible = true;
  hud.visible = false;
  refreshMenuCards();
  facePlayer(menu);
  const now = performance.now();
  cards.forEach((c) => { c.dwell = 0; c.enabledAt = now + 600; });
}

function startGame(g) {
  clearGame();
  console.info(`[game] start ${g.id} (gaze source: ${gaze.source})`);
  sfx('start');
  mode = 'game';
  menu.visible = false;
  hud.visible = true;
  hud.position.copy(gaze.headOrigin).add(new THREE.Vector3(0, -0.55, -1.4));
  gameRoot = new THREE.Group();
  scene.add(gameRoot);
  current = g;
  game = g.create({
    root: gameRoot,
    gaze,
    sfx,
    hud: (text) => hud.setText(text),
    finish: (score, detail) => finishGame(score, detail),
  });
}

function finishGame(score, detail) {
  if (mode !== 'game') return;
  mode = 'result';
  const prev = best.get(current.id);
  const isBest = score > prev;
  if (isBest) best.set(current.id, score);
  console.info(`[game] ${current.id} finished score=${score} best=${Math.max(prev, score)} gaze=${gaze.source}`);
  sfx(isBest ? 'win' : 'end');
  hud.visible = false;
  if (gameRoot) gameRoot.visible = false; // don't leave a statue standing in your face

  facePlayer(result);
  const panel = makePanel({ width: 1.2, height: 0.6, font: '34px system-ui, sans-serif', accent: isBest ? '#ffd34d' : '#3a4660',
    text: `# ${current.title}: ${score}\n${isBest ? 'NEW BEST!' : `best: ${Math.max(prev, score)}`}\n${detail}` });
  panel.position.set(0, 1.65, -2);
  result.add(panel);

  const again = makePanel({ width: 0.5, height: 0.18, font: 'bold 34px system-ui, sans-serif', text: 'Play again' });
  again.position.set(-0.3, 1.18, -1.95);
  again.lookAt(0, 1.6, 0);
  const back = makePanel({ width: 0.5, height: 0.18, font: 'bold 34px system-ui, sans-serif', text: 'Menu' });
  back.position.set(0.3, 1.18, -1.95);
  back.lookAt(0, 1.6, 0);
  const g = current;
  const now = performance.now();
  addCard(result, again, 1.0, () => startGame(g)).enabledAt = now + 1200;
  addCard(result, back, 1.0, () => showMenu()).enabledAt = now + 1200;
}

// Trigger / click: instantly select whichever card the player is looking at.
function onAction() {
  unlockAudio();
  if (mode === 'game') return;
  const now = performance.now();
  for (const c of cards) {
    if (!c.mesh.visible || !isVisible(c.mesh) || now < c.enabledAt) continue;
    if (lookingAtCard(c)) { c.onSelect(); return; }
  }
}

function isVisible(obj) {
  for (let o = obj; o; o = o.parent) if (!o.visible) return false;
  return true;
}

const _wp = new THREE.Vector3();
function lookingAtCard(c) {
  const w = c.mesh.geometry.parameters.width, h = c.mesh.geometry.parameters.height;
  return gaze.isLookingAt(c.mesh.getWorldPosition(_wp), Math.min(w, h) * 0.5, 2 + Math.abs(w - h) * 6);
}

function updateCards(dt) {
  const now = performance.now();
  for (const c of cards) {
    if (!isVisible(c.mesh)) { c.dwell = 0; c.ring.progress = 0; continue; }
    const looking = now >= c.enabledAt && lookingAtCard(c);
    c.dwell = looking ? c.dwell + dt : Math.max(0, c.dwell - dt * 3);
    c.ring.progress = c.dwell / c.dwellTime;
    c.mesh.scale.setScalar(THREE.MathUtils.lerp(c.mesh.scale.x, looking ? 1.06 : 1, 0.2));
    if (c.dwell >= c.dwellTime) {
      c.dwell = 0; c.ring.progress = 0;
      c.onSelect();
      return; // selection may rebuild the card list
    }
  }
}

// ---------- Desktop controls ----------
renderer.domElement.addEventListener('click', () => onAction());
const keys = new Set();
window.addEventListener('keydown', (e) => {
  keys.add(e.key.toLowerCase());
  if (e.key === 'Escape') showMenu();
  if (e.key.toLowerCase() === 'c') cursorOn = !cursorOn;
});
window.addEventListener('keyup', (e) => keys.delete(e.key.toLowerCase()));

// ---------- Loop ----------
const clock = new THREE.Clock();
let frames = 0, fpsTimer = 0, statusTimer = 0;
showMenu();

renderer.setAnimationLoop(() => {
  const dt = Math.min(clock.getDelta(), 0.1);

  if (!renderer.xr.isPresenting) {
    const turn = (keys.has('a') || keys.has('arrowleft') ? 1 : 0) - (keys.has('d') || keys.has('arrowright') ? 1 : 0);
    camera.rotation.y += turn * dt * 1.8;
  }

  gaze.update(dt);
  if (pendingFace && renderer.xr.isPresenting && gaze.source !== 'mouse') {
    pendingFace = false;
    facePlayer(menu);
  }

  cursor.visible = cursorOn;
  if (cursorOn) {
    gaze.pointAt(1.5, cursor.position);
    cursor.lookAt(gaze.origin);
    cursor.material.color.setHex(gaze.source === 'eyes' ? 0x7cf2ff : 0xffffff);
  }

  if (mode === 'game' && game) game.update(dt);
  if (mode !== 'game') updateCards(dt);
  if (hud.visible) updateHud(dt);

  statusTimer -= dt;
  if (statusTimer <= 0 && menu.visible) {
    statusTimer = 0.5;
    menu.userData.statusPanel.setText(`Gaze source: ${gaze.label}`, { fg: gaze.source === 'eyes' ? '#7cf2ff' : '#e8ecf4' });
  }

  renderer.render(scene, camera);

  frames++; fpsTimer += dt;
  if (fpsTimer >= 5) {
    if (renderer.xr.isPresenting) console.log(`fps ~${Math.round(frames / fpsTimer)} mode=${mode} gaze=${gaze.source}`);
    frames = 0; fpsTimer = 0;
  }
});

window.addEventListener('resize', () => {
  camera.aspect = window.innerWidth / window.innerHeight;
  camera.updateProjectionMatrix();
  renderer.setSize(window.innerWidth, window.innerHeight);
});

// Dev-only hook for automated smoke tests and console poking.
if (import.meta.env.DEV) window.__eye = { hud, scene, startGame, showMenu, GAMES, gaze, camera, cards, get mode() { return mode; } };
