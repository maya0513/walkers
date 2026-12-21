"""Replay isolated simultaneous-solver controls through the editable author.

No runtime dependency: these controls are baked into ordinary Blender Actions
and GLB tracks by build_character. Loading a candidate is not accepting it.
"""
import math
import hashlib
from pathlib import Path
import numpy as np
from scipy.interpolate import BPoly
from mathutils import Vector,Quaternion

from motion_authoring import Author,DURATIONS,DUTIES,profile_settings
from body_dynamics import GRAVITY,center_of_mass,angular_momentum,derivative
from periodic_support import support_loads
from coupled_body import geometry_fingerprint


def validated_contact_plan(solution, name):
    """Explicit contact set, distinct from tolerance-based skin proximity."""
    count=round(DURATIONS[name]*60)
    plan=solution.get('contact_plan',{})
    if not isinstance(plan,dict):raise ValueError('Invalid coupled contact plan object')
    states=plan.get('states')
    if (solution.get('sample_count')!=count or plan.get('phase_space')!='unit_cycle'
            or not isinstance(states,list) or len(states)!=count
            or any(not isinstance(row,list) or len(row)!=2 or
                any(type(value) is not bool for value in row) for row in states)):
        raise ValueError('Missing or invalid coupled contact plan')
    expected=((np.arange(count)[:,None]/count+np.array([0.,.5]))%1<=DUTIES[name]+1e-10).tolist()
    if states!=expected:raise ValueError('Coupled contact plan differs from its solved cycle')
    return states


class PeriodicControls:
    def __init__(self,controls):
        self.controls=np.asarray(controls,dtype=float)
        if len(self.controls)<4 or not np.isfinite(self.controls).all():raise ValueError('Invalid periodic controls')

    def __call__(self,phase,nu=0):
        phases=np.atleast_1d(phase).astype(float)%1
        count=len(self.controls);x=phases*count;index=np.floor(x).astype(int);u=x-index
        if nu==0:weights=np.array([(1-u)**3,3*u**3-6*u*u+4,-3*u**3+3*u*u+3*u+1,u**3]).T/6
        elif nu==1:weights=np.array([-.5*(1-u)**2,1.5*u*u-2*u,-1.5*u*u+u+.5,.5*u*u]).T*count
        elif nu==2:weights=np.array([1-u,3*u-2,-3*u+1,u]).T*count**2
        else:raise ValueError('Only C2 phase derivatives are defined')
        result=np.zeros((len(phases),*self.controls.shape[1:]))
        for j in range(4):
            values=self.controls[(index+j-1)%count]
            result+=values*weights[:,j].reshape((-1,)+(1,)*(self.controls.ndim-1))
        return result[0] if np.isscalar(phase) else result


class JointRayCurve:
    def __init__(self,coordinates,hip,lateral,upper,lower):
        self.coordinates=coordinates;self.x=coordinates.x
        self.hip=hip;self.lateral=lateral;self.upper=upper;self.lower=lower

    def __call__(self,u):
        ray,knee=self.coordinates(float(u))
        hip=np.asarray(self.hip(float(u)),dtype=float)
        radius2=self.upper**2+self.lower**2+2*self.upper*self.lower*np.cos(knee)
        sagittal2=radius2-(self.lateral-hip[0])**2
        if sagittal2<=0:raise ValueError('Coupled swing cannot reach its lateral plane')
        radius=np.sqrt(sagittal2)
        return np.array([self.lateral,hip[1]-radius*np.sin(ray),hip[2]-radius*np.cos(ray)])


