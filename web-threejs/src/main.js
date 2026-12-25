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
sun.shadow.bias = -0.0005;
sun.shadow.normalBias = 0.03;
sun.shadow.camera.left = -8;
sun.shadow.camera.right = 8;
sun.shadow.camera.top = 8;
sun.shadow.camera.bottom = -8;
scene.add(sun);
scene.add(sun.target);

// 坂の見た目。上面が解析的な高さ関数と一致する三角柱にする。
function wedgeGeometry(run, height, width) {
  const w = width / 2;
  const vertices = new Float32Array([
    0, 0, -w, run, height, -w, run, -0.05, -w, 0, -0.05, -w,
    0, 0, w, run, height, w, run, -0.05, w, 0, -0.05, w,
  ]);
  const indices = [
    0, 1, 5, 0, 5, 4,
    3, 7, 6, 3, 6, 2,
    0, 4, 7, 0, 7, 3,
    1, 2, 6, 1, 6, 5,
    0, 3, 2, 0, 2, 1,
    4, 5, 6, 4, 6, 7,
  ];
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute("position", new THREE.BufferAttribute(vertices, 3));
  geometry.setIndex(indices);
  // 頂点を共有したまま法線を計算すると稜線が平滑化されてぼやけるため、
  // 面ごとに頂点を分けてから法線を計算する。
  const flat = geometry.toNonIndexed();
  flat.computeVertexNormals();
  return flat;
}

