"""Authored posture constraints conditioned on support, not animation curves.

Angles are geometric bone-chain flexion in this production model. These are
artistic constraints, not clinical definitions of a universally correct gait.
The smooth skin proxy is for numerical optimization; final contact is measured
independently on the saved, deformed mesh and the actual floor.
"""
import numpy as np


def smooth_support_centres(skin,softness=.001):
    skin=np.asarray(skin,dtype=float)
    if skin.ndim!=3 or skin.shape[1]<1 or skin.shape[2]!=3 or not np.isfinite(skin).all():
        raise ValueError('Expected finite per-frame deformed foot vertices')
    if not np.isfinite(softness) or softness<=0.:raise ValueError('Invalid support softness')
    heights=skin[:,:,2]
    weights=np.exp(-(heights-heights.min(axis=1,keepdims=True))/softness)
    weights/=weights.sum(axis=1,keepdims=True)
    return (skin*weights[:,:,None]).sum(axis=1)


def support_posture_margins(positions,skin,knees,contacts,idle_height,*,passage_cap_degrees=35.,
        remote_cap_degrees=45.,distance_width=.08,maximum_mean_drop=.035,hip_passage_cap_degrees=None):
    hip_cap=passage_cap_degrees if hip_passage_cap_degrees is None else hip_passage_cap_degrees
    if not (0.<passage_cap_degrees<=remote_cap_degrees<180. and distance_width>0. and maximum_mean_drop>0.):
        raise ValueError('Invalid authored support posture limits')
    if not np.isfinite([idle_height,passage_cap_degrees,remote_cap_degrees,distance_width,maximum_mean_drop,hip_cap]).all():
        raise ValueError('Nonfinite authored support posture limits')
    if not 0.<hip_cap<=remote_cap_degrees:raise ValueError('Invalid hip-passage production limit')
    knees=np.asarray(knees,dtype=float);contacts=np.asarray(contacts,dtype=bool)
    if knees.ndim!=2 or knees.shape[1]!=2 or contacts.shape!=knees.shape or not np.isfinite(knees).all():
        raise ValueError('Expected two knee/contact observations per frame')
    count=len(knees)
    if count<1 or len(skin)!=2:raise ValueError('Missing supported body observations')
    p={name:np.asarray(positions[name],dtype=float) for name in ['Hips','Head','LeftUpperLeg','RightUpperLeg']}
    if any(v.shape!=(count,3) or not np.isfinite(v).all() for v in p.values()):
        raise ValueError('Invalid body positions')
    margins={}
    for j,side in enumerate(['Left','Right']):
        support=smooth_support_centres(skin[j])
        if len(support)!=count:raise ValueError('Skin/body frame counts differ')
        for name,bone in [('head','Head'),('hip',side+'UpperLeg')]:
            # Side-view passage: keep a smooth condition around the crossing,
            # rather than switching an inequality at a discrete contact vertex.
            distance=p[bone][:,1]-support[:,1]
            near=np.exp(-(distance/distance_width)**2)
            passage_cap=passage_cap_degrees if name=='head' else hip_cap
            cap=np.radians(remote_cap_degrees-(remote_cap_degrees-passage_cap)*near)
            margins[f'{side}_{name}_passage_knee']=(cap-knees[:,j])[contacts[:,j]]
    # Leave ten micrometres for saved float bone poses; the independent
    # validator keeps the nominal limit rather than weakening its threshold.
    minimum_mean=idle_height-maximum_mean_drop+.00001
    margins['mean_pelvis_drop']=np.array([(p['Hips'][:,2].mean()-minimum_mean)/.01])
    return margins
