"""Relaxed locomotion in metres (-Y forward, Z up).

Continuous sole rocker geometry and C2 trajectory joins are shared with runtime
support metadata. References and artistic choices: docs/gait_reference.ja.md.
"""
import math
import hashlib
import json
from pathlib import Path
from mathutils import Vector, Quaternion
import numpy as np
from foot_geometry import SOLE_SOFTNESS, SOLE_CLEARANCE

TAU = math.tau
SIDES = [("Left", 1, 0), ("Right", -1, .5)]
DURATIONS = {"Walk": 1., "Jog": 44/60}
SPEEDS = {"Walk": 1.4, "Jog": 2.8}
DUTIES = {"Walk": .58, "Jog": .38}
SWING_HEIGHTS = {"Walk": .20, "Jog": .30}
SWING_APICES = {"Walk": .44, "Jog": .42}
REAR_TIME = .10
REAR_CURVATURE = 1.0
REAR_DISTANCE = .35
FOOT_FRONT_FACTORS = {"Walk": .36, "Jog": .34}
PUSH_ANGLES = {"Walk": 40., "Jog": 40.}
PUSH_PHASE_WIDTHS = {"Walk": .23, "Jog": .18}
# Match the exit slope to the interval's mean rotation. The former >2.4×
# mean slope nearly cancelled the first half of the quintic heel rise.
PUSH_RATES = {name:PUSH_ANGLES[name]/PUSH_PHASE_WIDTHS[name] for name in PUSH_ANGLES}
LANDING_ANGLES = {"Walk": -16., "Jog": 8.}
LANDING_RATES = {"Walk": 180., "Jog": -180.}
LANDING_SETTLE = {"Walk": .10, "Jog": .065}
# The final roll segment must not be much shorter than the others: at .97
# its quintic fifth derivative (per cycle phase) is ~10^3x the neighbouring
# segments, so the C2 touchdown join is unresolvable by one-sided stencils
# (float32 quaternion noise floors before truncation decays) and the baked
# foot-roll rate snaps in the last frames. .90 keeps the same key angles and
# endpoint rates with a segment length comparable to the .80 key spacing.
SWING_ROLL_KNOTS = (0.,.12,.45,.80,.90,1.)
SWING_GUIDES = {
    # Independent authored joint poses: (swing fraction, thigh, knee flexion).
    "Walk": [(0.24,-4,57),(.48,25,63),(.73,35,35),(.90,27,12)],
    "Jog": [(.12,-12,28),(.27,-3,55),(.48,18,90),(.68,37,74),(.84,36,36)],
}
STANCE_KNEE_GUIDES = {
    'Walk': [(0,8),(.08,16),(.24,7),(.39,8),(.50,15),(.58,25)],
    'Jog': [(0,21),(.14,41),(.24,35),(.30,26),(.38,26)],
}
ACTIVE_PROFILE='baseline'
BILATERAL_GUIDE_WEIGHT=1e8
COHERENT_PROFILES=('coherent_recovery','loaded_recovery','balanced_recovery')
ROCKER_PROFILES=('rocker_recovery',*COHERENT_PROFILES)
RECOVERY_PROFILES=('recovery_jog',*ROCKER_PROFILES)
CENTROIDAL_PROFILES=('centroidal_jog',*RECOVERY_PROFILES)


def configure_profile(name):
    """Select one process-wide, explicitly recorded authoring experiment.

    Each Blender generation uses a fresh process. Restoring baseline first
    prevents a second selection from inheriting the previous experiment.
    Neither profile changes the Godot runtime or its public input interface.
    """
    if name not in ('baseline','support_events','support_events_42',*CENTROIDAL_PROFILES):raise ValueError('Unknown authoring profile: '+name)
    global ACTIVE_PROFILE,BILATERAL_GUIDE_WEIGHT
    ACTIVE_PROFILE=name
    DURATIONS.update(Walk=1.,Jog=44/60)
    DUTIES.update(Walk=.58,Jog=.38)
    PUSH_RATES.update({clip:PUSH_ANGLES[clip]/PUSH_PHASE_WIDTHS[clip] for clip in PUSH_ANGLES})
    FOOT_FRONT_FACTORS.update(Walk=.36,Jog=.34)
    SWING_GUIDES.update(Walk=[(.24,-4,57),(.48,25,63),(.73,35,35),(.90,27,12)],
        Jog=[(.12,-12,28),(.27,-3,55),(.48,18,90),(.68,37,74),(.84,36,36)])
    BILATERAL_GUIDE_WEIGHT=1e8
    STANCE_KNEE_GUIDES.update(Walk=[(0,8),(.08,16),(.24,7),(.39,8),(.50,15),(.58,25)],
                             Jog=[(0,21),(.14,41),(.24,35),(.30,26),(.38,26)])
    if name in ('support_events','support_events_42'):
        # Coordinate support duration and accepting-knee guides. All values
        # are authored settings, not measured trajectories.
        DUTIES['Jog']=.35
        # A constant fore/aft offset only recentres both feet and the solved
        # body. It cannot fix relative touchdown geometry, so keep that origin.
        BILATERAL_GUIDE_WEIGHT=1e4
        STANCE_KNEE_GUIDES.update(Walk=[(0,14),(.08,18),(.24,8),(.39,10),(.50,18),(.58,25)],
                                 Jog=[(0,27),(.12,40),(.22,34),(.29,24),(.35,24)])
        if name=='support_events_42':
            # 42-frame jog cycle with lower accepting-knee guides. The
            # posture/loading limits in profile_settings() are authored
            # production limits for the coupled solve, with margin inside
            # the independent validator limits; they do not change the
            # seed trajectory itself.
            DURATIONS['Jog']=42/60
            STANCE_KNEE_GUIDES['Jog']=[(0,22),(.12,32),(.22,26),(.29,19),(.35,21)]
    elif name in CENTROIDAL_PROFILES:
        # Isolated authoring candidate: shorten the support travel before
        # fitting a contact-conditioned COM trajectory. Baseline is unchanged.
        DURATIONS['Jog']=40/60
        DUTIES['Jog']=.35
        if name in RECOVERY_PROFILES:
            DURATIONS['Jog']=42/60
            SWING_GUIDES['Jog']=[(.12,-12,50),(.27,0,78),(.48,25,95),(.68,37,70),(.84,32,35)]
        if name in ROCKER_PROFILES:
            PUSH_RATES.update(Walk=450.,Jog=550.)
    if name in COHERENT_PROFILES:
        SWING_GUIDES['Jog']=[(.12,-18,28),(.27,0,55),(.48,25,95),(.68,37,70),(.84,32,35)]
    return profile_settings()


