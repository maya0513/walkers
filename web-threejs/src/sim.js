// web-threejs のシミュレーションと計測のコア。
// ブラウザ描画と Node 計測で同一コードを使い、固定60fpsで進める。
// 制御は素朴な速度駆動 in-place で、足IKは入れない（対照実験のため）。

import * as THREE from "three";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import { MeshoptDecoder } from "three/addons/libs/meshopt_decoder.module.js";

export const DT = 1 / 60;

// 目標速度は godot-mesh2motion と同じ値に揃える（クリップの自然速度として
// 先行実装が採用した値）。加速・減速の定数も同じ値にする。
export const SPEEDS = {
  walk: 0.98,
  run: 2.74,
  back: 1.02,
  strafe: 0.8,
  crouch: 0.56,
};
export const ACCEL = 8.0;
export const DECEL = 10.0;
export const TURN_RATE = Math.PI * 2; // 360度/秒
export const GRAVITY = 9.8;
export const JUMP_VELOCITY = 3.2;

export const CLIP_FILES = {
  idle: "idle-subtle.glb",
  walk: "walk-female.glb",
  run: "run-female.glb",
  back: "walk-backwards.glb",
  strafeL: "strafe-left.glb",
  strafeR: "strafe-right.glb",
  jump: "jump-2.glb",
  crouchIdle: "crouch-idle.glb",
  crouchWalk: "crouch-walk.glb",
};

// 評価コースの地形。坂と階段は解析的な高さ関数で持ち、衝突判定はしない。
// 本コースは -Z 方向、代表カット用は -X 方向に同じ形を置く。
export const COURSE = {
  main: { axis: "z", corridorCenter: 0, corridorHalf: 1.5, slopeStart: -30.0 },
  preview: { axis: "x", corridorCenter: -9.65, corridorHalf: 2.0, slopeStart: -4.0 },
  slopeRun: 3.2,
  slopeHeight: 0.64,
  platformRun: 1.8,
  stairSteps: 4,
  stairTread: 0.32,
  stairRise: 0.16,
};

function featureHeight(course, along, across) {
  if (Math.abs(across - course.corridorCenter) > course.corridorHalf) return 0;
  const d = course.slopeStart - along; // 進行方向への距離
  const { slopeRun, slopeHeight, platformRun, stairSteps, stairTread, stairRise } = COURSE;
  if (d <= 0) return 0;
  if (d < slopeRun) return (d / slopeRun) * slopeHeight;
  if (d < slopeRun + platformRun) return slopeHeight;
  const sd = d - slopeRun - platformRun;
  if (sd < stairSteps * stairTread) {
    const step = Math.floor(sd / stairTread);
    return slopeHeight - (step + 1) * stairRise;
  }
  return 0;
}

export function groundHeight(x, z) {
  return Math.max(
    featureHeight(COURSE.main, z, x),
    featureHeight(COURSE.preview, x, z),
  );
}

// 角度は yaw=0 で -Z 向き、左回転（-X 向き）が +90度。
export function dirVector(angle) {
  return { x: -Math.sin(angle), z: -Math.cos(angle) };
}

function angleDiff(a, b) {
  let d = a - b;
  while (d > Math.PI) d -= Math.PI * 2;
  while (d < -Math.PI) d += Math.PI * 2;
  return d;
}

function clamp(v, lo, hi) {
  return Math.min(hi, Math.max(lo, v));
}

export async function loadCharacter(readBuffer) {
  const loader = new GLTFLoader();
  loader.setMeshoptDecoder(MeshoptDecoder);
  const model = await loader.parseAsync(await readBuffer("model.glb"), "");
  const group = new THREE.Group();
  group.add(model.scene);
  const mixer = new THREE.AnimationMixer(model.scene);
  const actions = {};
  const clips = {};
  for (const [name, file] of Object.entries(CLIP_FILES)) {
    const gltf = await loader.parseAsync(await readBuffer("animations/" + file), "");
    const clip = gltf.animations[0];
    clips[name] = clip;
    const action = mixer.clipAction(clip);
    action.enabled = true;
    action.weight = 0;
    action.play();
    actions[name] = action;
  }
  const footL = model.scene.getObjectByName("foot_l");
  const footR = model.scene.getObjectByName("foot_r");
  const pelvis = model.scene.getObjectByName("pelvis");
  if (!footL || !footR || !pelvis) {
    throw new Error("foot_l / foot_r / pelvis bone not found");
  }
  return { group, model: model.scene, mixer, actions, clips, footL, footR, pelvis };
}

