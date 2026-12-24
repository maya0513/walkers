// Mesh2MotionクリップGLBのEXT_meshopt_compressionを解凍してassets/animationsへ置く。
import { NodeIO } from '@gltf-transform/core';
import { EXTMeshoptCompression } from '@gltf-transform/extensions';
import { MeshoptDecoder } from 'meshoptimizer';
import { readFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const selection = JSON.parse(readFileSync(join(root, 'tools', 'selection.json'), 'utf8'));
await MeshoptDecoder.ready;
const io = new NodeIO()
  .registerExtensions([EXTMeshoptCompression])
  .registerDependencies({ 'meshopt.decoder': MeshoptDecoder });
mkdirSync(join(root, 'assets', 'animations'), { recursive: true });
for (const clip of selection.clips) {
  const src = join(root, 'cache', 'mesh2motion', 'animations', clip.file + '.glb');
  const dst = join(root, 'assets', 'animations', clip.file + '.glb');
  const doc = await io.read(src);
  for (const ext of doc.getRoot().listExtensionsUsed()) {
    if (ext.extensionName === 'EXT_meshopt_compression') ext.dispose();
  }
  await io.write(dst, doc);
  console.log('converted', clip.file);
}