def profile_settings():
    settings={'name':ACTIVE_PROFILE,'durations':DURATIONS.copy(),'speeds':SPEEDS.copy(),
            'duties':DUTIES.copy(),'front_factors':FOOT_FRONT_FACTORS.copy(),
            'bilateral_guide_weight':BILATERAL_GUIDE_WEIGHT,
            'stance_knee_guides':{k:list(v) for k,v in STANCE_KNEE_GUIDES.items()},
            'push_angles':PUSH_ANGLES.copy(),'push_rates':PUSH_RATES.copy(),
            'push_phase_widths':PUSH_PHASE_WIDTHS.copy(),
            'landing_angles':LANDING_ANGLES.copy(),'landing_rates':LANDING_RATES.copy(),
            'landing_settle':LANDING_SETTLE.copy(),'swing_roll_knots':list(SWING_ROLL_KNOTS),
            'swing_guides':{k:list(v) for k,v in SWING_GUIDES.items()}}
    if ACTIVE_PROFILE=='support_events_42':
        settings['support_posture']={
            'Walk':{'passage_cap_degrees':17.,'remote_cap_degrees':40.,
                    'distance_width':.08,'maximum_mean_drop':.035,
                    'hip_passage_cap_degrees':20.},
            'Jog':{'passage_cap_degrees':35.,'remote_cap_degrees':45.,
                   'distance_width':.08,'maximum_mean_drop':.035,
                   'hip_passage_cap_degrees':40.,
                   'knee_at_30pct_cap_degrees':34.}}
        settings['support_loading']={'Jog':{'velocity_tolerance':.03,
            'minimum_central_load':.75,'minimum_compression':.005}}
        # Whole-body guards for the coupled solve: without them the
        # mechanics residual trades trunk inclination and swing recovery
        # away (measured spans >11 degrees, recovery knee ~62 degrees).
        # Values match the balanced_recovery authored limits, inside the
        # independent validator limits.
        settings['swing_recovery']={'Jog':{'minimum_middle_knee_degrees':85.,
            'middle_fraction':.5,'early_fraction_end':.4,
            'minimum_middle_lead_degrees':5.,'late_extension_start':.58}}
        smoothness={'root_acceleration_weight':.2,'root_jerk_weight':.5,
            'torso_acceleration_weight':.25,'arm_acceleration_weight':.2,
            'guide_weight':.3,'knee_acceleration_weight':.25}
        settings['trajectory_smoothness']={'Walk':dict(smoothness),'Jog':dict(smoothness)}
        settings['actual_trunk_pose']={'Walk':{'minimum_degrees':-1.,'maximum_degrees':5.,
            'maximum_range_degrees':4.,'maximum_3d_tilt_degrees':6.},
            'Jog':{'minimum_degrees':0.,'maximum_degrees':7.,
            'maximum_range_degrees':4.5,'maximum_3d_tilt_degrees':9.}}
        settings['body_symmetry']={'Walk':True,'Jog':True}
        settings['contact_sharing']={'Walk':'phase_weighted'}
        settings['load_shape']={'Walk':{'weight':.5,'scale_BW':.2},
                                'Jog':{'weight':1.,'scale_BW':.2}}
    if ACTIVE_PROFILE in CENTROIDAL_PROFILES:
        settings['support_posture']={'Jog':{'passage_cap_degrees':35.,'remote_cap_degrees':45.,
            'distance_width':.08,'maximum_mean_drop':.035}}
    if ACTIVE_PROFILE in RECOVERY_PROFILES:
        # Head passage precedes hip passage. Permit load compression later
        # without restoring the deep knee under the head that was rejected.
        settings['support_posture']['Jog']['hip_passage_cap_degrees']=40.
        settings['swing_recovery']={'Jog':{'minimum_middle_knee_degrees':85.,'middle_fraction':.5,
            'early_fraction_end':.4,'minimum_middle_lead_degrees':5.,'late_extension_start':.58}}
        settings['departure_recovery']={'Jog':{'maximum_extension_degrees_per_second':100.,
            'maximum_early_loss_degrees':2.5,'early_cycle_fraction':.03}}
        settings['trajectory_smoothness']={'Jog':{'root_acceleration_weight':.2,'root_jerk_weight':.5,
            'torso_acceleration_weight':.25,'arm_acceleration_weight':.2,'guide_weight':.3,'knee_acceleration_weight':.25}}
    if ACTIVE_PROFILE in ROCKER_PROFILES:
        settings['push_rocker']={'shape':'two_stage_C2','middle_fraction':.5,
            'middle_angle_fraction':.34375,'middle_rate_factor':.9}
        settings['departure_recovery']['Walk']=dict(settings['departure_recovery']['Jog'])
    if ACTIVE_PROFILE in COHERENT_PROFILES:
        settings['swing_interpolation']={'Jog':'minimum_jerk_C4'}
        settings['recovery_rates']={'Jog':{'maximum_speed_degrees_per_second':750.,
            'maximum_acceleration_degrees_per_second_squared':20000.,'early_interval_seconds':.08,
            'maximum_early_speed_degrees_per_second':650.,'maximum_early_acceleration_degrees_per_second_squared':16000.}}
    if ACTIVE_PROFILE in ('loaded_recovery','balanced_recovery'):
        settings['support_loading']={'Jog':{'velocity_tolerance':.03,
            'minimum_central_load':.8,'minimum_compression':.005}}
    if ACTIVE_PROFILE=='balanced_recovery':
        settings['export_solver_contact_plan']=True
        settings['body_symmetry']={'Walk':True,'Jog':True}
        settings['contact_sharing']={'Walk':'phase_weighted'}
        settings['actual_trunk_pose']={'Walk':{'minimum_degrees':-1.,'maximum_degrees':5.,
            'maximum_range_degrees':4.,'maximum_3d_tilt_degrees':6.},
            'Jog':{'minimum_degrees':0.,'maximum_degrees':7.,
            'maximum_range_degrees':4.5,'maximum_3d_tilt_degrees':9.}}
        settings['load_shape']={'Walk':{'weight':.5,'scale_BW':.2},'Jog':{'weight':1.,'scale_BW':.2}}
    return settings