export class Sim {
  constructor(character) {
    this.ch = character;
    this.reset();
  }

  reset() {
    this.pos = { x: 0, z: 0 };
    this.yaw = 0;
    this.speed = 0;
    this.vel = { x: 0, z: 0 };
    this.jumpY = 0;
    this.jumpVy = 0;
    this.airborne = false;
    this.jumpProgress = 0;
    this.phase = 0;
    this.times = {};
    this.weights = {};
    for (const name of Object.keys(CLIP_FILES)) {
      this.times[name] = 0;
      this.weights[name] = 0;
    }
    this.weights.idle = 1;
    this.frame = 0;
    this.applyPose();
  }

  // input: {moveAngle, targetSpeed, facingAngle, clip, jump}
  // moveAngle が null のときは入力なし。facingAngle が null のときは
  // 体の向きが移動方向へ追従する。clip は後退・横移動・しゃがみの指定。
  step(input) {
    const dt = DT;
    this.frame += 1;

    // 速度: 入力方向へ即座に向かい、大きさは加速・減速の上限で追従する
    let targetVel = { x: 0, z: 0 };
    if (input.moveAngle !== null && input.moveAngle !== undefined) {
      const d = dirVector(input.moveAngle);
      targetVel = { x: d.x * input.targetSpeed, z: d.z * input.targetSpeed };
    }
    const dvx = targetVel.x - this.vel.x;
    const dvz = targetVel.z - this.vel.z;
    const dv = Math.hypot(dvx, dvz);
    const speedingUp = Math.hypot(targetVel.x, targetVel.z) > this.speed;
    const limit = (speedingUp ? ACCEL : DECEL) * dt;
    if (dv <= limit || dv === 0) {
      this.vel = targetVel;
    } else {
      this.vel.x += (dvx / dv) * limit;
      this.vel.z += (dvz / dv) * limit;
    }
    this.speed = Math.hypot(this.vel.x, this.vel.z);
    this.pos.x += this.vel.x * dt;
    this.pos.z += this.vel.z * dt;

    // 向き: 角速度上限で目標へ回す
    const facingTarget =
      input.facingAngle !== null && input.facingAngle !== undefined
        ? input.facingAngle
        : input.moveAngle;
    if (facingTarget !== null && facingTarget !== undefined) {
      const diff = angleDiff(facingTarget, this.yaw);
      const maxTurn = TURN_RATE * dt;
      this.yaw += clamp(diff, -maxTurn, maxTurn);
    }

    // ジャンプ: 物理の垂直移動が正で、クリップは滞空時間へ伸縮する
    if (input.jump && !this.airborne) {
      this.airborne = true;
      this.jumpVy = JUMP_VELOCITY;
      this.jumpY = 0;
      this.jumpProgress = 0;
    }
    if (this.airborne) {
      this.jumpVy -= GRAVITY * dt;
      this.jumpY += this.jumpVy * dt;
      const airtime = (2 * JUMP_VELOCITY) / GRAVITY;
      this.jumpProgress = clamp(this.jumpProgress + dt / airtime, 0, 1);
      if (this.jumpY <= 0 && this.jumpVy < 0) {
        this.jumpY = 0;
        this.airborne = false;
      }
    }

    this.updateWeights(input);
    this.updateTimes(input);
    this.applyPose();
  }

  updateWeights(input) {
    const target = {};
    for (const name of Object.keys(CLIP_FILES)) target[name] = 0;
    const s = this.speed;
    if (this.airborne || this.jumpProgress > 0 && this.jumpProgress < 1) {
      target.jump = 1;
    } else if (input.clip === "back") {
      target.back = clamp(s / SPEEDS.back, 0, 1);
      target.idle = 1 - target.back;
    } else if (input.clip === "strafeL" || input.clip === "strafeR") {
      target[input.clip] = clamp(s / SPEEDS.strafe, 0, 1);
      target.idle = 1 - target[input.clip];
    } else if (input.clip === "crouch") {
      target.crouchWalk = clamp(s / SPEEDS.crouch, 0, 1);
      target.crouchIdle = 1 - target.crouchWalk;
    } else if (s <= SPEEDS.walk) {
      target.walk = s / SPEEDS.walk;
      target.idle = 1 - target.walk;
    } else {
      target.run = clamp((s - SPEEDS.walk) / (SPEEDS.run - SPEEDS.walk), 0, 1);
      target.walk = 1 - target.run;
    }
    if (!this.airborne) this.jumpProgress = 0;
    const rate = DT / 0.15;
    for (const name of Object.keys(CLIP_FILES)) {
      const diff = target[name] - this.weights[name];
      this.weights[name] += clamp(diff, -rate, rate);
    }
  }

