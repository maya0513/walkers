"""Regression: first touch with zero model load differs from genuine flight.

Run with Blender's bundled Python (NumPy required), or Blender --python.
"""
import json
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0,str(Path(__file__).resolve().parent))
from body_dynamics import GRAVITY, contact_forces


def check():
    p={'Hips':[0,0,.9],'Neck':[0,0,1.5],'Head':[0,0,1.65]}
    for side,sign in [('Left',1),('Right',-1)]:
        for bone,value in {
            'UpperLeg':[sign*.1,0,.9],'LowerLeg':[sign*.1,0,.5],
            'Foot':[sign*.1,0,.08],'Toes':[sign*.1,-.15,.04],
            'UpperArm':[sign*.2,0,1.4],'LowerArm':[sign*.2,0,1.1],
            'Hand':[sign*.2,0,.85],'MiddleProximal':[sign*.2,0,.8],
        }.items():p[side+bone]=value
    poses=[p]*8
    points=np.tile([[[.1,0,0],[-.1,0,0]]],(8,1,1))
    zero=np.zeros((8,2))
    touching=np.tile([True,False],(8,1))
    force,residual,_=contact_forces(poses,points,zero,1.,touching)
    assert np.allclose(force[:,0,2],1.) and np.allclose(force[:,1],0.), 'Zero-load first touch must support inverse-dynamics force'
    assert np.max(abs(residual))<1e-12
    force,residual,_=contact_forces(poses,points,zero,1.,np.zeros((8,2),bool))
    assert np.max(abs(force))==0., 'No force may be invented in flight'
    assert np.allclose(residual[:,2],GRAVITY), 'A hovering unsupported pose must still fail ballistic consistency'
    force,_,_=contact_forces(poses,points,np.tile([.25,.75],(8,1)),1.,np.ones((8,2),bool))
    assert np.allclose(force[:,:,2],[.25,.75]), 'Nonzero nominal sharing must be preserved'
    force,_,_=contact_forces(poses,points,np.tile([1.,0.],(8,1)),1.,np.zeros((8,2),bool))
    assert np.allclose(force[:,0,2],1.), 'Unsupported positive nominal force must remain visible to the independent validator'
    return {'status':'pass','checks':['zero-load touching support','genuine flight has no invented force',
        'nonballistic hovering remains invalid','nominal nonzero sharing retained','unsupported nominal load remains detectable']}


if __name__=='__main__':
    result=check()
    print('CONTACT_FORCE_SAMPLING '+json.dumps(result),flush=True)
    if 'bpy' in sys.modules:
        import os
        os._exit(0)
