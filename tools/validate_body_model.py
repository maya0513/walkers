"""Analytic parameter/convention and rigid-motion checks for the body proxy."""
import hashlib,json,sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'))
import numpy as np
from body_dynamics import segments,center_of_mass,angular_momentum,MODEL_VERSION


def fixture():
    p={'Hips':np.array([0.,0.,.97]),'Neck':np.array([0.,0.,1.5]),'Head':np.array([0.,0.,1.65])}
    for side,sign in [('Left',1),('Right',-1)]:
        for name,point in {'UpperLeg':[sign*.1,0.,.9],'LowerLeg':[sign*.1,0.,.46],
                'Foot':[sign*.1,0.,.08],'Toes':[sign*.1,-.12,.035],
                'UpperArm':[sign*.18,0.,1.4],'LowerArm':[sign*.22,-.02,1.1],
                'Hand':[sign*.24,-.04,.86],'MiddleProximal':[sign*.25,-.05,.79]}.items():p[side+name]=np.array(point)
    return p


def main():
    p=fixture();parts=segments(p);trunk=next(row for row in parts if row[0]=='trunk')
    # CERV1.5m -> MIDH0.9m; the animation Hips root .97m is a decoy.
    expected=np.array([0.,0.,1.19172]);assert np.linalg.norm(trunk[2]-expected)<1e-12
    assert abs(trunk[4]-.328)<1e-12
    assert abs(sum(row[1] for row in parts)-1.)<1e-12
    different={k:v.copy() for k,v in p.items()};different['Hips']+=np.array([.2,-.1,.3])
    assert np.linalg.norm(center_of_mass(p)-center_of_mass(different))<1e-12
    translation=np.array([.4,-.2,1.3]);rotation=np.array([[0.,-1.,0.],[1.,0.,0.],[0.,0.,1.]])
    moved={k:rotation@v+translation for k,v in p.items()}
    assert np.linalg.norm(center_of_mass(moved)-(rotation@center_of_mass(p)+translation))<1e-12
    count=84;duration=.7;dt=duration/count;omega=2*np.pi/duration;poses=[]
    for i in range(count):
        angle=2*np.pi*i/count;c,s=np.cos(angle),np.sin(angle)
        r=np.array([[c,-s,0.],[s,c,0.],[0.,0.,1.]])
        poses.append({k:r@v for k,v in p.items()})
    actual=angular_momentum(poses,dt)[0];com=center_of_mass(p);inertia=np.zeros((3,3))
    for name,mass,centre,axis,radius in parts:
        offset=centre-com;length=np.linalg.norm(axis);unit=axis/length
        inertia+=mass*(np.dot(offset,offset)*np.eye(3)-np.outer(offset,offset))
        inertia+=mass*(length*radius)**2*(np.eye(3)-np.outer(unit,unit))
    # Central differences of a rigid rotation multiply the exact velocity by
    # sinc(delta angle). Include that known discretization instead of hiding it.
    expected_h=inertia@np.array([0.,0.,omega])*np.sin(omega*dt)/(omega*dt)
    error=float(np.linalg.norm(actual-expected_h));assert error<1e-11
    report={'status':'pass','scope':'normalized landmark/inertia proxy and rigid-motion identities; no measured GRF or gait acceptance',
        'model_version':MODEL_VERSION,'source_sha256':hashlib.sha256((ROOT/'tools/body_dynamics.py').read_bytes()).hexdigest(),
        'synthetic_trunk_com_m':trunk[2].tolist(),'trunk_radius_fraction':trunk[4],
        'pelvis_animation_root_does_not_shift_trunk_com':True,'total_mass':sum(row[1] for row in parts),
        'rigid_rotation_momentum_error':error,'coordinate_equivariance':True}
    (ROOT/'reports/body_model_contract.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))


if __name__=='__main__':
    if 'bpy' in sys.modules:
        import os,traceback
        try:main()
        except BaseException:
            traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
        sys.stdout.flush();sys.stderr.flush();os._exit(0)
    else:main()
