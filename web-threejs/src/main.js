// ブラウザ側の表示と操作。シミュレーションは sim.js と共通で、
// 固定60fpsで進める。録画時は tools/record.mjs がフレームごとに進める。

import * as THREE from "three";
import {
  COURSE,
  DT,
  PREVIEW_SCENARIO,
  SPEEDS,
  Sim,
  groundHeight,
  loadCharacter,
} from "./sim.js";

const params = new URLSearchParams(location.search);
const preview = params.has("preview");
const cameraName = params.get("camera") || "diag";

const renderer = new THREE.WebGLRenderer({ antialias: true });
renderer.setSize(960, 540);
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFSoftShadowMap;
document.body.appendChild(renderer.domElement);

const scene = new THREE.Scene();
scene.background = new THREE.Color(0x8fa3b8);
scene.fog = new THREE.Fog(0x8fa3b8, 30, 90);

const camera = new THREE.PerspectiveCamera(50, 960 / 540, 0.1, 200);

scene.add(new THREE.HemisphereLight(0xffffff, 0x4a5a48, 1.1));
const sun = new THREE.DirectionalLight(0xffffff, 2.2);
sun.position.set(6, 12, 4);
sun.castShadow = true;
sun.shadow.camera.left = -8;
sun.shadow.camera.right = 8;
sun.shadow.camera.top = 8;
sun.shadow.camera.bottom = -8;
scene.add(sun);
scene.add(sun.target);

// コースの見た目。地面、坂、台、階段を箱と斜面で作る。
function buildCourse() {
  const group = new THREE.Group();
  const groundMat = new THREE.MeshStandardMaterial({ color: 0x6b7a5e });
  const featureMat = new THREE.MeshStandardMaterial({ color: 0x9a8f7a });
  const ground = new THREE.Mesh(new THREE.PlaneGeometry(120, 120), groundMat);
  ground.rotation.x = -Math.PI / 2;
  ground.position.set(0, -0.001, -20);
  ground.receiveShadow = true;
  group.add(ground);

  // 2m間隔の地面目印（接地と移動量を読むため）
  const grid = new THREE.GridHelper(80, 40, 0x55634c, 0x5d6c53);
  grid.position.set(0, 0.001, -20);
  group.add(grid);

  for (const course of [COURSE.main, COURSE.preview]) {
    const width = course.corridorHalf * 2;
    const { slopeRun, slopeHeight, platformRun, stairSteps, stairTread, stairRise } = COURSE;
    const totalRun = slopeRun + platformRun + stairSteps * stairTread;
    // 坂: 斜面を箱の回転で近似する
    const slopeLen = Math.hypot(slopeRun, slopeHeight);
    const slope = new THREE.Mesh(new THREE.BoxGeometry(width, 0.1, slopeLen), featureMat);
    const angle = Math.atan2(slopeHeight, slopeRun);
    // 台
    const platform = new THREE.Mesh(
      new THREE.BoxGeometry(width, slopeHeight, platformRun),
      featureMat,
    );
    const parts = [];
    if (course.axis === "z") {
      slope.rotation.x = -angle;
      slope.position.set(
        course.corridorCenter,
        slopeHeight / 2 - 0.05,
        course.slopeStart - slopeRun / 2,
      );
      platform.position.set(
        course.corridorCenter,
        slopeHeight / 2,
        course.slopeStart - slopeRun - platformRun / 2,
      );
      parts.push(slope, platform);
      for (let i = 0; i < stairSteps; i++) {
        const h = slopeHeight - (i + 1) * stairRise;
        const step = new THREE.Mesh(new THREE.BoxGeometry(width, h, stairTread), featureMat);
        step.position.set(
          course.corridorCenter,
          h / 2,
          course.slopeStart - slopeRun - platformRun - stairTread * (i + 0.5),
        );
        parts.push(step);
      }
    } else {
      slope.rotation.z = angle;
      slope.geometry = new THREE.BoxGeometry(slopeLen, 0.1, width);
      slope.position.set(
        course.slopeStart - slopeRun / 2,
        slopeHeight / 2 - 0.05,
        course.corridorCenter,
      );
      platform.geometry = new THREE.BoxGeometry(platformRun, slopeHeight, width);
      platform.position.set(
        course.slopeStart - slopeRun - platformRun / 2,
        slopeHeight / 2,
        course.corridorCenter,
      );
      parts.push(slope, platform);
      for (let i = 0; i < stairSteps; i++) {
        const h = slopeHeight - (i + 1) * stairRise;
        const step = new THREE.Mesh(new THREE.BoxGeometry(stairTread, h, width), featureMat);
        step.position.set(
          course.slopeStart - slopeRun - platformRun - stairTread * (i + 0.5),
          h / 2,
          course.corridorCenter,
        );
        parts.push(step);
      }
    }
    void totalRun;
    for (const part of parts) {
      part.castShadow = true;
      part.receiveShadow = true;
      group.add(part);
    }
  }
  return group;
}
scene.add(buildCourse());

