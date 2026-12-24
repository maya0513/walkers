// EXT_meshopt_compressionで圧縮されたアニメーションGLBを解凍し、
// 拡張を外して書き戻す。Godot 4.8が直接取り込める形にするための変換。
// 使い方: node tools/convert.mjs <入力ディレクトリ> <出力ディレクトリ> [ファイル名...]
import { NodeIO } from '@gltf-transform/core';
import { EXTMeshoptCompression } from '@gltf-transform/extensions';
import { MeshoptDecoder } from 'meshoptimizer';
import { mkdir, readdir } from 'node:fs/promises';
import { join, basename } from 'node:path';

const [srcDir, dstDir, ...only] = process.argv.slice(2);
if (!srcDir || !dstDir) {
  console.error('usage: node tools/convert.mjs <src> <dst> [file...]');
  process.exit(1);
}

await MeshoptDecoder.ready;
const io = new NodeIO()
  .registerExtensions([EXTMeshoptCompression])
  .registerDependencies({ 'meshopt.decoder': MeshoptDecoder });

await mkdir(dstDir, { recursive: true });
const files = only.length
  ? only
  : (await readdir(srcDir)).filter((f) => f.endsWith('.glb')).sort();

for (const file of files) {
  const doc = await io.read(join(srcDir, file));
  for (const ext of doc.getRoot().listExtensionsUsed()) {
    if (ext.extensionName === 'EXT_meshopt_compression') ext.dispose();
  }
  await io.write(join(dstDir, basename(file)), doc);
}
console.log(`${files.length}ファイルを変換した`);
