#!/usr/bin/env node
// 代表カットの録画。ヘッドレスChromeで固定ステップを1フレームずつ進め、
// フレームJPEGを受け取って ffmpeg で mp4 にする（評価規約の出力仕様）。
// Chrome はシステム導入を使い、環境変数 CHROME で差し替えられる。

import { execFile } from "node:child_process";
import { mkdir, rm, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { chromium } from "playwright-core";
import { startServer } from "./serve.mjs";

const execFileAsync = promisify(execFile);
const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const framesRoot = join(root, ".cache", "frames");
const previews = join(root, "previews");
const port = 18765;
const chromePath = process.env.CHROME || "/usr/bin/google-chrome";

await rm(framesRoot, { recursive: true, force: true });
await mkdir(framesRoot, { recursive: true });
await mkdir(previews, { recursive: true });

const counts = {};
const server = await startServer({
  root,
  port,
  onFrame: async (camera, index, data) => {
    const dir = join(framesRoot, camera);
    await mkdir(dir, { recursive: true });
    await writeFile(join(dir, "frame" + String(index).padStart(8, "0") + ".jpg"), data);
    counts[camera] = (counts[camera] || 0) + 1;
  },
});

const browser = await chromium.launch({
  executablePath: chromePath,
  args: [
    "--no-sandbox",
    "--enable-unsafe-swiftshader",
    "--use-angle=swiftshader",
    "--hide-scrollbars",
  ],
});
try {
  const page = await browser.newPage({ viewport: { width: 960, height: 540 } });
  page.on("pageerror", (error) => {
    throw error;
  });
  await page.goto("http://127.0.0.1:" + port + "/?preview&camera=side");
  await page.waitForFunction(() => typeof window.__record === "function");
  for (const camera of ["front", "side", "diag"]) {
    const frames = await page.evaluate((name) => window.__record(name), camera);
    console.log(camera, frames, "frames");
  }
} finally {
  await browser.close();
  server.close();
}

for (const camera of ["front", "side", "diag"]) {
  const pattern = join(framesRoot, camera, "frame%08d.jpg");
  const base = join(previews, "web-threejs-" + camera);
  await execFileAsync("ffmpeg", [
    "-nostdin", "-y", "-loglevel", "error",
    "-framerate", "60", "-i", pattern,
    "-vf", "scale=960:540,fps=30",
    "-c:v", "libx264", "-crf", "26", "-pix_fmt", "yuv420p",
    "-movflags", "+faststart", base + "-1x.mp4",
  ]);
  await execFileAsync("ffmpeg", [
    "-nostdin", "-y", "-loglevel", "error",
    "-framerate", "30", "-i", pattern,
    "-vf", "scale=960:540",
    "-c:v", "libx264", "-crf", "26", "-pix_fmt", "yuv420p",
    "-movflags", "+faststart", base + "-0.5x.mp4",
  ]);
  if (camera === "side") {
    await execFileAsync("ffmpeg", [
      "-nostdin", "-y", "-loglevel", "error",
      "-i", join(framesRoot, camera, "frame00000180.jpg"),
      "-vf", "scale=960:540", "-frames:v", "1",
      join(previews, "web-threejs-side.png"),
    ]);
  }
}
await rm(framesRoot, { recursive: true, force: true });
console.log("recorded", counts);