def smooth(t):
    t = max(0., min(1., t))
    return t*t*t*(10+t*(-15+6*t))


def quintic(t, p0, p1, v0=0., v1=0., a0=0., a1=0.):
    """Hermite segment; derivatives are with respect to segment parameter."""
    t = max(0., min(1., t))
    c0, c1, c2 = p0, v0, a0*.5
    d, v, a = p1-c0-c1-c2, v1-c1-2*c2, a1-2*c2
    c3, c4, c5 = 10*d-4*v+.5*a, -15*d+7*v-a, 6*d-3*v+.5*a
    return c0+t*(c1+t*(c2+t*(c3+t*(c4+t*c5))))


def push_rotation(name, fraction):
    """Heel rise and terminal ankle lift share a C2 curve, not one slope.

    A single endpoint slope cannot control both the early heel-rise timing
    and the ankle's departure velocity. The isolated two-stage profile keeps
    the early rise while permitting a faster, nonslipping terminal rocker.
    """
    angle=math.radians(PUSH_ANGLES[name]);width=PUSH_PHASE_WIDTHS[name]
    rate=math.radians(PUSH_RATES[name])
    if ACTIVE_PROFILE not in ROCKER_PROFILES:
        return quintic(fraction,0.,angle,v1=rate*width)
    middle=angle*.34375;middle_rate=angle/width*.9
    if fraction<=.5:
        return quintic(fraction*2.,0.,middle,v1=middle_rate*width*.5)
    return quintic((fraction-.5)*2.,middle,angle,v0=middle_rate*width*.5,v1=rate*width*.5)



class SoleRocker:
    """Skin-weighted flexible sole; support follows the articulated toe joint.

    Coordinates are rest-skeleton axes relative to the ankle. The smooth lower
    envelope stays below actual skin; its convex weights also identify a material
    point that runtime can transport when the toe bends.
    """
    def __init__(self, vertices, toe_weights, toe_pivot):
        self.vertices = np.asarray([list(v) for v in vertices], dtype=float)
        self.toe_weights = np.asarray(toe_weights, dtype=float)
        self.toe_pivot = np.asarray(list(toe_pivot), dtype=float)

    def contact(self, angle, bend=0.):
        c, s = math.cos(bend), math.sin(bend)
        dy = self.vertices[:, 1]-self.toe_pivot[1]
        dz = self.vertices[:, 2]-self.toe_pivot[2]
        deformed = self.vertices.copy()
        deformed[:, 1] += self.toe_weights*((c-1)*dy+s*dz)
        deformed[:, 2] += self.toe_weights*(-s*dy+(c-1)*dz)
        sa, ca = math.sin(angle), math.cos(angle)
        heights = sa*deformed[:, 1]+ca*deformed[:, 2]
        lo = float(heights.min()); softness = SOLE_SOFTNESS
        weights = np.exp(-(heights-lo)/softness)
        total = float(weights.sum()); weights /= total
        height = -lo+softness*math.log(total)+SOLE_CLEARANCE
        point = (deformed*weights[:, None]).sum(axis=0)
        # Below-skin offset is virtual, separate from the material correspondence.
        point[2] += (-height-(sa*point[1]+ca*point[2]))/ca
        material_dy = self.toe_weights*(-s*dy+c*dz)
        material_dz = self.toe_weights*(-c*dy-s*dz)
        material_velocity = float((weights*(ca*material_dy-sa*material_dz)).sum())
        return height, point, material_velocity, weights


def foot_roll_angles(name,t):
    """Foot roll/toe-bend angles (radians) at foot-local cycle phase t.

    Every piecewise join is C2 by construction (matched value, rate and
    zero acceleration); segment lengths keep higher derivatives resolvable.
    """
    jog=name=="Jog"; duty=DUTIES[name]
    touchdown=math.radians(LANDING_ANGLES[name])
    landing_rate=math.radians(LANDING_RATES[name])
    push=math.radians(PUSH_ANGLES[name])
    push_rate=math.radians(PUSH_RATES[name])
    leave=duty-PUSH_PHASE_WIDTHS[name]
    settle=LANDING_SETTLE[name]
    if t<=duty:
        loading=quintic(t/settle,touchdown,0.,v0=landing_rate*settle)
        extension=0.
        if t>leave:
            extension=(push_rotation(name,(t-leave)/(duty-leave)) if ACTIVE_PROFILE in ROCKER_PROFILES
                else quintic((t-leave)/(duty-leave),0,push,v1=push_rate*(duty-leave)))
        return loading+extension, .85*extension
    u=(t-duty)/(1-duty)
    # Prepare landing close to the end of swing. Applying its accepting
    # angular velocity across the entire last half of swing causes a huge
    # plantar-flexion overshoot, which raises the clearance bound and
    # folds the knee long before contact.
    angles=[push,math.radians(60 if jog else 55),0.,0.,math.radians(12 if jog else -22),touchdown]
    rates=[push_rate*(1-duty),0.,0.,0.,0.,landing_rate*(1-duty)]
    for i,(start,end) in enumerate(zip(SWING_ROLL_KNOTS[:-1],SWING_ROLL_KNOTS[1:])):
        if u<=end or i==len(SWING_ROLL_KNOTS)-2:
            span=end-start
            roll=quintic((u-start)/span,angles[i],angles[i+1],v0=rates[i]*span,v1=rates[i+1]*span)
            break
    # The toe joint releases after leaving the floor rather than remaining
    # world-horizontal throughout swing and landing.
    bend=quintic(u/.35,.85*push,0,v0=.85*push_rate*(1-duty)*.35) if u<.35 else 0.
    return roll,bend


