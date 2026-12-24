// GLBの後処理: meshopt解凍、マテリアルのalphaMode修正、
// テクスチャ縮小、ウェイト正規化。
// 使い方: node postprocess.mjs <body|clip> <input.glb> <output.glb>
import { NodeIO } from '@gltf-transform/core';
import { EXTMeshoptCompression } from '@gltf-transform/extensions';
import { MeshoptDecoder } from 'meshoptimizer';
import sharp from 'sharp';

await MeshoptDecoder.ready;
const io = new NodeIO()
  .registerExtensions([EXTMeshoptCompression])
  .registerDependencies({ 'meshopt.decoder': MeshoptDecoder });

const [mode, input, output] = process.argv.slice(2);
const doc = await io.read(input);
const root = doc.getRoot();

for (const ext of root.listExtensionsUsed()) {
  if (ext.extensionName === 'EXT_meshopt_compression') ext.dispose();
}

if (mode === 'body') {
  // 髪・眉・まつ毛以外は不透明にする。MPFB書き出しは全マテリアルが
  // BLENDになり、半透明描画で破綻するため。
  const transparent = /hair|eyebrow|eyelash/i;
  for (const mat of root.listMaterials()) {
    if (transparent.test(mat.getName())) {
      mat.setAlphaMode('MASK').setAlphaCutoff(0.35);
    } else {
      mat.setAlphaMode('OPAQUE');
    }
  }
  for (const tex of root.listTextures()) {
    const name = tex.getName() || '';
    const size = tex.getSize();
    if (!size) continue;
    const isAlpha = /hair|eyebrow|eyelash/i.test(name);
    const isNormal = /normal|_norm/i.test(name);
    const maxDim = isNormal ? 512 : isAlpha ? 1024 : /eye/i.test(name) ? 256 : 1024;
    let pipeline = sharp(Buffer.from(tex.getImage()));
    if (Math.max(size[0], size[1]) > maxDim) {
      pipeline = pipeline.resize(maxDim, maxDim, { fit: 'inside' });
    }
    if (isAlpha || isNormal) {
      tex.setImage(new Uint8Array(await pipeline.png().toBuffer()));
      tex.setMimeType('image/png');
    } else {
      tex.setImage(new Uint8Array(await pipeline.jpeg({ quality: 85 }).toBuffer()));
      tex.setMimeType('image/jpeg');
    }
  }
  // ウェイトを正規化し、合計が1から外れる頂点数を報告する。
  let bad = 0;
  let total = 0;
  for (const mesh of root.listMeshes()) {
    for (const prim of mesh.listPrimitives()) {
      const w = prim.getAttribute('WEIGHTS_0');
      if (!w) continue;
      const el = [0, 0, 0, 0];
      for (let i = 0; i < w.getCount(); i++) {
        w.getElement(i, el);
        const sum = el[0] + el[1] + el[2] + el[3];
        total++;
        if (Math.abs(sum - 1) > 0.01) bad++;
        if (sum > 0) w.setElement(i, el.map((v) => v / sum));
      }
    }
  }
  console.log(`weights off-sum ${bad}/${total}`);
}

await io.write(output, doc);
console.log(`wrote ${output}`);
