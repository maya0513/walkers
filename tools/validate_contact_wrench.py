"""Closed-form contact-sharing tests, including zero-normal-force mechanics."""
import json
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'.cache/authoring'))
sys.path.insert(0,str(ROOT/'tools'))
import numpy as np
from contact_wrench import NormalLoadSharing


def main():
    left=np.array([[-.05,-.4],[.05,-.4],[.05,-.2],[-.05,-.2]])
    right=left+np.array([0,.6])
    polygons=[[left,right]]*4
    contacts=np.array([[1,1],[1,0],[0,1],[0,0]],dtype=bool)
    model=NormalLoadSharing(polygons,contacts,np.array([[.8,.2],[1,0],[0,1],[0,0]]))
    weights=model.weights(np.array([[0,0],[0,-.3],[0,.3],[0,0]]))
    assert 1/3-1e-8<=weights[0,0]<=2/3+1e-8,weights
    assert np.allclose(weights[1:],[ [1,0],[0,1],[0,0]])
    wrench=np.array([[0,0],[0,-.3],[0,.3],[.01,0]])
    errors=model.deficits(wrench,weights)
    assert np.linalg.norm(errors[:3],axis=1).max()<1e-8,errors
    assert np.isclose(np.linalg.norm(errors[-1]),.01),errors
    outside=model.weights(np.array([[0,1],[0,-.3],[0,.3],[0,0]]))
    deficit=model.deficits(np.array([[0,1],[0,-.3],[0,.3],[0,0]]),outside)
    assert np.linalg.norm(deficit[0])>.5,'Outside-foot COP may not become feasible by redistributing load'
    report={'status':'pass','scope':'normal-sharing convex geometry, not measured pressure or motion acceptance',
        'weights':weights.tolist(),'wrench_deficit':errors.tolist(),
        'checks':['sharing interval from lifted foot polygons','single support and flight masks','finite zero-force moment deficit','outside support remains invalid']}
    (ROOT/'reports/contact_wrench_contract.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2))


if __name__=='__main__':
    if 'bpy' in sys.modules:
        import os
        try:main()
        except BaseException:
            import traceback
            traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
        sys.stdout.flush();os._exit(0)
    else:main()