def minimum_acceleration_swing(times,values,endpoint_jets):
    """Quintic swing through guide values with fixed contact C2 jets.

    Interior knot velocities/accelerations are the free variables of the
    variational problem min integral |x(u)|^2 du (second derivative), instead
    of derivatives borrowed from a cubic spline through the same keys. The
    cubic-derivative quintic is C2 but its acceleration overshoots between
    keys; the minimiser keeps the authored guide positions and both endpoint
    jets exact, joins C2 (in fact jerk-continuous), and cannot have larger
    integrated squared acceleration than any other such quintic. It does not
    move the guides: if the keys demand a fast reversal, that remains visible.
    """
    from scipy.interpolate import BPoly
    times=np.asarray(times,dtype=float);values=np.asarray(values,dtype=float)
    jets=np.asarray(endpoint_jets,dtype=float)
    if (times.ndim!=1 or len(times)<3 or np.any(np.diff(times)<=0)
            or values.ndim!=2 or values.shape[0]!=len(times)
            or jets.shape!=(2,3,values.shape[1])
            or not np.isfinite(times).all() or not np.isfinite(values).all()
            or not np.isfinite(jets).all()
            or not np.allclose(jets[:,0],values[[0,-1]],rtol=0.,atol=1e-12)):
        raise ValueError("Invalid swing guide values or contact jets")
    # Quintic Hermite basis on s in [0,1] for [x0,h*v0,h^2*a0,x1,h*v1,h^2*a1].
    basis=[np.array([1,0,0,-10,15,-6.]),np.array([0,1,0,-6,8,-3.]),
           np.array([0,0,.5,-1.5,1.5,-.5]),np.array([0,0,0,10,-15,6.]),
           np.array([0,0,0,-4,7,-3.]),np.array([0,0,0,.5,-1,.5])]
    nodes,weights=np.polynomial.legendre.leggauss(4)
    nodes,weights=(nodes+1)/2,weights/2
    count=len(times);unknowns=2*(count-2)
    hessian=np.zeros((unknowns,unknowns));rhs=np.zeros((unknowns,values.shape[1]))
    def slot(knot,kind):  # kind 1=velocity, 2=acceleration; interior only
        return 2*(knot-1)+(kind-1)
    for i in range(count-1):
        h=times[i+1]-times[i];scale=np.array([1,h,h*h,1,h,h*h])
        gram=np.zeros((6,6))
        for node,weight in zip(nodes,weights):
            second=np.array([sum(c[k]*k*(k-1)*node**(k-2) for k in range(2,6))
                             for c in basis])*scale/h**2
            gram+=weight*h*np.outer(second,second)
        columns=[(i,0),(i,1),(i,2),(i+1,0),(i+1,1),(i+1,2)]
        for a,(knot_a,kind_a) in enumerate(columns):
            if kind_a==0 or knot_a in (0,count-1):continue
            for b,(knot_b,kind_b) in enumerate(columns):
                if kind_b and knot_b not in (0,count-1):
                    hessian[slot(knot_a,kind_a),slot(knot_b,kind_b)]+=gram[a,b]
                elif kind_b==0:
                    rhs[slot(knot_a,kind_a)]-=gram[a,b]*values[knot_b]
                else:
                    rhs[slot(knot_a,kind_a)]-=gram[a,b]*jets[0 if knot_b==0 else 1,kind_b]
    solution=np.linalg.solve(hessian,rhs)
    derivatives=[[values[i],
                  jets[0,1] if i==0 else jets[1,1] if i==count-1 else solution[slot(i,1)],
                  jets[0,2] if i==0 else jets[1,2] if i==count-1 else solution[slot(i,2)]]
                 for i in range(count)]
    return BPoly.from_derivatives(times,derivatives)