const character = await loadCharacter(async (path) => {
  const response = await fetch("assets/" + path);
  if (!response.ok) throw new Error("failed to load " + path);
  return response.arrayBuffer();
});
character.model.traverse((obj) => {
  if (obj.isMesh) {
    obj.castShadow = true;
    obj.receiveShadow = false;
  }
});
scene.add(character.group);

const sim = new Sim(character);

const CAMERA_OFFSETS = {
  front: new THREE.Vector3(0, 0.5, -5.5),
  side: new THREE.Vector3(5.5, 0.5, 0),
  diag: new THREE.Vector3(3.9, 1.3, 3.9),
};

function updateCamera(name) {
  const target = new THREE.Vector3(
    sim.pos.x,
    groundHeight(sim.pos.x, sim.pos.z) + sim.jumpY + 1.1,
    sim.pos.z,
  );
  const offset = CAMERA_OFFSETS[name].clone();
  offset.applyAxisAngle(new THREE.Vector3(0, 1, 0), sim.yaw);
  camera.position.copy(target).add(offset);
  camera.lookAt(target);
  sun.position.set(sim.pos.x + 6, 12, sim.pos.z + 4);
  sun.target.position.set(sim.pos.x, 0, sim.pos.z);
}

function render(name) {
  updateCamera(name);
  renderer.render(scene, camera);
}

// 代表カットの録画用。固定ステップを1フレームずつ進めて描画する。
let previewState = null;
function startPreview() {
  sim.reset();
  previewState = { segmentIndex: 0, frameInSegment: 0, done: false };
}
function stepPreview() {
  if (!previewState) startPreview();
  const seg = PREVIEW_SCENARIO[previewState.segmentIndex];
  if (!seg) {
    previewState.done = true;
    return true;
  }
  sim.step({ ...seg.input });
  previewState.frameInSegment += 1;
  if (previewState.frameInSegment >= Math.round(seg.seconds * 60)) {
    previewState.segmentIndex += 1;
    previewState.frameInSegment = 0;
    if (previewState.segmentIndex >= PREVIEW_SCENARIO.length) {
      previewState.done = true;
    }
  }
  return previewState.done;
}

// tools/record.mjs から呼ばれる。フレームをJPEGでサーバへ送る。
window.__record = async (name) => {
  startPreview();
  let index = 0;
  const pending = [];
  for (;;) {
    const done = stepPreview();
    render(name);
    const blob = await new Promise((resolve) =>
      renderer.domElement.toBlob(resolve, "image/jpeg", 0.88),
    );
    pending.push(fetch("/frame/" + name + "/" + index, { method: "POST", body: blob }));
    if (pending.length >= 120) await Promise.all(pending.splice(0));
    index += 1;
    if (done) break;
  }
  await Promise.all(pending);
  return index;
};
window.__previewFrames = PREVIEW_SCENARIO.reduce(
  (sum, seg) => sum + Math.round(seg.seconds * 60),
  0,
);

if (preview) {
  startPreview();
  render(cameraName);
} else {
  // 自由操作デモ: WASD移動、Shift走行、Space跳躍、Cしゃがみ
  const keys = new Set();
  addEventListener("keydown", (e) => keys.add(e.code));
  addEventListener("keyup", (e) => keys.delete(e.code));
  let last = performance.now();
  let accumulator = 0;
  const tick = (now) => {
    accumulator += Math.min(0.1, (now - last) / 1000);
    last = now;
    while (accumulator >= DT) {
      accumulator -= DT;
      let x = 0;
      let z = 0;
      if (keys.has("KeyW")) z -= 1;
      if (keys.has("KeyS")) z += 1;
      if (keys.has("KeyA")) x -= 1;
      if (keys.has("KeyD")) x += 1;
      const crouch = keys.has("KeyC");
      let input = { moveAngle: null, targetSpeed: 0, clip: crouch ? "crouch" : null };
      if (x !== 0 || z !== 0) {
        const moveAngle = Math.atan2(-x, -z);
        const run = keys.has("ShiftLeft") || keys.has("ShiftRight");
        input = {
          moveAngle,
          targetSpeed: crouch ? SPEEDS.crouch : run ? SPEEDS.run : SPEEDS.walk,
          clip: crouch ? "crouch" : null,
          jump: keys.has("Space"),
        };
      } else if (keys.has("Space")) {
        input.jump = true;
      }
      sim.step(input);
    }
    render("diag");
    requestAnimationFrame(tick);
  };
  requestAnimationFrame(tick);
}
