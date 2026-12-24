#!/usr/bin/env node
// 静的ファイルサーバ。デモ表示と録画の両方で使う。
// 録画時はフレームJPEGの受け取りも兼ねる（record.mjs から使う）。

import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { extname, join, normalize } from "node:path";
import { dirname } from "node:path";
import { fileURLToPath } from "node:url";

const TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".json": "application/json",
  ".glb": "model/gltf-binary",
  ".md": "text/markdown; charset=utf-8",
  ".png": "image/png",
  ".jpg": "image/jpeg",
};

export function startServer({ root, port, onFrame }) {
  const server = createServer(async (req, res) => {
    const url = new URL(req.url, "http://127.0.0.1");
    if (req.method === "POST" && url.pathname.startsWith("/frame/")) {
      const chunks = [];
      for await (const chunk of req) chunks.push(chunk);
      const [, , camera, index] = url.pathname.split("/");
      if (onFrame) await onFrame(camera, Number(index), Buffer.concat(chunks));
      res.end("ok");
      return;
    }
    const path = url.pathname === "/" ? "/index.html" : url.pathname;
    const filePath = normalize(join(root, decodeURIComponent(path)));
    if (!filePath.startsWith(root)) {
      res.writeHead(403);
      res.end("forbidden");
      return;
    }
    try {
      const data = await readFile(filePath);
      res.writeHead(200, {
        "content-type": TYPES[extname(filePath)] || "application/octet-stream",
        "cache-control": "no-store",
      });
      res.end(data);
    } catch {
      res.writeHead(404);
      res.end("not found");
    }
  });
  return new Promise((resolve) => {
    server.listen(port, "127.0.0.1", () => resolve(server));
  });
}

if (import.meta.url === "file://" + process.argv[1]) {
  const root = join(dirname(fileURLToPath(import.meta.url)), "..");
  const port = Number(process.env.PORT || 8765);
  await startServer({ root, port });
  console.log("web-threejs demo: http://127.0.0.1:" + port + "/");
  console.log("WASD移動、Shift走行、Space跳躍、Cしゃがみ。Ctrl+Cで終了します。");
}