class Author:
    def __init__(self, rest, body, solve_leg, aim, rotate, *, seed_solutions=None, swing_space='cartesian',contact_rate_constraints=False):
        self.rest,self.solve_leg,self.aim,self.rotate=rest,solve_leg,aim,rotate
        self.body=body
        self.load_difference_curves={}
        if swing_space not in ('cartesian','joint'):raise ValueError('Unknown swing coordinate space')
        self.swing_space=swing_space
        self.contact_rate_constraints=bool(contact_rate_constraints)
        self.seed_solutions=seed_solutions
        if seed_solutions is not None and any(v.get('authoring_profile','baseline')!=ACTIVE_PROFILE for v in seed_solutions.values()):
            raise ValueError('Seed profile differs from current authoring profile; configure the recorded profile first')
        if seed_solutions is not None and any('authoring_settings' in v and
                json.dumps(v['authoring_settings'],sort_keys=True)!=json.dumps(profile_settings(),sort_keys=True)
                for v in seed_solutions.values()):
            raise ValueError('Seed profile parameters changed; a matching profile name is insufficient')
        self.mesh_fingerprint=hashlib.sha256(str([(list(v.co),[(g.group,g.weight) for g in v.groups]) for v in body.data.vertices]).encode()).digest()
        self.parents={bone.name:bone.parent.name for bone in body.parent.data.bones if bone.name in rest and bone.parent}
        self.hierarchy=sorted(rest,key=lambda name:len(body.parent.data.bones[name].parent_recursive))
        self.feet={s:rest[s+"Foot"].to_quaternion() for s,_,_ in SIDES}
        group_names={group.index:group.name for group in body.vertex_groups}
        self.sole_indices={s:[v.index for v in body.data.vertices if v.co.z<.13 and v.co.x*sign>0] for s,sign,_ in SIDES}
        self.soles={s:[body.data.vertices[i].co.copy()-rest[s+"Foot"].translation for i in self.sole_indices[s]] for s,_,_ in SIDES}
        self.sole_bindings={s:[[(group_names[g.group],g.weight) for g in body.data.vertices[i].groups if g.weight>0 and group_names[g.group] in rest] for i in self.sole_indices[s]] for s,_,_ in SIDES}
        self.sole_rest={s:[body.data.vertices[i].co.copy() for i in self.sole_indices[s]] for s,_,_ in SIDES}
        self.rockers={s:SoleRocker(self.soles[s], [sum(w for n,w in bindings if n==s+"Toes") for bindings in self.sole_bindings[s]], rest[s+"Toes"].translation-rest[s+"Foot"].translation) for s,_,_ in SIDES}
        self.skin_bindings={}
        for side,_,_ in SIDES:
            entries={}
            for i,(point,influences) in enumerate(zip(self.sole_rest[side],self.sole_bindings[side])):
                for bone,weight in influences:
                    local=rest[bone].inverted()@point
                    entries.setdefault(bone,[]).append((i,local,weight))
            self.skin_bindings[side]={bone:(np.array([i for i,_,_ in rows]), np.array([list(point*weight) for _,point,weight in rows]), np.array([weight for _,_,weight in rows])) for bone,rows in entries.items()}
        self.travel_profiles={}
        self.height_endpoints={}
        self._build_travel_profiles()
        self.points={}
        for s,_,_ in SIDES:
            points=self.soles[s]
            lo,hi=min(v.y for v in points),max(v.y for v in points)
            positions={"heel":hi-.015,"sole":lo+(hi-lo)*.55,"ball":lo+.065,"toes":lo+.018}
            self.points[s]={r:min(points,key=lambda v:abs(v.y-y)+2*max(0,v.z+.07)).copy() for r,y in positions.items()}
        self.idle=self._neutral()
        self.root_curves={}
        self.swing_curves={}
        self.swing_reports={}
        self.constrained_swings=set()
        self.solutions={}
        self.arm_parameters={name:np.array([1.,0.]) for name in DURATIONS}
        self.torso_curves={}
        self._solve_profiles()

    def _neutral(self):
        p={n:m.copy() for n,m in self.rest.items()}
        for s,sign,_ in SIDES:
            upper,lower,hand=[s+n for n in ["UpperArm","LowerArm","Hand"]]
            l1=(p[lower].translation-p[upper].translation).length
            l2=(p[hand].translation-p[lower].translation).length
            self.aim(p,upper,lower,p[upper].translation+Vector((sign*.065,0,-1)).normalized()*l1)
            self.aim(p,lower,hand,p[lower].translation+Vector((sign*.035,-.08,-1)).normalized()*l2)
            ankle=p[s+"Foot"].translation.copy()
            ankle.x,ankle.y=sign*.078,0
            ankle.z=-min(v.z for v in self.soles[s])+.003
            self.solve_leg(p,s,ankle,self.feet[s])
        self.relax_hands(p)
        return p

    def standing(self,phase=0):
        return {n:m.copy() for n,m in self.idle.items()}

    def foot_angles(self,name,t):
        return foot_roll_angles(name,t)

    def _travel_rate(self,name,side,t):
        eps=1e-5
        # Stance endpoints use the exact polynomial continuation through toe-off.
        a,b=self.foot_angles(name,t)
        ap,bp=self.foot_angles(name,(t+eps)%1)
        am,bm=self.foot_angles(name,(t-eps)%1)
        da,db=(ap-am)/(2*eps),(bp-bm)/(2*eps)
        height,_,material_velocity,_=self.rockers[side].contact(a,b)
        return -height*da-material_velocity*db

    def _build_travel_profiles(self):
        # Integrate the no-slip velocity of the *same skin material*, including
        # toe deformation. A changing pressure centre is not a fixed skin point.
        count=1024
        for name in DURATIONS:
            step=DUTIES[name]/count
            for side,_,_ in SIDES:
                values=[0.]
                rates=[self._travel_rate(name,side,i*step) for i in range(count+1)]
                for i in range(count):
                    mid=self._travel_rate(name,side,(i+.5)*step)
                    values.append(values[-1]+step*(rates[i]+4*mid+rates[i+1])/6)
                accelerations=[(rates[min(count,i+1)]-rates[max(0,i-1)])/((min(count,i+1)-max(0,i-1))*step) for i in range(count+1)]
                self.travel_profiles[name,side]=(step,values,rates,accelerations)
                def ground_height(t):
                    a,b=self.foot_angles(name,t)
                    return self.rockers[side].contact(a,b)[0]
                t=DUTIES[name]; eps=1e-4
                h=ground_height(t)
                velocity=(ground_height(t+eps)-ground_height(t-eps))/(2*eps)
                acceleration=(ground_height(t+eps)-2*h+ground_height(t-eps))/eps**2
                self.height_endpoints[name,side]=(h,velocity,acceleration,ground_height(0))

    def travel(self,name,side,t):
        step,values,rates,accelerations=self.travel_profiles[name,side]
        t=max(0.,min(DUTIES[name],t)); x=t/step
        i=min(len(values)-2,int(x))
        return quintic(x-i,values[i],values[i+1],rates[i]*step,rates[i+1]*step,accelerations[i]*step*step,accelerations[i+1]*step*step)

    def stance_geometry(self,name,side,t):
        stride=DURATIONS[name]*SPEEDS[name]
        front=-FOOT_FRONT_FACTORS[name]*stride*DUTIES[name]
        angle,bend=self.foot_angles(name,t)
        height,pivot,_,_=self.rockers[side].contact(angle,bend)
        return np.array((0.,front+stride*t+self.travel(name,side,t),height)),angle,pivot

    def stance_foot(self,name,side,t):
        target,angle,pivot=self.stance_geometry(name,side,t)
        return Vector(target),Quaternion(Vector((1,0,0)),angle),pivot

    def body_phase_data(self,name,phases):
        from periodic_support import support_loads,periodic_curve
        phases=np.asarray(phases,dtype=float)%1
        if name not in self.load_difference_curves:
            loads=support_loads(name,np.arange(128)/128,DUTIES[name])
            self.load_difference_curves[name]=periodic_curve((loads[:,0]-loads[:,1])/max(1.,float(loads.max())))
        yaw=self.body_tracks[name,'yaw'](phases)
        roll=math.radians(1. if name=='Jog' else 1.6)*self.load_difference_curves[name](phases)
        chest_yaw=-.8*self.body_tracks[name,'yaw']((phases-.025)%1)
        if profile_settings().get('body_symmetry',{}).get(name,False):
            other=(phases+.5)%1
            yaw=.5*(yaw-self.body_tracks[name,'yaw'](other))
            other_roll=math.radians(1. if name=='Jog' else 1.6)*self.load_difference_curves[name](other)
            roll=.5*(roll-other_roll)
            other_chest=-.8*self.body_tracks[name,'yaw']((other-.025)%1)
            chest_yaw=.5*(chest_yaw-other_chest)
        return yaw,roll,chest_yaw

    def body_base(self,name,phase):
        jog=name=="Jog"
        p={n:m.copy() for n,m in self.rest.items()}
        # Authored event poses, shared by the entire body. No independent bob.
        yaw,roll,chest_yaw=[float(v) for v in self.body_phase_data(name,phase%1)]
        self.rotate(p,"Hips",Quaternion(Vector((1,0,0)),math.radians(3.0 if jog else .6)))
        self.rotate(p,"Hips",Quaternion(Vector((0,1,0)),roll))
        self.rotate(p,"Hips",Quaternion(Vector((0,0,1)),yaw))
        for bone,share in [("Spine",.45),("Chest",.35),("UpperChest",.20)]:
            self.rotate(p,bone,Quaternion(Vector((0,0,1)),chest_yaw*share))
            self.rotate(p,bone,Quaternion(Vector((0,1,0)),-roll*.65*share))
            if name in self.torso_curves:
                compensation=self.torso_curves[name](phase%1)
                for axis,angle in zip(((1,0,0),(0,1,0),(0,0,1)),compensation):
                    self.rotate(p,bone,Quaternion(Vector(axis),float(angle)*share))
        self.rotate(p,"Neck",Quaternion(Vector((0,0,1)),-.35*(yaw+chest_yaw)))
        desired=Vector(self.root_curves[name](phase%1))
        shift=desired-p["Hips"].translation
        for n in p:
            if n!="Root":p[n].translation+=shift
        return p

    def stance_angles(self,name,side,t):
        offset=0. if side=="Left" else .5
        p=self.body_base(name,(t-offset)%1)
        foot,q,_=self.stance_foot(name,side,t)
        foot.x=.02 if side=="Left" else -.02
        if name=="Walk":foot.x*=2.5
        self.solve_leg(p,side,foot,q@self.feet[side])
        h,k,a=[p[side+n].translation for n in ("UpperLeg","LowerLeg","Foot")]
        thigh=k-h;shin=a-k;ray=a-h
        return np.array([math.atan2(-ray.y,-ray.z),thigh.angle(shin)])

    def prepare_swing(self,name,constrained=False,*,space=None):
        from periodic_support import CubicSpline
        from scipy.interpolate import BPoly
        space=self.swing_space if space is None else space
        duty=DUTIES[name];width=1-duty
        for side,sign,offset in SIDES:
            def stance_point(t):
                angle,bend=self.foot_angles(name,t)
                height=self.rockers[side].contact(angle,bend)[0]
                stride=DURATIONS[name]*SPEEDS[name]
                y=-FOOT_FRONT_FACTORS[name]*stride*duty+stride*t+self.travel(name,side,t)
                return np.array([sign*(.02 if name=='Jog' else .05),y,height])
            start,end=stance_point(duty),stance_point(0.)
            offsets=np.arange(6)*.00025
            fit0=np.polynomial.polynomial.polyfit(-offsets,np.array([stance_point(duty-x) for x in offsets]),4)
            fit1=np.polynomial.polynomial.polyfit(offsets,np.array([stance_point(x) for x in offsets]),4)
            v0=fit0[1]*width;v1=fit1[1]*width
            a0=2*fit0[2]*width**2;a1=2*fit1[2]*width**2
            times=np.array([0.]+[row[0] for row in SWING_GUIDES[name]]+[1.])
            keys=[row[1:] for row in SWING_GUIDES[name]]
            values=[start]
            for u,(thigh,knee) in zip(times[1:-1],keys):
                phase=(duty+u*width-offset)%1
                p=self.body_base(name,phase)
                h,k,a=[np.asarray(p[side+n].translation,dtype=float) for n in ('UpperLeg','LowerLeg','Foot')]
                l1=np.linalg.norm(k-h);l2=np.linalg.norm(a-k)
                theta,bend=np.radians([thigh,knee])
                position=h+np.array([0,-l1*np.sin(theta)-l2*np.sin(theta-bend),-l1*np.cos(theta)-l2*np.cos(theta-bend)])
                position[0]=start[0];values.append(position)
            values.append(end);values=np.asarray(values)
            self.swing_curves[name,side]=minimum_acceleration_swing(
                times,values,[[start,v0,a0],[end,v1,a1]])
            if space=='joint':
                from joint_swing import JointSwing,leg_coordinates,endpoint_jet
                def hip_curve(u,offset=offset):
                    return np.asarray(self.body_base(name,(duty+float(u)*width-offset)%1)[side+'UpperLeg'].translation,dtype=float)
                reference=self.body_base(name,(duty-offset)%1)
                h,k,a=[reference[side+n].translation for n in ('UpperLeg','LowerLeg','Foot')]
                upper,lower=(k-h).length,(a-k).length
                def contact_coordinates(u):
                    # Continue the actual support curve from the appropriate
                    # side at each endpoint. Never sample a different swing.
                    t=duty+u*width if u<.5 else (u-1)*width
                    return leg_coordinates(stance_point(t),hip_curve(u),upper,lower)
                first=endpoint_jet(contact_coordinates,0.,-1)
                last=endpoint_jet(contact_coordinates,1.,1)
                coordinates=[first[0]]
                for thigh,knee in keys:
                    thigh,knee=np.radians([thigh,knee])
                    ray=thigh-np.arctan2(lower*np.sin(knee),upper+lower*np.cos(knee))
                    coordinates.append([ray,knee])
                coordinates.append(last[0])
                # Bind side as well as offset: curves are evaluated later,
                # after this loop has proceeded to the other leg.
                def moving_hip(u,side=side,offset=offset):
                    return np.asarray(self.body_base(name,(duty+float(u)*width-offset)%1)[side+'UpperLeg'].translation,dtype=float)
                curve=JointSwing(times,coordinates,[first,last],moving_hip,start[0],upper,lower,minimum_knee_degrees=8. if name=='Walk' else 12.)
                self.swing_curves[name,side]=curve
                self.swing_reports[name,side]={'method':'contact_endpoint_C2_leg_coordinates',
                    'minimum_raw_swing_knee_degrees':curve.minimum_knee_degrees,
                    'guaranteed_knee_bound_degrees':curve.knee_bound_degrees,
                    'pelvis_lowered_for_swing_reach':False}
            if constrained:
                if space=='joint':raise ValueError('Cartesian cone fitter cannot replace a joint-coordinate swing')
                from swing_trajectory import optimize_swing_trajectory
                def hip_curve(u):
                    return np.asarray(self.body_base(name,(duty+float(u)*width-offset)%1)[side+'UpperLeg'].translation,dtype=float)
                def floor_curve(u):
                    u=float(u)
                    angle,bend=self.foot_angles(name,duty+u*width)
                    clearance=(.025 if name=='Walk' else .035)*smooth(u/.16)*smooth((1-u)/.16)
                    return self.rockers[side].contact(angle,bend)[0]+clearance
                reference=self.body_base(name,(duty-offset)%1)
                hip,knee,ankle=[reference[side+n].translation for n in ('UpperLeg','LowerLeg','Foot')]
                raw_guide=self.swing_curves[name,side]
                def authored_guide(u,nu=0):
                    if nu:
                        if float(u) not in (0.,1.):
                            raise ValueError('Derivative jets are defined at contact endpoints')
                        # The C2 clearance correction vanishes to third order
                        # at contact. Its endpoint jets equal the raw guide's.
                        return raw_guide(u,nu)
                    return self.clear_swing_target(name,side,float(u),raw_guide(u))
                authored_guide.x=raw_guide.x
                fitted,report=optimize_swing_trajectory(authored_guide,hip_curve,
                    upper_leg_length=(knee-hip).length,lower_leg_length=(ankle-knee).length,
                    floor_curve=floor_curve,duration=DURATIONS[name]*width,
                    minimum_knee_degrees=8. if name=='Walk' else 12.)
                self.swing_curves[name,side]=fitted
                self.swing_reports[name,side]=report
        if constrained:self.constrained_swings.add(name)
        else:self.constrained_swings.discard(name)

    def swing_target(self,name,side,t):
        duty=DUTIES[name];u=(t-duty)/(1-duty)
        target=self.swing_curves[name,side](u).copy()
        if name in self.constrained_swings:
            return Vector(target)
        return Vector(self.clear_swing_target(name,side,u,target))

    def clear_swing_target(self,name,side,u,target):
        """Actual authored float64 target, including its C2 clearance envelope."""
        duty=DUTIES[name]
        target=np.asarray(target,dtype=float).copy()
        # Joint-authored waypoints remain the guide. Clearance only bends the
        # recovering leg when necessary; it never changes the support pelvis.
        angle,bend=self.foot_angles(name,duty+u*(1-duty))
        floor=self.rockers[side].contact(angle,bend)[0]
        envelope=smooth(u/.16)*smooth((1-u)/.16)
        minimum=floor+(.025 if name=='Walk' else .035)*envelope
        epsilon=.006*envelope
        target[2]=.5*(target[2]+minimum+math.sqrt((target[2]-minimum)**2+epsilon*epsilon))
        return target

    def foot(self,name,side,t):
        duty=DUTIES[name]
        if t<=duty:
            target,q,pivot=self.stance_foot(name,side,t)
            # IK confidence is independent of physical contact/load.
            contact=smooth(t/.025)*(1-smooth((t-(duty-.025))/.025))
        else:
            target=self.swing_target(name,side,t)
            angle,bend=self.foot_angles(name,t)
            q=Quaternion(Vector((1,0,0)),angle)
            _,pivot,_,_=self.rockers[side].contact(angle,bend)
            contact=0.
        target.x=(.02 if name=='Jog' else .05)*(1 if side=='Left' else -1)
        return target,q,contact,pivot

    def pose(self,name,phase,skin_correct=True):
        phase%=1;jog=name=="Jog"
        p=self.body_base(name,phase)
        contacts=[]
        for side,sign,offset in SIDES:
            t=(phase+offset)%1
            target,q,confidence,_=self.foot(name,side,t)
            target.x=sign*(.02 if jog else .05)
            # The pole follows the pelvis heading instead of a fixed world axis.
            pole=(p["Hips"].to_quaternion()@self.rest['Hips'].to_quaternion().inverted())@Vector((0,-1,0))
            self.solve_leg(p,side,target,q@self.feet[side],pole_direction=pole)
            _,bend=self.foot_angles(name,t)
            self.rotate(p,side+"Toes",Quaternion(Vector((1,0,0)),-bend))
            if skin_correct:
                angle,_=self.foot_angles(name,t)
                expected_floor=target.z-self.rockers[side].contact(angle,bend)[0]
                for _ in range(2):
                    _,_,bottom=self.skin_contact(p,side)
                    toe=p[side+"Toes"].to_quaternion().copy()
                    self.solve_leg(p,side,p[side+"Foot"].translation+Vector((0,0,expected_floor-bottom)),q@self.feet[side],pole_direction=pole)
                    self.rotate(p,side+"Toes",toe@p[side+"Toes"].to_quaternion().inverted())
            contacts.append(confidence)
        up=(p["Neck"].translation-p["Chest"].translation).normalized()
        left=(p["LeftUpperArm"].translation-p["RightUpperArm"].translation).normalized()
        forward=left.cross(up).normalized()
        for side,sign,offset in SIDES:
            t=(phase+offset)%1
            gain,lag=self.arm_parameters[name]
            theta,elbow=self.body_tracks[name,"arm"]((t+lag)%1)
            theta*=gain
            upper,lower,hand=[side+n for n in ("UpperArm","LowerArm","Hand")]
            l1=(p[lower].translation-p[upper].translation).length
            l2=(p[hand].translation-p[lower].translation).length
            direction=(left*(sign*.045)+forward*math.sin(theta)-up*math.cos(theta)).normalized()
            self.aim(p,upper,lower,p[upper].translation+direction*l1)
            direction=(left*(sign*.025)+forward*math.sin(theta+elbow)-up*math.cos(theta+elbow)).normalized()
            self.aim(p,lower,hand,p[lower].translation+direction*l2)
        self.relax_hands(p,jog)
        return p,contacts

    def gait(self,name,phase,_raw_height=False):
        return self.pose(name,phase)

    def _solve_profiles(self):
        from periodic_support import CubicSpline,periodic_curve,solve_cycle
        self.body_tracks={}
        for name in DURATIONS:
            jog=name=="Jog"
            times=[0,.16,.36,.52,.70,.87,1.]
            arm=np.radians([[-38,74],[-18,86],[16,100],[23,97],[3,87],[-27,75],[-38,74]] if jog else [[-17,12],[-10,14],[11,17],[18,14],[4,10],[-13,10],[-17,12]])
            self.body_tracks[name,"arm"]=CubicSpline(times,arm,bc_type='periodic')
            self.body_tracks[name,"yaw"]=CubicSpline([0,.16,.36,.52,.70,.87,1.],np.radians([-3.0,-1.5,2.3,3.0,1.,-2.2,-3.0] if jog else [-3.8,-2.,2.8,3.8,1.5,-2.5,-3.8]),bc_type='periodic')
        rig_geometry=str([(n,[list(row) for row in self.rest[n]]) for n in sorted(self.rest)]).encode()
        fingerprint=hashlib.sha256(Path(__file__).read_bytes()+Path(__file__).with_name('periodic_support.py').read_bytes()+Path(__file__).with_name('body_dynamics.py').read_bytes()+Path(__file__).with_name('build_character.py').read_bytes()+Path(__file__).with_name('joint_swing.py').read_bytes()+Path(__file__).with_name('swing_trajectory.py').read_bytes()+Path(__file__).with_name('foot_geometry.py').read_bytes()+str((self.swing_space,self.contact_rate_constraints)).encode()+json.dumps(profile_settings(),sort_keys=True).encode()+rig_geometry+self.mesh_fingerprint).hexdigest()
        cache=Path(__file__).resolve().parents[1]/'.cache/gait_solver'/fingerprint
        cache.mkdir(parents=True,exist_ok=True)
        for name in DURATIONS:
            path=cache/(name+'.json')
            if self.seed_solutions is not None or path.exists():
                solution=self.seed_solutions[name] if self.seed_solutions is not None else json.loads(path.read_text())
                self.arm_parameters[name]=np.asarray(solution.get('arm_parameters',[1.,0.]))
                if 'torso' in solution:self.torso_curves[name]=periodic_curve(solution['torso'])
                self.root_curves[name]=periodic_curve(solution['root'])
                self.prepare_swing(name)
            else:
                solution=solve_cycle(self,name)
                path.write_text(json.dumps(solution))
            self.solutions[name]=solution

    def relax_hands(self,poses,jogging=False):
        for side,sign,_ in SIDES:
            for finger in ["Index","Middle","Ring","Little"]:
                for part,degrees in [("Proximal",22),("Intermediate",32),("Distal",18)]:
                    name=side+finger+part
                    axis=poses[name].to_3x3().col[0].normalized()
                    self.rotate(poses,name,Quaternion(axis,math.radians(degrees+(10 if jogging else 0))))
            name=side+"ThumbProximal";axis=poses[name].to_3x3().col[0].normalized()
            self.rotate(poses,name,Quaternion(axis,math.radians(12)))

    def support(self,name,phase):
        if name not in DUTIES:return ["sole","sole"]
        duty=DUTIES[name];result=[]
        for _,_,offset in SIDES:
            t=(phase+offset)%1
            if t>=duty:r="air"
            elif name=="Jog":r="sole" if t<.12 else "ball" if t<duty-.045 else "toes"
            else:r="heel" if t<.10 else "sole" if t<duty-.14 else "ball" if t<duty-.045 else "toes"
            result.append(r)
        return result

    def offsets(self,name,phase):
        if name not in DUTIES:
            return [[0,-self.rest[s+"Foot"].translation.z,0] for s,_,_ in SIDES]
        values=[]
        for s,_,offset in SIDES:
            _,_,_,v=self.foot(name,s,(phase+offset)%1)
            values.append([float(v[0]),float(v[2]),float(-v[1])])
        return values

    def skinned_sole(self,poses,side):
        points=np.zeros((len(self.sole_rest[side]),3))
        for bone,(indices,positions,weights) in self.skin_bindings[side].items():
            matrix=poses[bone]
            points[indices]+=positions@np.asarray(matrix.to_3x3(),dtype=float).T+np.asarray(matrix.translation,dtype=float)*weights[:,None]
        return points

    def skin_contact(self,poses,side):
        points=self.skinned_sole(poses,side)
        lo=float(points[:,2].min()); softness=SOLE_SOFTNESS
        weights=np.exp(-(points[:,2]-lo)/softness)
        total=float(weights.sum()); weights/=total
        bottom=lo-softness*math.log(total)-SOLE_CLEARANCE
        return points,weights,bottom

    def clear_blended_feet(self,poses):
        # Blend rotations in the real hierarchy before checking skin geometry.
        # A global-space position blend alone does not preserve limb lengths.
        for bone in self.hierarchy:
            if bone in ["Root","Hips"]:continue
            # Evaluate parents first, independently of dictionary ordering.
            parent=self.parents[bone]
            poses[bone].translation=poses[parent]@(self.rest[parent].inverted()@self.rest[bone].translation)
        for side,_,_ in SIDES:
            for _ in range(3):
                _,_,bottom=self.skin_contact(poses,side)
                # Smooth positive clearance avoids a hard kink where a blended
                # sole changes from floating to penetrating the floor.
                lift=.5*(-bottom+math.sqrt(bottom*bottom+1e-8))
                foot=poses[side+"Foot"]
                target=foot.translation+Vector((0,0,lift))
                toe_rotation=poses[side+"Toes"].to_quaternion().copy()
                self.solve_leg(poses,side,target,foot.to_quaternion())
                self.rotate(poses,side+"Toes",toe_rotation@poses[side+"Toes"].to_quaternion().inverted())
        return poses

    def contact_metadata(self,poses):
        offsets=[]; materials=[]
        for side,_,_ in SIDES:
            points,weights,bottom=self.skin_contact(poses,side)
            point=Vector((points*weights[:,None]).sum(axis=0))
            point.z=bottom
            foot=poses[side+"Foot"]
            offset=self.rest[side+"Foot"].to_3x3()@(foot.to_3x3().inverted()@(point-foot.translation))
            offsets.append([offset.x,offset.z,-offset.y])
            bindings={}
            for bone,(indices,positions,skin_weights) in self.skin_bindings[side].items():
                w=weights[indices]
                total=float(np.dot(w,skin_weights))
                if total<1e-12:continue
                position=self.rest[bone].to_3x3()@Vector((positions*w[:,None]).sum(axis=0))+self.rest[bone].translation*total
                bindings[bone]={"bone":bone,"position":[float(position.x),float(position.z),float(-position.y)],"weight":total}
            materials.append(list(bindings.values()))
        return offsets,materials

    def support_metadata(self):
        return {s:{r:[v.x,v.z,-v.y] for r,v in points.items()} for s,points in self.points.items()}