  updateTimes(input) {
    const dt = DT;
    const clips = this.ch.clips;
    // 歩行と走行は位相同期した速度ブレンドにする
    const walkStride = SPEEDS.walk * clips.walk.duration;
    const runStride = SPEEDS.run * clips.run.duration;
    const blend = clamp((this.speed - SPEEDS.walk) / (SPEEDS.run - SPEEDS.walk), 0, 1);
    const stride = walkStride + (runStride - walkStride) * blend;
    if (this.speed > 0.01) {
      this.phase = (this.phase + (dt * this.speed) / stride) % 1;
    }
    this.times.walk = this.phase * clips.walk.duration;
    this.times.run = this.phase * clips.run.duration;
    // 後退・横移動・しゃがみ移動は速度比の再生速度で進める
    const scaled = [
      ["back", SPEEDS.back],
      ["strafeL", SPEEDS.strafe],
      ["strafeR", SPEEDS.strafe],
      ["crouchWalk", SPEEDS.crouch],
    ];
    for (const [name, natural] of scaled) {
      const scale = clamp(this.speed / natural, 0.2, 1.5);
      this.times[name] = (this.times[name] + dt * scale) % clips[name].duration;
    }
    this.times.idle = (this.times.idle + dt) % clips.idle.duration;
    this.times.crouchIdle = (this.times.crouchIdle + dt) % clips.crouchIdle.duration;
    this.times.jump = this.jumpProgress * clips.jump.duration;
  }

  applyPose() {
    const ch = this.ch;
    const ground = groundHeight(this.pos.x, this.pos.z);
    ch.group.position.set(this.pos.x, ground + this.jumpY, this.pos.z);
    // 素材の体は +Z 向きのため、yaw=0（-Z 向き）では180度回す
    ch.group.rotation.y = this.yaw + Math.PI;
    for (const name of Object.keys(CLIP_FILES)) {
      ch.actions[name].weight = this.weights[name];
      ch.actions[name].time = this.times[name];
    }
    ch.mixer.update(0);
    ch.group.updateMatrixWorld(true);
  }

  sample() {
    const v = new THREE.Vector3();
    const fl = this.ch.footL.getWorldPosition(v).toArray();
    const fr = this.ch.footR.getWorldPosition(v).toArray();
    return {
      frame: this.frame,
      t: this.frame * DT,
      x: this.pos.x,
      z: this.pos.z,
      yaw: this.yaw,
      speed: this.speed,
      grounded: !this.airborne,
      ground: groundHeight(this.pos.x, this.pos.z),
      footL: fl,
      footR: fr,
    };
  }
}

const DEG = Math.PI / 180;

// 共通シナリオ（計測用）。区間の並びは docs/evaluation.md による。
export const SCENARIO = [
  { name: "idle", seconds: 5, input: { moveAngle: null, targetSpeed: 0 } },
  { name: "walk", seconds: 6, input: { moveAngle: 0, targetSpeed: SPEEDS.walk } },
  { name: "run", seconds: 6, input: { moveAngle: 0, targetSpeed: SPEEDS.run } },
  { name: "stop", seconds: 2, input: { moveAngle: null, targetSpeed: 0 } },
  { name: "turn90", seconds: 3, input: { moveAngle: 90 * DEG, targetSpeed: SPEEDS.walk } },
  { name: "turn180", seconds: 3, input: { moveAngle: 270 * DEG, targetSpeed: SPEEDS.walk } },
  { name: "realign", seconds: 2, input: { moveAngle: 0, targetSpeed: SPEEDS.walk } },
  { name: "back", seconds: 2.5, input: { moveAngle: 180 * DEG, targetSpeed: SPEEDS.back, facingAngle: 0, clip: "back" } },
  { name: "strafeL", seconds: 1.5, input: { moveAngle: 90 * DEG, targetSpeed: SPEEDS.strafe, facingAngle: 0, clip: "strafeL" } },
  { name: "strafeR", seconds: 1.5, input: { moveAngle: 270 * DEG, targetSpeed: SPEEDS.strafe, facingAngle: 0, clip: "strafeR" } },
  { name: "slopeStairs", seconds: 15.5, input: { moveAngle: 0, targetSpeed: SPEEDS.walk } },
  { name: "jump", seconds: 2, input: { moveAngle: 0, targetSpeed: SPEEDS.walk }, jumpAtStart: true },
  { name: "crouchIdle", seconds: 2, input: { moveAngle: null, targetSpeed: 0, clip: "crouch" } },
  { name: "crouchWalk", seconds: 3, input: { moveAngle: 0, targetSpeed: SPEEDS.crouch, clip: "crouch" } },
];

