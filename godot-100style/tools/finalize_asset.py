#!/usr/bin/env python3
"""Embed provenance in the GLB and record support timing without changing poses."""
from pathlib import Path
import hashlib
import json
import struct
from annotate_contacts import main as annotate_contacts

ROOT=Path(__file__).resolve().parents[1]

def digest(path):return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    annotate_contacts()
    path=ROOT/'addons/godot_100style/assets/gray_humanoid.glb'
    raw=path.read_bytes()
    length,kind=struct.unpack_from('<II',raw,12)
    assert kind==0x4e4f534a
    doc=json.loads(raw[20:20+length])
    doc['asset']['copyright']='Geometry: MakeHuman Community / MPFB core assets, CC0-1.0. All 15 captured motions: The 100STYLE Dataset by Ian Mason, Sebastian Starke, Taku Komura, CC-BY-4.0. Static relaxed fingers: Quaternius, CC0-1.0. Retargeted, reference-pose adjusted, mirrored for exact bilateral symmetry, endpoint-blended, forward-stepping turns, root-motion prepared, foot-height adjusted and baked for Walkers2. See CREDITS.md.'
    doc['asset']['extras']={'walkers2':{'height_m':1.78,'fps':60,
        'motion_source':'https://www.ianxmason.com/100style/',
        'motion_license':'https://creativecommons.org/licenses/by/4.0/',
        'mesh_license':'https://creativecommons.org/publicdomain/zero/1.0/',
        'credit_file':'CREDITS.md'}}
    metadata=json.loads((path.parent/'motion_data.json').read_text())
    for animation in doc['animations']:
        clip=metadata['clips'][animation['name']]
        animation.setdefault('extras',{})['walkers2']={'loop':clip['loop'],'source':clip['source'],
            'source_clip':clip['source_clip'],'ground_speed_m_s':clip.get('ground_speed_m_s',0)}
    payload=json.dumps(doc,ensure_ascii=False,separators=(',',':')).encode()
    payload+=b' '*((-len(payload))%4)
    remainder=raw[20+length:]
    result=struct.pack('<III',0x46546c67,2,20+len(payload)+len(remainder))
    result+=struct.pack('<II',len(payload),kind)+payload+remainder
    path.write_bytes(result)
    ledger=json.loads((ROOT/'source/third_party/manifest.json').read_text())
    manifest={'format_version':1,'geometry_license':'CC0-1.0','motion_licenses':['CC-BY-4.0'],
        'glb_sha256':digest(path),'motion_data_sha256':digest(path.parent/'motion_data.json'),
        'sources':ledger['sources'],'mocap_selection':json.loads((ROOT/'source/mocap_selection.json').read_text()),
        'body_build':json.loads((ROOT/'source/body_build.json').read_text()),
        'motion_build':json.loads((ROOT/'source/retargeting/symmetry_build.json').read_text()),
        'processing':'MPFB model and official weights; native Godot Humanoid retargeting; existing capture crops, native Blender pose mirroring and quaternion midpoint, root motion, static relaxed fingers, native flat-floor IK and 60fps baking.'}
    (path.parent/'asset_manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n')
    print('FINAL ASSET',manifest['glb_sha256'])

if __name__=='__main__':main()
