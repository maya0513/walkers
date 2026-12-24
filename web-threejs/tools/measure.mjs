#!/usr/bin/env node
// Node 上で描画なしに共通シナリオを再生し、計測結果を出力する。
// 標準出力の最後に EVAL_SUMMARY {json} の1行を出す（評価規約）。

import { readFile, writeFile, mkdir } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

// GLTFLoader のテクスチャ読み込みは DOM を前提とするため、
// 計測に不要なテクスチャだけを読み飛ばす最小の受け皿を用意する。
globalThis.self = globalThis;
globalThis.Image = class {
  set src(value) {
    this._src = value;
    setTimeout(() => {
      if (this.onload) this.onload();
    }, 0);
  }
  get src() {
    return this._src;
  }
};

const { SCENARIO, Sim, diagnostic, loadCharacter, runScenario, summarize } =
  await import("../src/sim.js");

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const character = await loadCharacter(async (path) => {
  const data = await readFile(join(root, "assets", path));
  return data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength);
});

const sim = new Sim(character);
const { rows, segments } = runScenario(sim, SCENARIO);
const summary = summarize(rows, segments);

// 決定性の確認として同じ再生をもう一度行い、結果が一致するかを見る
const again = runScenario(sim, SCENARIO);
const summaryAgain = summarize(again.rows, again.segments);
summary.deterministic = JSON.stringify(summary) === JSON.stringify(summaryAgain);

const diag = {
  walk: diagnostic(character, "walk", [0.7, 0.8, 0.9, 0.98, 1.1, 1.2], summary.h0),
  run: diagnostic(character, "run", [2.2, 2.5, 2.74, 3.0, 3.3, 3.6], summary.h0),
};

await mkdir(join(root, "reports"), { recursive: true });
await writeFile(join(root, "reports", "diagnostic.json"), JSON.stringify(diag, null, 2) + "\n");

console.log("EVAL_SUMMARY " + JSON.stringify(summary));