// 代表カット用シナリオ（待機、歩行、走行、停止、90度転換、坂、階段）
export const PREVIEW_SCENARIO = [
  { name: "idle", seconds: 1.5, input: { moveAngle: null, targetSpeed: 0 } },
  { name: "walk", seconds: 2.5, input: { moveAngle: 0, targetSpeed: SPEEDS.walk } },
  { name: "run", seconds: 2.5, input: { moveAngle: 0, targetSpeed: SPEEDS.run } },
  { name: "stop", seconds: 1.2, input: { moveAngle: null, targetSpeed: 0 } },
  { name: "turnSlopeStairs", seconds: 11, input: { moveAngle: 90 * DEG, targetSpeed: SPEEDS.walk } },
];

export function runScenario(sim, scenario) {
  sim.reset();
  const rows = [sim.sample()];
  const segments = [];
  for (const seg of scenario) {
    const startFrame = sim.frame;
    const frames = Math.round(seg.seconds * 60);
    for (let i = 0; i < frames; i++) {
      const input = { ...seg.input };
      if (seg.jumpAtStart && i === 0) input.jump = true;
      sim.step(input);
      rows.push(sim.sample());
    }
    segments.push({ name: seg.name, startFrame, endFrame: sim.frame, input: seg.input });
  }
  return { rows, segments };
}

function median(values) {
  const s = [...values].sort((a, b) => a - b);
  return s[Math.floor(s.length / 2)];
}

function percentile(values, q) {
  const s = [...values].sort((a, b) => a - b);
  return s[Math.min(s.length - 1, Math.floor(s.length * q))];
}

function segmentOf(segments, name) {
  return segments.find((s) => s.name === name);
}

function footSlip(rows, seg, targetSpeed, h0) {
  const slip = [];
  for (let i = seg.startFrame + 61; i <= seg.endFrame; i++) {
    const row = rows[i];
    const prev = rows[i - 1];
    if (!row.grounded) continue;
    if (Math.abs(row.speed - targetSpeed) > targetSpeed * 0.05) continue;
    for (const key of ["footL", "footR"]) {
      const a = prev[key];
      const b = row[key];
      if (b[1] - row.ground <= h0 + 0.03) {
        slip.push(Math.hypot(b[0] - a[0], b[2] - a[2]) / DT);
      }
    }
  }
  if (slip.length < 100) {
    return { status: "計測不能（サンプル不足）", samples: slip.length };
  }
  const med = median(slip);
  return {
    median: med,
    p90: percentile(slip, 0.9),
    ratio: med / targetSpeed,
    samples: slip.length,
  };
}

function actualSpeed(rows, seg) {
  const a = rows[seg.startFrame + 60];
  const b = rows[seg.endFrame];
  const seconds = (seg.endFrame - seg.startFrame - 60) * DT;
  return Math.hypot(b.x - a.x, b.z - a.z) / seconds;
}

function responseTime(rows, seg, targetSpeed, fraction) {
  for (let i = seg.startFrame; i <= seg.endFrame; i++) {
    if (rows[i].speed >= targetSpeed * fraction) {
      return (i - seg.startFrame) * DT;
    }
  }
  return null;
}

function turnTime(rows, seg, targetAngle) {
  for (let i = seg.startFrame; i <= seg.endFrame; i++) {
    if (Math.abs(angleDiff(targetAngle, rows[i].yaw)) < 10 * DEG) {
      return (i - seg.startFrame) * DT;
    }
  }
  return null;
}