class CoupledAuthor(Author):
    def __init__(self,*args,**kwargs):
        self.coupled={};self.pelvis_pitch_curves={};self.swing_foot_curves={}
        super().__init__(*args,**kwargs)

    def foot_angles(self,name,t):
        if name not in self.swing_foot_curves or t<=DUTIES[name]:
            return super().foot_angles(name,t)
        u=(t-DUTIES[name])/(1-DUTIES[name])
        return tuple(float(curve(u)) for curve in self.swing_foot_curves[name])

    def body_base(self,name,phase):
        if name not in self.coupled:return super().body_base(name,phase)
        phase%=1;jog=name=='Jog'
        p={n:m.copy() for n,m in self.rest.items()}
        yaw,roll,chest_yaw=[float(v) for v in self.body_phase_data(name,phase)]
        pitch=math.radians(3. if jog else .6)+float(self.pelvis_pitch_curves[name](phase))
        self.rotate(p,'Hips',Quaternion(Vector((1,0,0)),pitch))
        self.rotate(p,'Hips',Quaternion(Vector((0,1,0)),roll))
        self.rotate(p,'Hips',Quaternion(Vector((0,0,1)),yaw))
        compensation=self.torso_curves[name](phase)
        for bone,share in (('Spine',.45),('Chest',.35),('UpperChest',.20)):
            self.rotate(p,bone,Quaternion(Vector((0,0,1)),chest_yaw*share))
            self.rotate(p,bone,Quaternion(Vector((0,1,0)),-roll*.65*share))
            for axis,angle in zip(((1,0,0),(0,1,0),(0,0,1)),compensation):
                self.rotate(p,bone,Quaternion(Vector(axis),float(angle)*share))
        self.rotate(p,'Neck',Quaternion(Vector((0,0,1)),-.35*(yaw+chest_yaw)))
        shift=Vector(self.root_curves[name](phase))-p['Hips'].translation
        for n in p:
            if n!='Root':p[n].translation+=shift
        return p

    def apply_coupled(self,solution):
        import json
        name=solution['clip']
        if solution.get('status')!='unvalidated_candidate':raise ValueError('Numerical solve has not finished')
        if solution.get('input_geometry')!=geometry_fingerprint(self):raise ValueError('Coupled solution was produced for a different or unrecorded rig/mesh')
        for filename in ('motion_authoring.py','periodic_support.py','body_dynamics.py','coupled_body.py','refine_support.py',
                         'joint_swing.py','swing_trajectory.py','coupled_solution.py','build_character.py','coupled_optimizer.py','contact_wrench.py',
                         'foot_geometry.py','swing_foot.py','support_posture.py','recovery_order.py','analyze_swing_polynomials.py','support_loading.py','body_symmetry.py'):
            digest=hashlib.sha256(Path(__file__).with_name(filename).read_bytes()).hexdigest()
            if solution.get('source_sha256',{}).get(filename)!=digest:
                raise ValueError('Coupled replay code changed; reevaluate the numerical controls before baking: '+filename)
        if abs(solution['duration']-DURATIONS[name])>1e-9 or abs(solution['duty']-DUTIES[name])>1e-9:
            raise ValueError('Coupled duration/duty differs from the active authoring profile')
        if json.dumps(solution['authoring_settings'],sort_keys=True)!=json.dumps(profile_settings(),sort_keys=True):
            raise ValueError('Coupled authoring settings differ; do not silently re-author an older numerical solution')
        if profile_settings().get('body_symmetry',{}).get(name,False):
            from body_symmetry import mirror_control_errors
            if abs(mirror_control_errors(solution['root_controls'],solution['torso_controls'],
                    solution['pelvis_pitch_controls'])).max()>1e-7:
                raise ValueError('Coupled body controls violate half-cycle symmetry')
        if profile_settings().get('export_solver_contact_plan',False):
            validated_contact_plan(solution,name)
        self.coupled[name]=solution
        self.swing_foot_curves[name]=tuple(BPoly(np.asarray(solution['swing_foot_curves'][key]['c']),
            np.asarray(solution['swing_foot_curves'][key]['x'])) for key in ('pitch','toe'))
        self.root_curves[name]=PeriodicControls(solution['root_controls'])
        self.torso_curves[name]=PeriodicControls(solution['torso_controls'])
        self.pelvis_pitch_curves[name]=PeriodicControls(solution['pelvis_pitch_controls'])
        self.body_tracks[name,'arm']=PeriodicControls(solution['arm_controls'])
        self.arm_parameters[name]=np.array([1.,0.])
        for side,sign,offset in (('Left',1,0.),('Right',-1,.5)):
            data=solution['swing_coordinates'][side]
            curve=BPoly(np.asarray(data['c']),np.asarray(data['x']))
            upper,lower,foot=[self.rest[side+n].translation for n in ('UpperLeg','LowerLeg','Foot')]
            def hip(u,side=side,offset=offset):
                phase=(DUTIES[name]+u*(1-DUTIES[name])-offset)%1
                return self.body_base(name,phase)[side+'UpperLeg'].translation
            self.swing_curves[name,side]=JointRayCurve(curve,hip,sign*(.02 if name=='Jog' else .05),(lower-upper).length,(foot-lower).length)
        self.constrained_swings.add(name)
        count=round(DURATIONS[name]*60);phases=np.arange(count)/count
        poses=[self.pose(name,float(p))[0] for p in phases]
        positions=[{n:list(m.translation) for n,m in p.items()} for p in poses]
        com=np.array([center_of_mass(p) for p in positions])
        force=derivative(com,DURATIONS[name]/count,2)+np.array([0.,0.,GRAVITY])
        sharing=np.asarray(solution['normal_sharing'],dtype=float)
        contact=(phases[:,None]+np.array([0.,.5]))%1<=DUTIES[name]+1e-10
        if sharing.shape!=(count,2) or not np.isfinite(sharing).all() or np.any(sharing<0) or np.any(sharing[~contact]>1e-8):
            raise ValueError('Invalid coupled normal-load sharing')
        if np.max(abs(sharing.sum(axis=1)[contact.any(axis=1)]-1))>1e-7:raise ValueError('Coupled support shares must sum to one')
        self.solutions[name]={**solution,'root':np.asarray(self.root_curves[name](phases)).tolist(),
            'torso':np.asarray(self.torso_curves[name](phases)).tolist(),
            'loads':(sharing*np.maximum(0.,force[:,2,None]/GRAVITY)).tolist(),
            'load_definition':'feasible pressure-region sharing of final-pose inverse force; not measured GRF',
            'numerical_candidate_accepted':False}