// コースの見た目。地面、坂、台、階段を箱と斜面で作る。
// 上面の位置は高さ関数と一致させたまま、踏面・蹴上げ・段鼻の色分けと
// 坂の横縞で段差が映像から読めるようにする（見た目だけの変更）。
function buildCourse() {
  const group = new THREE.Group();
  const groundMat = new THREE.MeshStandardMaterial({ color: 0x6b7a5e });
  const treadMat = new THREE.MeshStandardMaterial({ color: 0xc2b294 });
  const riserMat = new THREE.MeshStandardMaterial({ color: 0x5d5240 });
  const sideMat = new THREE.MeshStandardMaterial({ color: 0x8a7c64 });
  const slopeMat = new THREE.MeshStandardMaterial({ color: 0xa89a7c, side: THREE.DoubleSide });
  const markMat = new THREE.MeshStandardMaterial({ color: 0x3d362c });
  const edgeMat = new THREE.LineBasicMaterial({ color: 0x453d30 });
  const ground = new THREE.Mesh(new THREE.PlaneGeometry(120, 120), groundMat);
  ground.rotation.x = -Math.PI / 2;
  ground.position.set(0, -0.001, -20);
  ground.receiveShadow = true;
  group.add(ground);

  // 2m間隔の地面目印（接地と移動量を読むため）
  const grid = new THREE.GridHelper(80, 40, 0x55634c, 0x5d6c53);
  grid.position.set(0, 0.001, -20);
  group.add(grid);

  // 箱の面ごとの色。上面は踏面、進行方向（-axis側）の面は蹴上げとして暗くする。
  // BoxGeometryのマテリアル順は +x, -x, +y, -y, +z, -z。
  function boxMaterials(axis) {
    return axis === "z"
      ? [sideMat, sideMat, treadMat, sideMat, sideMat, riserMat]
      : [sideMat, riserMat, treadMat, sideMat, sideMat, sideMat];
  }

  function addBox(parts, axis, width, height, depth, x, y, z) {
    const geometry = new THREE.BoxGeometry(width, height, depth);
    const mesh = new THREE.Mesh(geometry, boxMaterials(axis));
    mesh.position.set(x, y, z);
    const edges = new THREE.LineSegments(new THREE.EdgesGeometry(geometry), edgeMat);
    mesh.add(edges);
    parts.push(mesh);
    return mesh;
  }

  // 段鼻の帯。踏面の前端に濃色の細い帯を置いて段の境目を示す。
  function addNosing(parts, axis, width, topY, frontAlong, center) {
    const depth = 0.06;
    const geometry = axis === "z"
      ? new THREE.BoxGeometry(width, 0.008, depth)
      : new THREE.BoxGeometry(depth, 0.008, width);
    const mesh = new THREE.Mesh(geometry, markMat);
    if (axis === "z") {
      mesh.position.set(center, topY + 0.004, frontAlong + depth / 2);
    } else {
      mesh.position.set(frontAlong + depth / 2, topY + 0.004, center);
    }
    mesh.castShadow = false;
    mesh.receiveShadow = true;
    parts.push(mesh);
  }

  for (const course of [COURSE.main, COURSE.preview]) {
    const width = course.corridorHalf * 2;
    const { slopeRun, slopeHeight, platformRun, stairSteps, stairTread, stairRise } = COURSE;
    const parts = [];

    // 坂。横縞と進行レーンは坂のローカル座標（xが登り方向）で子として置く。
    const slope = new THREE.Mesh(wedgeGeometry(slopeRun, slopeHeight, width), slopeMat);
    const angle = Math.atan2(slopeHeight, slopeRun);
    for (let i = 1; i <= 4; i++) {
      const t = i / 5;
      const stripe = new THREE.Mesh(new THREE.BoxGeometry(0.07, 0.008, width), markMat);
      stripe.rotation.z = angle;
      stripe.position.set(t * slopeRun, t * slopeHeight + 0.004, 0);
      stripe.castShadow = false;
      stripe.receiveShadow = true;
      slope.add(stripe);
    }
    const slopeLen = Math.hypot(slopeRun, slopeHeight);
    for (const lane of [-0.8, 0.8]) {
      const line = new THREE.Mesh(new THREE.BoxGeometry(slopeLen, 0.008, 0.05), markMat);
      line.rotation.z = angle;
      line.position.set(slopeRun / 2, slopeHeight / 2 + 0.004, lane);
      line.castShadow = false;
      line.receiveShadow = true;
      slope.add(line);
    }
    parts.push(slope);

    // 台と階段。alongは進行方向の座標（slopeStartから負方向へ進む）。
    const platformAlong = course.slopeStart - slopeRun - platformRun / 2;
    const platformFront = course.slopeStart - slopeRun - platformRun;
    if (course.axis === "z") {
      slope.rotation.y = Math.PI / 2;
      slope.position.set(course.corridorCenter, 0, course.slopeStart);
      addBox(parts, "z", width, slopeHeight, platformRun,
        course.corridorCenter, slopeHeight / 2, platformAlong);
      addNosing(parts, "z", width, slopeHeight, platformFront, course.corridorCenter);
      for (let i = 0; i < stairSteps; i++) {
        const h = slopeHeight - (i + 1) * stairRise;
        const along = platformFront - stairTread * (i + 0.5);
        const front = platformFront - stairTread * (i + 1);
        if (h > 0) {
          addBox(parts, "z", width, h, stairTread, course.corridorCenter, h / 2, along);
        }
        // 最終段は高さ0で箱が退化するため、地面の帯だけで着地を示す。
        addNosing(parts, "z", width, Math.max(h, 0), front, course.corridorCenter);
      }
    } else {
      slope.rotation.y = Math.PI;
      slope.position.set(course.slopeStart, 0, course.corridorCenter);
      addBox(parts, "x", platformRun, slopeHeight, width,
        platformAlong, slopeHeight / 2, course.corridorCenter);
      addNosing(parts, "x", width, slopeHeight, platformFront, course.corridorCenter);
      for (let i = 0; i < stairSteps; i++) {
        const h = slopeHeight - (i + 1) * stairRise;
        const along = platformFront - stairTread * (i + 0.5);
        const front = platformFront - stairTread * (i + 1);
        if (h > 0) {
          addBox(parts, "x", stairTread, h, width, along, h / 2, course.corridorCenter);
        }
        addNosing(parts, "x", width, Math.max(h, 0), front, course.corridorCenter);
      }
    }
    for (const part of parts) {
      if (part.castShadow !== false) part.castShadow = true;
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

// 評価規約の共通カメラ（正面・側面5.5m、斜め(3.9, 1.3, 3.9)m、FOV 50、
// 注視点は地面+1.1m）から距離だけ0.7倍に寄せた局所逸脱。
// 段差と足元が映像から読めるよう、体が画面高さの約5割になる距離にした。
const CAMERA_OFFSETS = {
  front: new THREE.Vector3(0, 0.35, -3.85),
  side: new THREE.Vector3(3.85, 0.35, 0),
  diag: new THREE.Vector3(2.73, 0.91, 2.73),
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