export function summarize(rows, segments) {
  const idle = segmentOf(segments, "idle");
  const heights = [];
  for (let i = idle.startFrame + 31; i <= idle.endFrame; i++) {
    heights.push(rows[i].footL[1], rows[i].footR[1]);
  }
  const h0 = median(heights);
  const walk = segmentOf(segments, "walk");
  const run = segmentOf(segments, "run");
  const stop = segmentOf(segments, "stop");

  let stopTime = null;
  let stopDistance = null;
  for (let i = stop.startFrame; i + 15 <= stop.endFrame; i++) {
    let sustained = true;
    for (let j = i; j < i + 15; j++) {
      if (rows[j].speed >= 0.05) { sustained = false; break; }
    }
    if (sustained) {
      stopTime = (i - stop.startFrame) * DT;
      const a = rows[stop.startFrame];
      const b = rows[i];
      stopDistance = Math.hypot(b.x - a.x, b.z - a.z);
      break;
    }
  }

  const slope = segmentOf(segments, "slopeStairs");
  let maxGround = 0;
  for (let i = slope.startFrame; i <= slope.endFrame; i++) {
    maxGround = Math.max(maxGround, rows[i].ground);
  }
  const jump = segmentOf(segments, "jump");
  let airFrames = 0;
  for (let i = jump.startFrame; i <= jump.endFrame; i++) {
    if (!rows[i].grounded) airFrames += 1;
  }
  const crouch = segmentOf(segments, "crouchWalk");
  const crouchDistance = Math.hypot(
    rows[crouch.endFrame].x - rows[crouch.startFrame].x,
    rows[crouch.endFrame].z - rows[crouch.startFrame].z,
  );
  const back = segmentOf(segments, "back");
  const backDistance = Math.hypot(
    rows[back.endFrame].x - rows[back.startFrame].x,
    rows[back.endFrame].z - rows[back.startFrame].z,
  );

  return {
    h0,
    walk: {
      targetSpeed: SPEEDS.walk,
      actualSpeed: actualSpeed(rows, walk),
      slip: footSlip(rows, walk, SPEEDS.walk, h0),
      response50: responseTime(rows, walk, SPEEDS.walk, 0.5),
      response90: responseTime(rows, walk, SPEEDS.walk, 0.9),
    },
    run: {
      targetSpeed: SPEEDS.run,
      actualSpeed: actualSpeed(rows, run),
      slip: footSlip(rows, run, SPEEDS.run, h0),
      response50: responseTime(rows, run, SPEEDS.run, 0.5),
      response90: responseTime(rows, run, SPEEDS.run, 0.9),
    },
    stop: { time: stopTime, distance: stopDistance },
    turn90: turnTime(rows, segmentOf(segments, "turn90"), 90 * DEG),
    turn180: turnTime(rows, segmentOf(segments, "turn180"), 270 * DEG),
    accel: ACCEL,
    decel: DECEL,
    course: {
      slopeStairsMaxGround: maxGround,
      slopeStairsEndZ: rows[slope.endFrame].z,
      backDistance,
      jumpAirSeconds: airFrames * DT,
      crouchDistance,
    },
    finalPosition: { x: rows[rows.length - 1].x, z: rows[rows.length - 1].z },
    frames: rows.length - 1,
  };
}

// 単体クリップ診断: 重み1.0で直進させ、速度を振って足滑りを見る。
// 素材そのものの足滑りの下限と、自然速度の当たりを付けるための計測。
export function diagnostic(character, clipName, speeds, h0) {
  const results = [];
  for (const speed of speeds) {
    const sim = new Sim(character);
    for (const name of Object.keys(CLIP_FILES)) {
      character.actions[name].weight = name === clipName ? 1 : 0;
    }
    const duration = character.clips[clipName].duration;
    const rows = [];
    const totalFrames = 12 * 60;
    for (let i = 0; i <= totalFrames; i++) {
      character.group.position.set(0, 0, -speed * i * DT);
      character.group.rotation.y = Math.PI;
      character.actions[clipName].time = (i * DT) % duration;
      character.mixer.update(0);
      character.group.updateMatrixWorld(true);
      const v = new THREE.Vector3();
      rows.push({
        footL: character.footL.getWorldPosition(v).toArray(),
        footR: character.footR.getWorldPosition(v).toArray(),
      });
    }
    const slip = [];
    for (let i = 61; i < rows.length; i++) {
      for (const key of ["footL", "footR"]) {
        const a = rows[i - 1][key];
        const b = rows[i][key];
        if (b[1] <= h0 + 0.03) {
          slip.push(Math.hypot(b[0] - a[0], b[2] - a[2]) / DT);
        }
      }
    }
    results.push({
      clip: clipName,
      speed,
      slipMedian: slip.length ? median(slip) : null,
      slipP90: slip.length ? percentile(slip, 0.9) : null,
      samples: slip.length,
    });
    void sim;
  }
  return results;
}
