"""Simultaneous contact, root, swing, pelvis, torso and arm authoring.

This solver writes an isolated, unvalidated numerical candidate. It never
replaces the working character. Captured trajectories are not solver inputs.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import sys
import tempfile
import time
from collections import OrderedDict

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
sys.path.insert(0,str(ROOT/'.cache/authoring'))
import numpy as np
from scipy.interpolate import BPoly,CubicSpline,PPoly
from scipy.optimize import least_squares,minimize,OptimizeResult

from coupled_body import CoupledBody,mechanics,geometry_fingerprint
from body_dynamics import GRAVITY,derivative,MODEL_VERSION,MASS_REFERENCE
from periodic_support import support_loads
from contact_wrench import NormalLoadSharing
from coupled_solution import PeriodicControls
from refine_support import periodic_control_basis,hull,outside_vector
from swing_foot import default_pitches,recovery_curves
from foot_geometry import MAX_AUTHORED_CONTACT_GAP
from support_posture import support_posture_margins
from recovery_order import recovery_order_margins,departure_margins,recovery_rate_margins,terminal_rate_margins
from joint_swing import minimum_jerk_coordinates
from analyze_swing_polynomials import extremum
from support_loading import loading_margins
from body_symmetry import BodyMirrorSpace,mirror_control_errors

LEGACY_LAYOUT='root3_torso3_arm2_pelvis_pitch1_periodic_controls_plus_swing_keys2_v1'
LAYOUT='root3_torso3_arm2_pelvis_pitch1_swing_keys2_foot_pitch4_toe_release1_v2'
ACTIVE_OUTPUT=None
ACTIVE_INPUTS=()


def validate_candidate_output(path,inputs):
    if path.is_symlink():raise ValueError('Candidate output is a symlink')
    for source in inputs:
        if path.resolve()==source.resolve() or (path.exists() and os.path.samefile(path,source)):
            raise ValueError('Candidate output aliases an input')


def write_candidate(path,document,inputs):
    """Atomic replacement preserves unrelated hard links and input bytes."""
    validate_candidate_output(path,inputs)
    temporary=None
    try:
        with tempfile.NamedTemporaryFile(mode='w',dir=path.parent,delete=False) as file:
            temporary=Path(file.name);file.write(json.dumps(document,indent=2)+'\n')
        validate_candidate_output(path,inputs)
        os.replace(temporary,path)
    finally:
        if temporary is not None:temporary.unlink(missing_ok=True)


def slsqp_cost_scale(initial_cost,previous_scale=None):
    """Keep restart gradients on the same scale as the preceding local solve.

    Dividing by the newly reduced cost can amplify a resumed first step by
    hundreds of times. This positive constant changes conditioning only.
    """
    if not math.isfinite(initial_cost) or initial_cost<0:
        raise ValueError('Invalid SLSQP initial cost')
    if previous_scale is not None and (not math.isfinite(previous_scale) or previous_scale<=0):
        raise ValueError('Invalid SLSQP warm-start objective scale')
    return max(1.,initial_cost,previous_scale if previous_scale is not None else 0.)


BARRIER_ANGLE_SCALE=math.radians(2.)
DEFAULT_BARRIER_PREFIXES=('posture_','loading_','support_knee','knee_at_30pct',
    'actual_trunk_','recovery_')
CONTACT_BARRIER_PREFIXES=('contact_wrench','flight_momentum','flight_force','friction',
    'positive_support','maximum_support','foot_loading')

def barrier_residuals(blocks,prefixes,weight):
    """Heavy one-sided penalties for selected constraint margins.

    Margins are >=0 when satisfied (constraint_blocks convention). Angle
    margins are normalised by 2 degrees; pelvis-drop and loading margins
    already carry their own dimensional scales in support_posture /
    support_loading. Satisfied blocks contribute exactly zero, so this
    never rewards trading a satisfied posture limit for mechanics.
    """
    if not math.isfinite(weight) or weight<0:
        raise ValueError('Invalid barrier weight')
    values=[]
    for name,block in blocks.items():
        if not any(name==prefix or name.startswith(prefix) for prefix in prefixes):
            continue
        angle=(name in ('support_knee','knee_at_30pct')
               or (name.startswith('posture_') and name.endswith('_knee'))
               or name.startswith(('actual_trunk_','recovery_')))
        if angle:scale=BARRIER_ANGLE_SCALE
        elif name in ('posture_mean_pelvis_drop','loading_central_support_load'):
            # Margins are in 10 mm / 1 BW; normalise to 2.5 mm / .25 BW so
            # a millimetre-scale pelvis violation is not negligible next
            # to degree-scale knee violations.
            scale=.25
        else:scale=1.
        values.append((weight*np.minimum(np.asarray(block,dtype=float)/scale,0.)).ravel())
    return values


def select_blocks(blocks,prefixes):
    """Constraint blocks whose names match a prefix; empty means all."""
    if not prefixes:return blocks
    return {name:values for name,values in blocks.items()
            if any(name==prefix or name.startswith(prefix) for prefix in prefixes)}


def endpoint_coordinates(delta, upper, lower, minimum_knee_degrees):
    """C2 continuation for *infeasible solver trials*, never accepted IK.

    acos(clamp(c,-1,1)) can flatten a trial to a straight knee and create
    enormous fitted endpoint derivatives at the clamp. Continue the angle
    quadratically outside a nonsingular range instead. Separate raw-cosine
    constraints below reject that continuation in every accepted trajectory.
    """
    delta=np.asarray(delta,dtype=float)
    cosine=(np.sum(delta*delta,axis=-1)-upper*upper-lower*lower)/(2*upper*lower)
    if not np.isfinite(cosine).all():raise ValueError('Nonfinite swing endpoint')
    low,high=np.cos(np.radians(115.)),np.cos(np.radians(minimum_knee_degrees))
    safe=np.clip(cosine,low,high);excess=cosine-safe
    sine=np.sqrt(1-safe*safe)
    knee=np.arccos(safe)-excess/sine-safe*excess*excess/(2*sine**3)
    return np.stack((np.arctan2(-delta[...,1],-delta[...,2]),knee),axis=-1),cosine


def warm_parameters(warm,expected_count):
    """Migrate old *initial guesses*, never old motion acceptance/replay."""
    parameters=np.asarray(warm['parameters'],dtype=float)
    if warm.get('parameter_layout')==LEGACY_LAYOUT:
        parameters=np.r_[parameters,np.full(5,10.)]
    elif warm.get('parameter_layout')!=LAYOUT:
        raise ValueError('Unknown warm-start parameter layout')
    if parameters.shape!=(expected_count,) or not np.isfinite(parameters).all():
        raise ValueError('Invalid warm-start parameters')
    return parameters


class CoupledCycle:
    def __init__(self,author,name,control_count=12,*,barrier_weight=0.,
                 barrier_prefixes=DEFAULT_BARRIER_PREFIXES,residual_weights=None,
                 posture_overrides=None,loading_overrides=None,body_mirror_override=None):
        from motion_authoring import DURATIONS,DUTIES,SWING_GUIDES,profile_settings
        self.author,self.name=author,name
        self.duration,self.duty=DURATIONS[name],DUTIES[name]
        posture=profile_settings().get('support_posture',{}).get(name)
        self.posture_limits=dict(posture) if posture is not None else None
        if posture_overrides:
            if self.posture_limits is None:self.posture_limits={}
            self.posture_limits.update(posture_overrides)
        self.knee30_cap_degrees=(self.posture_limits.pop('knee_at_30pct_cap_degrees',None)
                                 if self.posture_limits is not None else None)
        self.recovery_limits=profile_settings().get('swing_recovery',{}).get(name)
        self.smoothness=profile_settings().get('trajectory_smoothness',{}).get(name)
        self.departure_limits=profile_settings().get('departure_recovery',{}).get(name)
        self.swing_interpolation=profile_settings().get('swing_interpolation',{}).get(name,'legacy_C2')
        self.recovery_rate_limits=profile_settings().get('recovery_rates',{}).get(name)
        loading=profile_settings().get('support_loading',{}).get(name)
        self.loading_limits=dict(loading) if loading is not None else None
        if loading_overrides:
            if self.loading_limits is None:self.loading_limits={}
            self.loading_limits.update(loading_overrides)
        self.barrier_weight=float(barrier_weight)
        self.barrier_prefixes=tuple(barrier_prefixes)
        self.residual_weights=dict(residual_weights or {})
        for key,value in self.residual_weights.items():
            if not math.isfinite(value) or value<=0:
                raise ValueError('Invalid residual weight: '+key)
        self.body_mirror=(profile_settings().get('body_symmetry',{}).get(name,False)
                          if body_mirror_override is None else body_mirror_override)
        self.contact_sharing=profile_settings().get('contact_sharing',{}).get(name,'inverse_pressure_region')
        self.trunk_limits=profile_settings().get('actual_trunk_pose',{}).get(name)
        self.load_shape=profile_settings().get('load_shape',{}).get(name)
        self.late_extension_start=self.recovery_limits['late_extension_start'] if self.recovery_limits is not None else .5
        self.count=round(self.duration*60)
        self.phases=np.arange(self.count)/self.count
        self.dt=self.duration/self.count
        self.controls=control_count
        self.width=1-self.duty
        self.guide_keys=np.radians(np.array([row[1:] for row in SWING_GUIDES[name]]))
        self.times=np.array([0.]+[row[0] for row in SWING_GUIDES[name]]+[1.])
        self.model=CoupledBody(author,name)
        self.body_index=self.model.index
        self.t=(self.phases[:,None]+np.array([0.,.5]))%1
        self.contact=self.t<=self.duty+1e-10
        self.nominal_loads=support_loads(name,self.phases,self.duty)
        self.flight=~self.contact.any(axis=1)
        self.stance_angles=np.asarray([[author.foot_angles(name,t) for t in row] for row in self.t])
        self.targets=np.asarray([[author.stance_geometry(name,side,min(t,self.duty))[0] for side,t in zip(('Left','Right'),row)] for row in self.t])
        self.targets[:,:,0]=np.array([.05,-.05]) if name=='Walk' else np.array([.02,-.02])
        self.basis=periodic_control_basis(self.phases,control_count)
        initial_root=np.array([author.root_curves[name](p) for p in self.phases])
        self.root0=np.linalg.lstsq(self.basis,initial_root,rcond=None)[0]
        torso=np.array([author.torso_curves[name](p) if name in author.torso_curves else np.zeros(3) for p in self.phases])
        self.torso0=np.linalg.lstsq(self.basis,torso,rcond=None)[0]
        gain,lag=author.arm_parameters[name]
        arms=author.body_tracks[name,'arm']((self.phases+lag)%1)
        arms[:,0]*=gain
        self.arm0=np.linalg.lstsq(self.basis,arms,rcond=None)[0]
        self.arm_basis=[periodic_control_basis((self.phases+offset)%1,control_count) for offset in (0.,.5)]
        self.guide_count=len(self.guide_keys)
        self.lengths={}
        for side in ('Left','Right'):
            h,k,a=[np.array(author.rest[side+n].translation) for n in ('UpperLeg','LowerLeg','Foot')]
            self.lengths[side]=(np.linalg.norm(k-h),np.linalg.norm(a-k))
        # Fixed one-sided support observations for analytic C2 boundary jets.
        # All hip samples are recomputed from the current full-body controls.
        # Both hip and contact samples are float64; no Vector quantisation in
        # the boundary derivatives. Smaller stencils avoid truncation error.
        self.endpoint_step=.0002
        self.extra_phases=[];self.endpoint_targets={}
        for side,offset in (('Left',0.),('Right',.5)):
            for endpoint,direction in ((0.,-1),(1.,1)):
                u=endpoint+direction*np.arange(6)*self.endpoint_step
                t=self.duty+u*self.width if endpoint==0 else (u-1)*self.width
                phases=(t-offset)%1
                start=len(self.extra_phases);self.extra_phases.extend(phases)
                foot=np.asarray([author.stance_geometry(name,side,float(value))[0] for value in t])
                foot[:,0]=self.targets[0,0 if side=='Left' else 1,0]
                self.endpoint_targets[side,endpoint]=(slice(start,start+6),foot,direction)
        self.extra_phases=np.asarray(self.extra_phases)
        self.extra_basis=periodic_control_basis(self.extra_phases,control_count)
        self.dense_u=np.linspace(0,1,97)
        self.calls=0;self.started=time.perf_counter()
        self.initial=np.full(control_count*9+self.guide_count*2+5,10.)
        # Freeze only support hulls, not the body, limb or support impulses.
        initial=self.evaluate(self.initial,need_hulls=True)
        self.refresh_support(initial)

    def refresh_support(self,state):
        self.foot_polygons=state['foot_polygons']
        self.sharing_model=NormalLoadSharing(self.foot_polygons,self.contact,self.nominal_loads)

    def decode(self,x):
        d=np.asarray(x)-10.;k=self.controls
        root=self.root0+.1*d[:3*k].reshape((k,3))
        torso=self.torso0+.1*d[3*k:6*k].reshape((k,3))
        arm=self.arm0+.1*d[6*k:8*k].reshape((k,2))
        pitch=.1*d[8*k:9*k]
        end=9*k+2*self.guide_count
        guide=self.guide_keys+.1*d[9*k:end].reshape((self.guide_count,2))
        foot=default_pitches(self.name)+.1*d[end:end+4]
        toe_release=.35+.1*d[end+4]
        return root,torso,arm,pitch,guide,foot,toe_release

    def swing_curves(self,root,torso,pitch,guide):
        points,_=self.model.base(self.extra_phases,self.extra_basis@root,self.extra_basis@torso,self.extra_basis@pitch)
        curves={};boundary_cosines=[]
        for side in ('Left','Right'):
            l1,l2=self.lengths[side];end_jets=[]
            for endpoint in (0.,1.):
                rows,foot,direction=self.endpoint_targets[side,endpoint]
                hip=points[rows,self.body_index[side+'UpperLeg']]
                delta=foot-hip
                coordinates,cosine=endpoint_coordinates(delta,l1,l2,8. if self.name=='Walk' else 12.)
                boundary_cosines.extend(cosine)
                fit=np.polynomial.polynomial.polyfit(direction*np.arange(6),coordinates,4)
                end_jets.append([coordinates[0],fit[1]/self.endpoint_step,2*fit[2]/self.endpoint_step**2])
            values=[end_jets[0][0]]
            for thigh,knee in guide:
                values.append([thigh-np.arctan2(l2*np.sin(knee),l1+l2*np.cos(knee)),knee])
            values.append(end_jets[1][0]);values=np.asarray(values)
            if self.swing_interpolation=='minimum_jerk_C4':
                curves[side]=minimum_jerk_coordinates(self.times,values,end_jets)
                continue
            interpolation=CubicSpline(self.times,values,bc_type=((1,end_jets[0][1]),(1,end_jets[1][1])))
            jets=[[value,interpolation(t,1),interpolation(t,2)] for t,value in zip(self.times,values)]
            jets[0],jets[-1]=end_jets
            curves[side]=BPoly.from_derivatives(self.times,jets)
        return curves,np.asarray(boundary_cosines)

    def evaluate(self,x,need_hulls=False):
        root,torso,arm,pitch,guide,foot,toe_release=self.decode(x)
        roots,torsos,pitches=self.basis@root,self.basis@torso,self.basis@pitch
        curves,boundary_cosines=self.swing_curves(root,torso,pitch,guide)
        body,_=self.model.base(self.phases,roots,torsos,pitches)
        targets=self.targets.copy();angular=[]
        foot_curves=recovery_curves(self.name,foot,toe_release)
        foot_angles=self.stance_angles.copy()
        for j,side in enumerate(('Left','Right')):
            mask=~self.contact[:,j];u=(self.t[mask,j]-self.duty)/self.width
            foot_angles[mask,j]=np.stack([curve(u) for curve in foot_curves],axis=1)
            coordinates=curves[side](u)
            hip=body[mask,self.body_index[side+'UpperLeg']]
            l1,l2=self.lengths[side]
            r2=l1*l1+l2*l2+2*l1*l2*np.cos(coordinates[:,1])
            r=np.sqrt(np.maximum(.001,r2-(targets[mask,j,0]-hip[:,0])**2))
            targets[mask,j,1]=hip[:,1]-r*np.sin(coordinates[:,0])
            targets[mask,j,2]=hip[:,2]-r*np.cos(coordinates[:,0])
            angular.append(curves[side](self.dense_u))
        arms=np.stack([b@arm for b in self.arm_basis],axis=1)
        state=self.model.evaluate(self.phases,roots,torsos,arms,targets,foot_angles,
            pelvis_pitch=pitches,return_skin=True)
        com,momentum=mechanics(state['positions'],self.dt)
        force=derivative(com,self.dt,2)+np.array([0.,0.,GRAVITY])
        rate=derivative(momentum,self.dt)
        knees=[];miss=[]
        for j,side in enumerate(('Left','Right')):
            h,k,a=[state['positions'][side+n] for n in ('UpperLeg','LowerLeg','Foot')]
            first,second=k-h,a-k
            cosine=np.sum(first*second,axis=1)/(np.linalg.norm(first,axis=1)*np.linalg.norm(second,axis=1))
            knees.append(np.arccos(np.clip(cosine,-1.,1.)))
            miss.append(a-targets[:,j])
        skin_min=np.stack([points[:,:,2].min(axis=1) for points in state['skin']],axis=1)
        polygons=[];foot_polygons=[]
        if need_hulls:
            for i in range(self.count):
                footprints=[]
                for points in state['skin']:
                    near=points[i,points[i,:,2]<=.002,:2]
                    if not len(near):near=points[i,points[i,:,2]<=points[i,:,2].min()+.002,:2]
                    footprints.append(hull(near))
                foot_polygons.append(footprints)
                parts=[footprints[j] for j in range(2) if self.contact[i,j]]
                polygons.append(hull(np.concatenate(parts)) if parts else np.empty((0,2)))
        wrench=np.c_[com[:,0]*force[:,2]-com[:,2]*force[:,0]-rate[:,1],
                     com[:,1]*force[:,2]-com[:,2]*force[:,1]+rate[:,0]]/GRAVITY
        cop=wrench/np.maximum(force[:,2,None]/GRAVITY,1e-8)
        if hasattr(self,'sharing_model'):
            if self.contact_sharing=='phase_weighted':
                sharing=self.nominal_loads/np.maximum(self.nominal_loads.sum(axis=1,keepdims=True),1e-12)
            else:
                sharing=self.sharing_model.weights(cop)
            deficits=self.sharing_model.deficits(wrench,sharing*np.maximum(0.,force[:,2,None]/GRAVITY))
        else:
            sharing=self.nominal_loads/np.maximum(self.nominal_loads.sum(axis=1,keepdims=True),1e-12)
            deficits=np.zeros((self.count,2))
        return {'root_controls':root,'torso_controls':torso,'arm_controls':arm,'pelvis_pitch_controls':pitch,'guide':guide,
            'foot_pitches':foot,'toe_release':toe_release,'foot_curves':foot_curves,'foot_angles':foot_angles,
            'root':roots,'torso':torsos,'pelvis_pitch':pitches,'curves':curves,'angular':np.asarray(angular),
            'boundary_cosines':boundary_cosines,
            'targets':targets,'state':state,'com':com,'force':force,'momentum_rate':rate,
            'knees':np.stack(knees,axis=1),'miss':np.stack(miss,axis=1),'skin_min':skin_min,'polygons':polygons,
            'foot_polygons':foot_polygons,'normal_sharing':sharing,'wrench_deficit':deficits}

    def residual(self,x):
        return self.residual_state(self.evaluate(x))

    def residual_state(self,e):
        force=e['force'];normal=force[:,2]/GRAVITY
        from motion_authoring import STANCE_KNEE_GUIDES,smooth
        keys=np.array(STANCE_KNEE_GUIDES[self.name])
        guide=np.radians(np.interp(self.t,keys[:,0],keys[:,1]))
        max_force=1.8 if self.name=='Walk' else 2.8
        min_force=.5 if self.name=='Walk' else 0.
        max_knee=np.radians(40 if self.name=='Walk' else 50)
        minimum_air=np.radians(6 if self.name=='Walk' else 10)
        knee_velocity=derivative(e['knees'],self.dt)
        max_speed=np.radians(500 if self.name=='Walk' else 750)
        u=(self.t-self.duty)/self.width
        height=.025 if self.name=='Walk' else .035
        clearance=np.array([[height*smooth(t/.16)*smooth((1-t)/.16) if not contact else 0. for t,contact in zip(row,contacts)] for row,contacts in zip(u,self.contact)])
        dense=e['angular']
        late=(self.dense_u>self.late_extension_start)&(self.dense_u<.94)
        angular_speed=np.stack([e['curves'][side](self.dense_u,1)[:,1]/(self.width*self.duration) for side in ('Left','Right')])
        angular_acceleration=np.stack([e['curves'][side](self.dense_u,2)[:,1]/(self.width*self.duration)**2 for side in ('Left','Right')])
        weights=self.residual_weights
        residual=[
            (force[self.flight]/GRAVITY/.035*weights.get('flight',1.)).ravel(),
            (e['momentum_rate'][self.flight]/(GRAVITY*.04)*weights.get('flight',1.)).ravel(),
            (e['wrench_deficit'][~self.flight]/.008*weights.get('wrench',1.)).ravel(),
            (np.maximum(min_force-normal[~self.flight],0)/.05).ravel(),
            (np.maximum(normal[~self.flight]-max_force,0)/.05).ravel(),
            (np.maximum(np.linalg.norm(force[~self.flight,:2],axis=1)/GRAVITY-.8*normal[~self.flight],0)/.05).ravel(),
            (np.maximum(e['knees']-max_knee,0)*self.contact/.08).ravel(),
            ((e['knees']-guide)*self.contact/.25*weights.get('knee_guide',1.)).ravel(),
            (np.maximum(minimum_air-dense[:,:,1],0)/.04).ravel(),
            (np.maximum(dense[:,:,1]-np.radians(115),0)/.08).ravel(),
            (np.maximum(abs(angular_speed)-max_speed,0)/np.radians(150)).ravel(),
            (np.maximum(angular_speed[:,late],0)/np.radians(100)).ravel(),
            (np.maximum(abs(knee_velocity)-max_speed,0)/np.radians(150)).ravel(),
            (angular_acceleration/np.radians(15000)*(self.smoothness['knee_acceleration_weight'] if self.smoothness is not None else .05)).ravel(),
            (e['miss']/.003).ravel(),
            (np.maximum(clearance-e['skin_min'],0)/.003).ravel(),
            ((e['root_controls']-self.root0)/.05*.05).ravel(),
            ((e['torso_controls']-self.torso0)/.15*.025).ravel(),
            ((e['arm_controls']-self.arm0)/.2*.04).ravel(),
            ((e['guide']-self.guide_keys)/.2*.03).ravel(),
            ((e['foot_pitches']-default_pitches(self.name))/.4*.03).ravel(),
            (derivative(e['root'],self.dt,2)/100*.015).ravel(),
            (derivative(e['torso'],self.dt,2)/100*.015).ravel(),
        ]
        if self.smoothness is not None:
            weights=self.smoothness
            root_acceleration=derivative(e['root'],self.dt,2)
            smooth_weight=self.residual_weights.get('smoothness',1.)
            residual.extend([
                (root_acceleration/10.*weights['root_acceleration_weight']*smooth_weight).ravel(),
                (derivative(root_acceleration,self.dt)/200.*weights['root_jerk_weight']*smooth_weight).ravel(),
                (derivative(e['torso'],self.dt,2)/40.*weights['torso_acceleration_weight']*smooth_weight).ravel(),
                (derivative(self.basis@e['arm_controls'],self.dt,2)/200.*weights['arm_acceleration_weight']*smooth_weight).ravel(),
                ((e['guide']-self.guide_keys)/np.radians(15.)*weights['guide_weight']*smooth_weight).ravel(),
            ])
        if self.loading_limits is not None:
            residual.extend([np.minimum(values,0.).ravel()*2.*weights.get('loading',1.) for values in loading_margins(
                e['com'],e['force'],self.phases,self.duty,self.duration,**self.loading_limits).values()])
        if self.load_shape is not None:
            residual.append((normal-self.nominal_loads.sum(axis=1))/self.load_shape['scale_BW']*self.load_shape['weight']*weights.get('load_shape',1.))
        if self.barrier_weight:
            residual.extend(barrier_residuals(
                self.constraint_blocks(e,'contact'),self.barrier_prefixes,self.barrier_weight))
        self.calls+=1
        values=np.concatenate(residual)
        if not np.isfinite(values).all():raise ValueError('Nonfinite whole-body residual')
        return values

    def constraint_blocks(self,e,mode='geometry'):
        """Hard geometry/timing limits; never trade a clamped leg for cost."""
        from motion_authoring import smooth
        raw=e['angular'][:,:,1]
        minimum=np.radians(8 if self.name=='Walk' else 12)
        speed_limit=np.radians(650 if self.name=='Walk' else 1000)
        speed=np.stack([e['curves'][s](self.dense_u,1)[:,1]/(self.width*self.duration) for s in ('Left','Right')])
        late=(self.dense_u>self.late_extension_start)&(self.dense_u<.94)
        tail=raw[:,self.dense_u>=self.late_extension_start]
        rebounds=tail-np.minimum.accumulate(tail,axis=1)
        if self.name=='Walk':
            ceiling=np.radians(np.interp(self.t,[0,.08,.20,.36,.49,self.duty],[23,25,16,16,39.5,40]))
        else:
            ceiling=np.radians(np.interp(self.t,[0,.10,.20,.30,self.duty],[33,45,45,34,38]))
        u=(self.t-self.duty)/self.width
        height=.025 if self.name=='Walk' else .035
        clearance=np.array([[height*smooth(t/.16)*smooth((1-t)/.16) if not c else -.001 for t,c in zip(row,contact)] for row,contact in zip(u,self.contact)])
        blocks={
            # Include every off-grid, one-sided derivative stencil, not just
            # baked collocation frames. A straight/unreachable endpoint is
            # invalid even if its clipped Cartesian IK happens to look finite.
            'endpoint_extension':(np.cos(np.radians(8. if self.name=='Walk' else 12.))-e['boundary_cosines'])/.01,
            'endpoint_folding':(e['boundary_cosines']-np.cos(np.radians(115.)))/.1,
            'swing_knee_lower':(raw-minimum).ravel(),
            'swing_knee_upper':(np.radians(115)-raw).ravel(),
            'actual_air_knee':(e['knees']-minimum)[~self.contact],
            'swing_speed':((speed_limit-abs(speed))/speed_limit).ravel(),
            'late_extension':(-speed[:,late]+.03).ravel(),
            'terminal_rebound':(np.radians(3)-rebounds).ravel(),
            'support_knee':(ceiling-e['knees'])[self.contact],
            'body_knee_speed':((speed_limit-abs((np.roll(e['knees'],-1,axis=0)-e['knees'])/self.dt))/speed_limit).ravel(),
            'target_reach':((.003-abs(e['miss']))/.003).ravel(),
            'skin_floor':((e['skin_min']-clearance)/.003).ravel(),
            # Leave a full millimetre below the independent 2 mm contact
            # boundary; optimizer/replay roundoff must not split a stance.
            'contact_height':((MAX_AUTHORED_CONTACT_GAP-e['skin_min'][self.contact])/.003).ravel(),
        }
        # These are production guards against snapping/overextended recovery,
        # not universal clinical angle or speed limits.
        terminal=self.dense_u>.85
        terminal_limit=np.radians(400 if self.name=='Walk' else 650)
        blocks['terminal_knee_speed']=(1-abs(speed[:,terminal])/terminal_limit).ravel()
        blocks['continuous_terminal_knee_speed']=terminal_rate_margins(
            e['curves'],self.duration,self.duty,float(np.degrees(terminal_limit)))
        if self.body_mirror:
            blocks['body_mirror']=1.-abs(mirror_control_errors(
                e['root_controls'],e['torso_controls'],e['pelvis_pitch_controls']))/1e-7
        if self.trunk_limits is not None:
            trunk=e['state']['positions']['Neck']-e['state']['positions']['Hips']
            lean=np.arctan2(-trunk[:,1],trunk[:,2])
            blocks['actual_trunk_min']=lean-np.radians(self.trunk_limits['minimum_degrees'])
            blocks['actual_trunk_max']=np.radians(self.trunk_limits['maximum_degrees'])-lean
            blocks['actual_trunk_range']=np.array([np.radians(self.trunk_limits['maximum_range_degrees'])-np.ptp(lean)])
            tilt=np.arctan2(np.linalg.norm(trunk[:,:2],axis=1),trunk[:,2])
            blocks['actual_trunk_3d_tilt']=np.radians(self.trunk_limits['maximum_3d_tilt_degrees'])-tilt
        accepting=self.contact&(self.t<.025)
        blocks['accepting_knee']=(e['knees']-np.radians(12 if self.name=='Walk' else 20))[accepting]
        roll,toe=[curve(self.dense_u) for curve in e['foot_curves']]
        foot_speed=np.stack([curve(self.dense_u,1) for curve in e['foot_curves']])/(self.width*self.duration)
        blocks['foot_pitch_low']=roll-np.radians(-35.)
        blocks['foot_pitch_high']=np.radians(85.)-roll
        blocks['toe_range_low']=toe+1e-8
        blocks['toe_range_high']=np.radians(80.)-toe
        blocks['foot_speed']=(1-abs(foot_speed)/np.radians(1200 if self.name=='Walk' else 1800)).ravel()
        full_phase=np.arange(192)/192
        arm_curve=PeriodicControls(e['arm_controls'])
        arm_pose=arm_curve(full_phase);arm_speed=arm_curve(full_phase,1)/self.duration
        arm_low=np.radians([-25,5] if self.name=='Walk' else [-45,75])
        arm_high=np.radians([25,35] if self.name=='Walk' else [30,120])
        arm_rate=np.radians([300,200] if self.name=='Walk' else [550,350])
        blocks['arm_range_low']=(arm_pose-arm_low).ravel()
        blocks['arm_range_high']=(arm_high-arm_pose).ravel()
        blocks['arm_speed']=(1-abs(arm_speed)/arm_rate).ravel()
        torso_speed=PeriodicControls(e['torso_controls'])(full_phase,1)/self.duration
        blocks['torso_speed']=(1-abs(torso_speed)/np.radians(120.)).ravel()
        pelvis_speed=PeriodicControls(e['pelvis_pitch_controls'])(full_phase,1)/self.duration
        blocks['pelvis_speed']=(1-abs(pelvis_speed)/np.radians(70. if self.name=='Walk' else 100.)).ravel()
        if self.posture_limits is not None:
            posture=support_posture_margins(e['state']['positions'],e['state']['skin'],e['knees'],self.contact,
                self.author.idle['Hips'].translation.z,**self.posture_limits)
            blocks.update({'posture_'+name:values for name,values in posture.items()})
        if self.knee30_cap_degrees is not None:
            # Knee flexion 30% of a cycle after landing (contact-relative
            # t=.30), interpolated between collocation frames per side.
            blocks['knee_at_30pct']=np.array([
                np.radians(self.knee30_cap_degrees)-np.interp(
                    .30,self.t[np.argsort(self.t[:,j]),j],
                    e['knees'][np.argsort(self.t[:,j]),j]) for j in range(2)])
        if self.recovery_limits is not None:
            recovery=recovery_order_margins(raw,self.dense_u,**self.recovery_limits)
            blocks.update({'recovery_'+name:values for name,values in recovery.items()})
        if self.departure_limits is not None:
            initial_speed=np.array([e['curves'][side](0.,1)[1]/(self.width*self.duration) for side in ('Left','Right')])
            departure=departure_margins(raw,self.dense_u,initial_speed,duration=self.duration,duty=self.duty,**self.departure_limits)
            blocks.update(departure)
            # A narrow polynomial peak can lie between all97 collocation
            # phases. Certify its extrema without adding a denser phase grid.
            scalar=[PPoly.from_bernstein_basis(BPoly(e['curves'][side].c[:,:,1],e['curves'][side].x)) for side in ('Left','Right')]
            exact_speed=np.array([extremum(curve,1)['absolute_maximum'] for curve in scalar])/(self.width*self.duration)
            blocks['continuous_swing_speed']=1.-exact_speed/speed_limit
            early_end=self.departure_limits['early_cycle_fraction']/self.width
            early_loss=np.array([extremum(curve,lower=0.,upper=early_end)['minimum']-curve(0.) for curve in scalar])
            blocks['continuous_departure_loss']=early_loss+np.radians(self.departure_limits['maximum_early_loss_degrees'])
        if self.recovery_rate_limits is not None:
            blocks.update(recovery_rate_margins(e['curves'],self.duration,self.duty,**self.recovery_rate_limits))
        if mode=='contact':
            if self.loading_limits is not None:
                blocks.update({'loading_'+key:values for key,values in loading_margins(
                    e['com'],e['force'],self.phases,self.duty,self.duration,**self.loading_limits).items()})
            normal=e['force'][:,2]/GRAVITY
            blocks['flight_force']=.07-np.linalg.norm(e['force'][self.flight]/GRAVITY,axis=1)
            blocks['flight_momentum']=.025-np.linalg.norm(e['momentum_rate'][self.flight]/GRAVITY,axis=1)
            blocks['contact_wrench']=.015-np.linalg.norm(e['wrench_deficit'][~self.flight],axis=1)
            blocks['friction']=.01-np.maximum(0.,np.linalg.norm(e['force'][~self.flight,:2],axis=1)/GRAVITY-.8*np.maximum(0.,normal[~self.flight]))
            blocks['positive_support']=normal[~self.flight]-(.5 if self.name=='Walk' else 0.)
            blocks['maximum_support']=(1.8 if self.name=='Walk' else 2.8)-normal[~self.flight]
            interior=self.contact&(self.t>=1/self.count)&(self.t<=self.duty-1/self.count)
            blocks['foot_loading']=(e['normal_sharing']*normal[:,None]-.03)[interior]
        return blocks

    def metrics(self,e):
        maximum_speed=float(np.degrees(abs(derivative(e['knees'],self.dt))).max())
        wrench=np.linalg.norm(e['wrench_deficit'][~self.flight],axis=1)
        blocks=self.constraint_blocks(e,'contact')
        selected=('posture_','loading_','support_knee','knee_at_30pct','actual_trunk_',
                  'recovery_','contact_wrench','flight_momentum','flight_force')
        margins={name:float(values.min()) for name,values in blocks.items()
                 if len(values) and any(name.startswith(prefix) for prefix in selected)}
        knee30=[float(np.degrees(np.interp(.30,self.t[np.argsort(self.t[:,j]),j],
                    e['knees'][np.argsort(self.t[:,j]),j]))) for j in range(2)]
        extra={'wrench_deficit_bw_m_rms':float(np.sqrt(np.mean(wrench**2))) if len(wrench) else None,
            'wrench_deficit_bw_m_max':float(wrench.max()) if len(wrench) else None,
            # Validator normalises by character height (1.78 m metadata);
            # internal deficit covers non-flight samples only, unlike the
            # validator wrench which also sees flight samples.
            'wrench_deficit_per_height_rms':float(np.sqrt(np.mean(wrench**2))/1.78) if len(wrench) else None,
            'pelvis_drop_mm':float(-1000.*(np.mean(e['root'][:,2])-self.author.idle['Hips'].translation.z)),
            'knee_at_30pct_degrees':max(knee30),
            'selected_constraint_margin_minima':margins}
        if self.duty<.5:
            velocity=derivative(e['com'],self.dt)[:,2]
            normal=e['force'][:,2]/GRAVITY
            loading=(self.t>=.12*self.duty)&(self.t<=.45*self.duty)
            central=(self.t>=.25*self.duty)&(self.t<=.70*self.duty)
            extra['maximum_loading_upward_velocity_mps']=float(velocity[loading.any(axis=1)].max())
            extra['minimum_central_normal_load_bw']=float(normal[central.any(axis=1)].min())
        return {**extra,'flight_acceleration_residual_bw_rms':float(np.sqrt(np.mean(np.sum((e['force'][self.flight]/GRAVITY)**2,axis=1)))) if self.flight.any() else None,
            'flight_angular_momentum_rate_bw_m_rms':float(np.sqrt(np.mean(np.sum((e['momentum_rate'][self.flight]/GRAVITY)**2,axis=1)))) if self.flight.any() else None,
            'support_knee_max_degrees':float(np.degrees(e['knees'][self.contact]).max()),
            'air_knee_min_degrees':float(np.degrees(e['knees'][~self.contact]).min()),
            'maximum_central_knee_speed_degrees_per_second':maximum_speed,
            'maximum_adjacent_knee_speed_degrees_per_second':float(np.degrees(abs(np.roll(e['knees'],-1,axis=0)-e['knees'])/self.dt).max()),
            'minimum_raw_swing_knee_degrees':float(np.degrees(e['angular'][:,:,1]).min()),
            'departure_knee_speed_degrees_per_second':[float(np.degrees(e['curves'][side](0.,1)[1])/(self.width*self.duration)) for side in ('Left','Right')],
            'minimum_boundary_stencil_knee_degrees':float(np.degrees(np.arccos(np.clip(e['boundary_cosines'],-1.,1.))).min()),
            'boundary_continuation_samples':int(np.count_nonzero((e['boundary_cosines']>np.cos(np.radians(8. if self.name=='Walk' else 12.)))|(e['boundary_cosines']<np.cos(np.radians(115.))))),
            'skin_min_m':float(e['skin_min'].min()),'root_span_m':np.ptp(e['root'],axis=0).tolist(),
            'root_mean_m':np.mean(e['root'],axis=0).tolist(),
            'root_height_relative_to_idle_mean_m':float(np.mean(e['root'][:,2])-self.author.idle['Hips'].translation.z),
            'head_height_peak_to_peak_m':float(np.ptp(e['state']['positions']['Head'][:,2])),
            'estimated_com_height_peak_to_peak_m':float(np.ptp(e['com'][:,2])),
            'torso_pitch_span_degrees':float(np.ptp(np.degrees(e['torso'][:,0]))),
            'pelvis_pitch_span_degrees':float(np.ptp(np.degrees(e['pelvis_pitch'])))}


def main():
    import bpy
    import build_character as build
    from motion_authoring import Author,configure_profile,profile_settings
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--clip',choices=('Walk','Jog'),default='Jog')
    p.add_argument('--seed',type=Path,default=ROOT/'source/locomotion_solution.json')
    p.add_argument('--max-nfev',type=int,default=40)
    p.add_argument('--control-count',type=int,default=12)
    p.add_argument('--output',type=Path,required=True)
    p.add_argument('--warm-start',type=Path,help='Parameter initial guess only; same seed/layout required; current objective is reevaluated')
    p.add_argument('--solver',choices=('least_squares','barrier','slsqp','feasibility'),default='least_squares',
        help='barrier: least_squares residual plus heavy one-sided penalties on selected constraint blocks')
    p.add_argument('--hard-constraints',choices=('geometry','contact'),default=None)
    p.add_argument('--barrier-weight',type=float,default=0.,
        help='One-sided penalty weight for --barrier-blocks (barrier solver defaults to 10)')
    p.add_argument('--barrier-blocks',default=','.join(DEFAULT_BARRIER_PREFIXES),
        help='Comma-separated constraint-block name prefixes penalised by the barrier')
    p.add_argument('--barrier-contact',action='store_true',
        help='Also penalise contact/flight mechanics blocks (wrench, flight momentum/force, friction, support load)')
    p.add_argument('--wrench-weight',type=float,default=1.)
    p.add_argument('--flight-weight',type=float,default=1.)
    p.add_argument('--knee-guide-weight',type=float,default=1.)
    p.add_argument('--loading-weight',type=float,default=1.)
    p.add_argument('--load-shape-weight',type=float,default=1.)
    p.add_argument('--smoothness-weight',type=float,default=1.)
    p.add_argument('--pelvis-drop-mm',type=float,help='Override authored mean pelvis-drop limit')
    p.add_argument('--passage-cap-degrees',type=float,help='Override authored head-passage knee cap')
    p.add_argument('--knee30-cap-degrees',type=float,help='Override authored knee-at-30%%-cycle cap')
    p.add_argument('--loading-central-min',type=float,help='Override authored minimum central support load (BW)')
    p.add_argument('--loading-velocity-tolerance',type=float,help='Override authored loading velocity tolerance (m/s)')
    p.add_argument('--hard-blocks',default='',
        help='Comma-separated constraint-block prefixes treated as hard in slsqp/feasibility (default: all blocks)')
    p.add_argument('--no-body-symmetry',action='store_true',
        help='Disable profile half-cycle body symmetry for this solve (recorded in formulation)')
    args=p.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    if args.hard_constraints is None:
        args.hard_constraints='contact' if args.solver=='barrier' else 'geometry'
    if args.solver=='barrier' and not args.barrier_weight:
        args.barrier_weight=10.
    if args.barrier_weight<0 or not math.isfinite(args.barrier_weight):
        raise ValueError('Invalid barrier weight')
    barrier_prefixes=tuple(part for part in args.barrier_blocks.split(',') if part)
    hard_prefixes=tuple(part for part in args.hard_blocks.split(',') if part)
    if args.barrier_contact:
        barrier_prefixes+=CONTACT_BARRIER_PREFIXES
    residual_weights={'wrench':args.wrench_weight,'flight':args.flight_weight,
        'knee_guide':args.knee_guide_weight,'loading':args.loading_weight,
        'load_shape':args.load_shape_weight,'smoothness':args.smoothness_weight}
    posture_overrides={}
    if args.pelvis_drop_mm is not None:posture_overrides['maximum_mean_drop']=args.pelvis_drop_mm/1000.
    if args.passage_cap_degrees is not None:posture_overrides['passage_cap_degrees']=args.passage_cap_degrees
    if args.knee30_cap_degrees is not None:posture_overrides['knee_at_30pct_cap_degrees']=args.knee30_cap_degrees
    loading_overrides={}
    if args.loading_central_min is not None:loading_overrides['minimum_central_load']=args.loading_central_min
    if args.loading_velocity_tolerance is not None:loading_overrides['velocity_tolerance']=args.loading_velocity_tolerance
    formulation={'solver':args.solver,'barrier_weight':args.barrier_weight,
        'barrier_prefixes':list(barrier_prefixes),'residual_weights':residual_weights,
        'posture_overrides':posture_overrides,'loading_overrides':loading_overrides,
        'body_symmetry_disabled':args.no_body_symmetry,'hard_prefixes':list(hard_prefixes)}
    args.output=args.output.parent.resolve()/args.output.name
    if not (args.output.is_relative_to(ROOT/'.cache/authoring_candidates') or args.output.is_relative_to(Path('/tmp'))):
        raise ValueError('Numerical candidates must be written below .cache/authoring_candidates or /tmp')
    inputs=[args.seed.resolve(),Path(bpy.data.filepath).resolve()]
    if args.warm_start:inputs.append(args.warm_start.resolve())
    validate_candidate_output(args.output,inputs)
    input_digests={str(path):hashlib.sha256(path.read_bytes()).hexdigest() for path in inputs}
    source_files=('coupled_optimizer.py','coupled_body.py','motion_authoring.py','body_dynamics.py','periodic_support.py',
        'refine_support.py','joint_swing.py','swing_trajectory.py','build_character.py','coupled_solution.py','contact_wrench.py',
        'foot_geometry.py','swing_foot.py','support_posture.py','recovery_order.py','analyze_swing_polynomials.py','support_loading.py','body_symmetry.py')
    def source_hashes():return {n:hashlib.sha256((ROOT/'tools'/n).read_bytes()).hexdigest() for n in source_files}
    initial_sources=source_hashes();seed_digest=hashlib.sha256(args.seed.read_bytes()).hexdigest()
    blend_digest=hashlib.sha256(Path(bpy.data.filepath).read_bytes()).hexdigest()
    seeds=json.loads(args.seed.read_text());profile=seeds[args.clip].get('authoring_profile','baseline')
    configure_profile(profile)
    rig,body=bpy.data.objects['Humanoid'],bpy.data.objects['Humanoid_CC0']
    names=set(build.NAMES.values());rest={b.name:b.matrix_local.copy() for b in rig.data.bones if b.name in names}
    build.DESC={b.name:[c.name for c in b.children_recursive if c.name in rest] for b in rig.data.bones}
    author=Author(rest,body,build.solve_leg,build.aim,build.world_rotate,seed_solutions=seeds)
    cycle=CoupledCycle(author,args.clip,args.control_count,barrier_weight=args.barrier_weight,
        barrier_prefixes=barrier_prefixes,residual_weights=residual_weights,
        posture_overrides=posture_overrides,loading_overrides=loading_overrides,
        body_mirror_override=False if args.no_body_symmetry else None)
    initial=cycle.initial
    warm_source=None
    previous_objective_scale=None
    if args.warm_start:
        warm=json.loads(args.warm_start.read_text())
        if (warm.get('seed_sha256')!=seed_digest
                or warm.get('clip')!=args.clip or warm.get('controls')!=cycle.controls):
            raise ValueError('Warm-start parameter layout, seed, clip or control count differs')
        initial=warm_parameters(warm,len(cycle.initial))
        previous_objective_scale=warm.get('slsqp_objective_scale')
        if previous_objective_scale is not None:
            previous_objective_scale=slsqp_cost_scale(0.,previous_objective_scale)
        warm_source={'path':str(args.warm_start),'sha256':hashlib.sha256(args.warm_start.read_bytes()).hexdigest(),
            'prior_source_sha256':warm.get('source_sha256'),'current_objective_reevaluated':True,
            'prior_layout':warm.get('parameter_layout'),'migrated_initial_guess_only':warm.get('parameter_layout')!=LAYOUT}
    k=cycle.controls
    low=np.r_[np.tile([-1.,-1.5,-1.2],k),np.tile(np.radians([-12,-8,-14])/.1,k),np.tile(np.radians([-18,-25])/.1,k),
        np.full(k,-np.radians(5)/.1),np.tile(np.radians([-18,-30])/.1,cycle.guide_count),
        np.full(4,-np.radians(45)/.1),-2.]
    high=np.r_[np.tile([1.,1.5,1.2],k),np.tile(np.radians([12,8,14])/.1,k),np.tile(np.radians([18,25])/.1,k),
        np.full(k,np.radians(5)/.1),np.tile(np.radians([18,30])/.1,cycle.guide_count),
        np.full(4,np.radians(45)/.1),.5]
    if args.solver in ('slsqp','feasibility'):
        torso_bounds=np.tile(np.radians([4,4,8] if args.clip=='Walk' else [6,5,10])/.1,k)
        low[3*k:6*k]=-torso_bounds;high[3*k:6*k]=torso_bounds
        initial=np.clip(initial,10+low,10+high)
    space=None
    parameter_space={'version':'full_controls','full_dimensions':len(initial),'optimized_dimensions':len(initial)}
    if cycle.body_mirror:
        space=BodyMirrorSpace(cycle.controls,cycle.root0,cycle.torso0,len(cycle.initial))
        reduced_lo,reduced_hi=space.bounds(10+low,10+high)
        original=initial.copy()
        initial=np.clip(space.pack(initial),reduced_lo,reduced_hi)
        low,high=reduced_lo-10.,reduced_hi-10.
        parameter_space={'version':space.version,'full_dimensions':space.full_count,
            'optimized_dimensions':space.reduced_count,
            'initial_projection_max_parameter_delta':float(abs(space.expand(initial)-original).max())}
    def expand_parameters(x):return space.expand(x) if space is not None else np.asarray(x,dtype=float)
    def evaluate_parameters(x,**kwargs):return cycle.evaluate(expand_parameters(x),**kwargs)
    def residual_parameters(x):return cycle.residual(expand_parameters(x))
    cycle.refresh_support(evaluate_parameters(initial,need_hulls=True))
    before=cycle.metrics(evaluate_parameters(initial));print('COUPLED_BEFORE',json.dumps(before),flush=True)
    start=time.perf_counter()
    iterations=0
    feasibility_stopped=False
    objective_scale=1.
    common={'body_dynamics_model':{'version':MODEL_VERSION,'description':MASS_REFERENCE},'status':'optimizing','parameter_layout':LAYOUT,'source_sha256':initial_sources,'seed_sha256':seed_digest,
        'blend_sha256':blend_digest,'clip':args.clip,'controls':cycle.controls,'warm_start':warm_source,
        'thread_config':{n:os.environ.get(n) for n in ('OPENBLAS_NUM_THREADS','OMP_NUM_THREADS')},
        'acceptance_scope':'unvalidated numerical candidate; no working asset is replaced'}
    common['optimization_parameter_space']=parameter_space
    common.update(solver=args.solver,formulation=formulation,
        hard_constraints=args.hard_constraints if args.solver!='least_squares' else None,
        input_geometry=geometry_fingerprint(author),slsqp_objective_scale=previous_objective_scale,
        objective_scale_from_warm_start=previous_objective_scale,
        slsqp_scale_applied_to_current_solve=args.solver=='slsqp')
    if args.solver=='slsqp':
        # Record conditioning before the *first* optimizer call too. A stop
        # before the five-iteration checkpoint must be safe to resume.
        initial_residual=residual_parameters(initial)
        objective_scale=slsqp_cost_scale(float(.5*np.dot(initial_residual,initial_residual)),previous_objective_scale)
        common.update(slsqp_objective_scale=objective_scale,objective_scale_from_warm_start=previous_objective_scale)
    args.output.parent.mkdir(parents=True,exist_ok=True)
    global ACTIVE_OUTPUT,ACTIVE_INPUTS
    ACTIVE_OUTPUT=args.output
    ACTIVE_INPUTS=tuple(inputs)
    write_candidate(args.output,{**common,'parameters':expand_parameters(initial).tolist()},inputs)
    def progress(intermediate_result):
        nonlocal iterations,feasibility_stopped
        iterations+=1
        if iterations%5==0:
            elapsed=time.perf_counter()-start
            print('COUPLED_ITER',iterations,'nfev',intermediate_result.nfev,'cost',float(intermediate_result.cost),'seconds',elapsed,flush=True)
            write_candidate(args.output,{**common,'status':'optimizer_checkpoint','iterations':iterations,
                'cost':float(intermediate_result.cost),'elapsed_seconds':elapsed,'parameters':expand_parameters(intermediate_result.x).tolist()},inputs)
            if args.solver=='feasibility':
                margins=select_blocks(cycle.constraint_blocks(
                    evaluate_parameters(intermediate_result.x),args.hard_constraints),hard_prefixes)
                minimum=min(float(v.min()) for v in margins.values() if len(v))
                print('COUPLED_FEASIBILITY_MARGIN',minimum,flush=True)
                print('COUPLED_LIMITING_BLOCKS',json.dumps(sorted(
                    ((key,float(v.min())) for key,v in margins.items() if len(v)),key=lambda row:row[1])[:5]),flush=True)
                if minimum>=-1e-6:
                    feasibility_stopped=True
                    raise StopIteration
    if args.solver in ('least_squares','barrier'):
        fit=least_squares(residual_parameters,initial,bounds=(10+low,10+high),jac='2-point',diff_step=1e-5,
            max_nfev=args.max_nfev,ftol=1e-7,xtol=1e-8,gtol=1e-6,verbose=1,callback=progress)
    elif args.solver=='feasibility':
        # Establish an admissible trajectory before minimising dynamics. The
        # feasible set is unchanged by these dimensional residual scales.
        angle_blocks={'swing_knee_lower','swing_knee_upper','actual_air_knee','support_knee','terminal_rebound',
            'accepting_knee','foot_pitch_low','foot_pitch_high','toe_range_low','toe_range_high','knee_at_30pct',
            'actual_trunk_min','actual_trunk_max','actual_trunk_range','actual_trunk_3d_tilt'}
        def restore(x):
            state=evaluate_parameters(x)
            blocks=select_blocks(cycle.constraint_blocks(state,args.hard_constraints),hard_prefixes)
            values=[]
            for name,block in blocks.items():
                scales={'late_extension':np.radians(100.),'contact_wrench':.015,'flight_momentum':.025,
                    'friction':.01,'flight_force':.07,'foot_loading':.03,'positive_support':.1,'maximum_support':.1}
                posture_angle=((name.startswith('posture_') and name.endswith('_knee'))
                    or name.startswith(('recovery_','actual_trunk_')))
                scale=np.radians(5.) if name in angle_blocks or posture_angle else scales.get(name,1.)
                values.append(np.minimum(block/scale,0.).ravel())
            values.append((np.asarray(x)-initial)*.0001)
            cycle.calls+=1
            return np.concatenate(values)
        fit=least_squares(restore,initial,bounds=(10+low,10+high),jac='2-point',diff_step=1e-6,
            max_nfev=args.max_nfev,ftol=1e-8,xtol=1e-9,gtol=1e-7,verbose=1,callback=progress)
    else:
        # Raw initial costs can exceed 1e6. Passing that scale directly to
        # SLSQP can fail its first QP with "incompatible inequalities" at
        # that scale. Normalise before solving; no minimizer/limit changes.
        cache=OrderedDict()
        def values(x):
            key=np.asarray(x).tobytes()
            if key not in cache:
                state=evaluate_parameters(x);residual=cycle.residual_state(state)
                blocks=select_blocks(cycle.constraint_blocks(state,args.hard_constraints),hard_prefixes)
                cache[key]=(float(.5*np.dot(residual,residual)),np.concatenate([v.ravel() for v in blocks.values()]))
                if len(cache)>512:cache.popitem(last=False)
            return cache[key]
        def callback(x):
            value,constraints=values(x)
            progress(OptimizeResult(x=x,cost=value,nfev=cycle.calls))
            if iterations%5==0:print('COUPLED_HARD_MARGIN',float(constraints.min()),flush=True)
        fit=minimize(lambda x:values(x)[0]/objective_scale,initial,method='SLSQP',jac='2-point',
            bounds=list(zip(10+low,10+high)),constraints=[{'type':'ineq','fun':lambda x:values(x)[1]}],
            options={'maxiter':args.max_nfev,'ftol':1e-9,'finite_diff_rel_step':1e-5,'disp':True},callback=callback)
        fit.cost=float(fit.fun)*objective_scale
    final=evaluate_parameters(fit.x);after=cycle.metrics(final)
    all_blocks=cycle.constraint_blocks(final,args.hard_constraints)
    margins={name:float(values.min()) for name,values in all_blocks.items() if len(values)}
    selected_margins={name:float(values.min()) for name,values in
        select_blocks(all_blocks,hard_prefixes).items() if len(values)}
    if source_hashes()!=initial_sources or {str(path):hashlib.sha256(path.read_bytes()).hexdigest() for path in inputs}!=input_digests:
        raise RuntimeError('Numerical model, seed or Blender source changed during optimization; candidate rejected')
    result={**common,'status':'unvalidated_candidate','method':'simultaneous_full_body_contact_root_swing_pelvis_torso_arms',
        'clip':args.clip,'duration':cycle.duration,'duty':cycle.duty,'sample_count':cycle.count,'controls':cycle.controls,
        'contact_plan':{'phase_space':'unit_cycle','states':cycle.contact.tolist(),
            'definition':'same endpoint-exclusive contact set used by this whole-body solve'},
        'authoring_profile':profile,'authoring_settings':profile_settings(),
        'variables':['root_C2_controls','torso_C2_controls','pelvis_pitch_C2_controls','arm_C2_controls','swing_joint_keyposes',
            'swing_foot_pitch_keyposes','toe_release_time'],
        'contact_end_jets':'recomputed from current full-body controls on every residual evaluation; not a frozen outer-loop fit',
        'before':before,'after':after,
        'optimizer_success':bool(fit.success),'optimizer_message':str(fit.message),'nfev':int(fit.nfev),'calls':cycle.calls,
        'termination_reason':'feasibility_tolerance_met' if feasibility_stopped else str(fit.message),
        'constraint_minimum_margins':margins,
        'selected_constraint_minimum_margins':selected_margins,
        'constraints_satisfied':min(selected_margins.values())>=-1e-6,
        # Geometry restoration/fresh evaluation keeps the conditioning lineage
        # for a later SLSQP resume. Its own residual/cost remains unscaled.
        'slsqp_objective_scale':objective_scale if args.solver=='slsqp' else previous_objective_scale,
        'elapsed_seconds':time.perf_counter()-start,'cost':float(fit.cost),'parameters':expand_parameters(fit.x).tolist(),
        'root_controls':final['root_controls'].tolist(),'torso_controls':final['torso_controls'].tolist(),
        'arm_controls':final['arm_controls'].tolist(),'pelvis_pitch_controls':final['pelvis_pitch_controls'].tolist(),
        'swing_guides_radians':final['guide'].tolist(),'root':final['root'].tolist(),'torso':final['torso'].tolist(),
        'swing_foot_pitches_radians':final['foot_pitches'].tolist(),'toe_release_fraction':float(final['toe_release']),
        'swing_foot_curves':{key:{'x':curve.x.tolist(),'c':curve.c.tolist()} for key,curve in zip(('pitch','toe'),final['foot_curves'])},
        'normal_sharing':final['normal_sharing'].tolist(),
        'swing_coordinates':{side:{'x':curve.x.tolist(),'c':curve.c.tolist()} for side,curve in final['curves'].items()},
        'measured_motion_used_for_generation':False,
        'limitations':['Normalised approximate segment mechanics, not muscle simulation or measured forces.',
            'Support hulls frozen within this local solve; final evaluated skin/hull and runtime verification required.',
            'Numerical termination and these internal metrics do not establish naturalness.']}
    args.output.parent.mkdir(parents=True,exist_ok=True);write_candidate(args.output,result,inputs)
    print('COUPLED_AFTER',json.dumps(after),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException as error:
        import traceback
        traceback.print_exc()
        if ACTIVE_OUTPUT is not None:
            try:
                state=json.loads(ACTIVE_OUTPUT.read_text());state.update(status='failed',error=str(error))
                write_candidate(ACTIVE_OUTPUT,state,ACTIVE_INPUTS)
            except Exception as recording_error:print('Could not record failed optimization:',recording_error,file=sys.stderr)
        sys.stdout.flush();sys.stderr.flush();os._exit(1)
    sys.stdout.flush();os._exit(0)
