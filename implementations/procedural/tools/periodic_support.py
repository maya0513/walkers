"""Offline periodic centroidal collocation; no measured motion is copied.

This is an authoring approximation, not a muscle simulator. Pose and contact
geometry are evaluated by Blender; the periodic solve couples all segments via
their mass and angular momentum. A cache is never required by Godot.
"""
from pathlib import Path
import sys
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'.cache/authoring'))
try:
    from scipy.interpolate import CubicSpline
    from scipy.linalg import solve
    from scipy import sparse
    import clarabel
except ImportError as error:
    raise ImportError('Authoring requires scipy and clarabel: see tools/requirements-authoring.txt and README.ja.md') from error

from body_dynamics import GRAVITY, center_of_mass, angular_momentum, derivative


def quadratic_program(p,q,a,lo,hi):
    """Scaled primal-dual interior-point QP with explicit residual verification."""
    a=sparse.csc_matrix(a);lo=np.asarray(lo);hi=np.asarray(hi)
    scale=np.maximum(1.,np.asarray(abs(a).max(axis=1).toarray()).ravel())
    # Let the solver equilibrate P and A together. Row-normalising A alone
    # destroys the balance between position and moment slack variables.
    normal=a
    equal=np.isfinite(lo)&np.isfinite(hi)&(np.abs(hi-lo)<1e-11)
    upper=np.isfinite(hi)&~equal;lower=np.isfinite(lo)&~equal
    matrices=[];values=[];cones=[]
    if equal.any():
        matrices.append(normal[equal]);values.append(lo[equal]);cones.append(clarabel.ZeroConeT(int(equal.sum())))
    matrices.extend([normal[upper],-normal[lower]])
    values.extend([hi[upper],-lo[lower]])
    cones.append(clarabel.NonnegativeConeT(int(upper.sum()+lower.sum())))
    settings=clarabel.DefaultSettings();settings.verbose=False;settings.max_iter=300
    settings.tol_gap_abs=1e-9;settings.tol_gap_rel=1e-9;settings.tol_feas=1e-9
    for objective_scale in (10000.,1000000.):
        # Multiplying the complete objective by a positive scalar preserves
        # its minimizer. Retry numerical conditioning, never relax constraints.
        solver=clarabel.DefaultSolver(sparse.triu(sparse.csc_matrix(p)/objective_scale).tocsc(),np.asarray(q)/objective_scale,
            sparse.vstack(matrices,format='csc'),np.concatenate(values),cones,settings)
        result=solver.solve();x=np.asarray(result.x)
        violation=float(max(0.,np.max(lo-a@x),np.max(a@x-hi)))
        normalized_violation=float(max(0.,np.max((lo-a@x)/scale),np.max((a@x-hi)/scale)))
        if str(result.status) in ('Solved','AlmostSolved') and violation<=1e-3 and normalized_violation<=2e-7:break
    if str(result.status) not in ('Solved','AlmostSolved') or violation>1e-3 or normalized_violation>2e-7:
        np.savez('/tmp/walkers-clarabel-failed.npz',P=sparse.csc_matrix(p).toarray(),q=q,A=a.toarray(),lo=lo,hi=hi)
        raise RuntimeError(f'contact QP {result.status}; original-unit violation={violation:.6g}')
    return x,{'status':str(result.status),'iterations':int(result.iterations),'objective_scale':objective_scale,'max_constraint_violation':violation,'row_normalized_violation':normalized_violation}


def periodic_curve(values):
    values = np.asarray(values, dtype=float)
    return CubicSpline(np.linspace(0, 1, len(values)+1), np.concatenate((values, values[:1])), bc_type='periodic')


def laplacian(count, dt):
    result = np.zeros((count, count))
    for i in range(count):
        result[i, i] = -2/dt**2
        result[i, (i-1) % count] = result[i, (i+1) % count] = 1/dt**2
    return result


def support_loads(name, phases, duty):
    """Nonnegative *model* vertical force, each foot normalised to half impulse.

    A running support has one compression/recoil impulse. Walking has two
    broad loading/unloading lobes and bilateral transfer, not a running pulse.
    """
    values = []
    for offset in (0., .5):
        t = (phases+offset) % 1
        u = t/duty
        inside = t < duty
        if name == 'Jog':
            pulse = np.where(inside, u*u*(1-u)**2, 0.)
        else:
            def smooth(x):
                x = np.clip(x, 0, 1)
                return x**3*(10-15*x+6*x*x)
            ramp = smooth(u/.10)*smooth((1-u)/.10)
            # The low middle support gives an inverted-pendulum high CoM.
            lobes = 1-.42*np.exp(-((u-.5)/.22)**2)
            pulse = np.where(inside, ramp*lobes, 0.)
        values.append(pulse/(2*pulse.mean()))
    return np.stack(values, axis=1)


def vertical_com(loads, duration, mean_height):
    count = len(loads)
    acceleration = GRAVITY*(loads.sum(axis=1)-1.)
    spectrum = np.fft.rfft(acceleration)
    eigen = -4*np.sin(np.pi*np.arange(len(spectrum))/count)**2/(duration/count)**2
    spectrum[1:] /= eigen[1:]
    spectrum[0] = mean_height*count
    return np.fft.irfft(spectrum, n=count)


def horizontal_com(contact_points, loads, com_z, momentum_rate, duration,sole_bounds=None,reach_bounds=None,pose_guide=None):
    count = len(loads)
    total = loads.sum(axis=1)
    pressure = (contact_points*loads[:, :, None]).sum(axis=1)/np.maximum(total[:, None], 1e-9)
    rate = GRAVITY*total/com_z
    lap=laplacian(count,duration/count)
    system = lap-np.diag(rate)
    result = np.zeros((count, 2))
    # dH = (p-CoM) x F; stance COP is inside the evaluated sole.
    if sole_bounds is None:
        result[:, 0] = solve(system, -rate*pressure[:, 0]-momentum_rate[:, 1]/com_z)
        result[:, 1] = solve(system, -rate*pressure[:, 1]+momentum_rate[:, 0]/com_z)
        return result
    ratios=loads/np.maximum(total[:,None],1e-9)
    bounds=(sole_bounds*ratios[:,:,None,None]).sum(axis=1)
    force=total*GRAVITY
    contact=total>1e-6
    balance_matrix=np.diag(force)-com_z[:,None]*lap
    for axis in (0,1):
        moment=momentum_rate[:,1] if axis==0 else -momentum_rate[:,0]
        a=balance_matrix.copy();a[~contact]=lap[~contact]
        lo=force*bounds[:,0,axis]+moment;hi=force*bounds[:,1,axis]+moment
        lo[~contact]=hi[~contact]=0.
        # A penalised moment slack keeps early nonlinear iterates feasible;
        # it is never presented as solved dynamics. Independent COP checks
        # evaluate final poses without this slack.
        slack=np.diag(contact.astype(float))
        constraint=sparse.hstack((sparse.csc_matrix(a),sparse.csc_matrix(slack)),format='csc')
        nominal=float(np.sum(pressure[:,axis]*total)/np.maximum(total.sum(),1e-9))
        guide_weight=np.zeros(count) if pose_guide is None or axis==0 else pose_guide[:,2]
        hq=np.diag(30+guide_weight)+.00001*(lap.T@lap)
        h=sparse.block_diag((hq,10000*np.eye(count)),format='csc')
        desired=np.zeros(count) if pose_guide is None else pose_guide[:,axis]
        q=np.concatenate((-30*np.full(count,nominal)-guide_weight*desired,np.zeros(count)))
        identity=sparse.hstack((sparse.eye(count),sparse.csc_matrix((count,count))),format='csc')
        limits=reach_bounds[:,axis] if reach_bounds is not None else np.tile([-.3,.3],(count,1))
        friction=sparse.hstack((sparse.csc_matrix(lap[contact]),sparse.csc_matrix((int(contact.sum()),count))),format='csc')
        matrix=sparse.vstack((constraint,identity,friction),format='csc').toarray()
        low=np.concatenate((lo,limits[:,0],-.55*force[contact]));high=np.concatenate((hi,limits[:,1],.55*force[contact]))
        optimum,report=quadratic_program(h,q,matrix,low,high)
        result[:,axis]=optimum[:count]
    return result


def bilateral_guide(author,name,phases,poses,com):
    """Intersect support-leg length circles before lowering the pelvis.

    In double support, two independent vertical reach limits do not determine
    a viable pelvis: moving it fore/aft is essential. The upper intersection
    is a soft pose guide, not a force-balance exemption or measured trajectory.
    """
    from motion_authoring import DUTIES,STANCE_KNEE_GUIDES,BILATERAL_GUIDE_WEIGHT
    result=np.zeros((len(phases),3))
    if name!='Walk':return result
    duty=DUTIES[name]
    for i,(phase,p) in enumerate(zip(phases,poses)):
        circles=[]
        for side,offset in [('Left',0.),('Right',.5)]:
            t=(phase+offset)%1
            if t>=duty:break
            h,k,a=[np.asarray(p[side+n].translation,dtype=float) for n in ('UpperLeg','LowerLeg','Foot')]
            l1=np.linalg.norm(k-h);l2=np.linalg.norm(a-k)
            keys=np.asarray(STANCE_KNEE_GUIDES[name]);knee=np.interp(t,keys[:,0],keys[:,1])
            radius=np.sqrt(max(.01,l1*l1+l2*l2+2*l1*l2*np.cos(np.radians(knee))-(a[0]-h[0])**2))
            # Circles are in pelvis coordinates, accounting for hip asymmetry.
            circles.append((a[1:],radius,h))
        if len(circles)!=2:continue
        # Centres for the common pelvis, rather than the separate hip joints.
        centres=[]
        for (a,r,h),side in zip(circles,['Left','Right']):
            ankle=np.asarray(p[side+'Foot'].translation,dtype=float)
            centres.append(ankle[1:]-(h[1:]-np.asarray(p['Hips'].translation,dtype=float)[1:]))
        a,b=centres;ra,rb=[c[1] for c in circles]
        delta=b-a;distance=np.linalg.norm(delta)
        if distance<1e-6 or distance>ra+rb:continue
        along=(ra*ra-rb*rb+distance*distance)/(2*distance)
        height=np.sqrt(max(0.,ra*ra-along*along))
        direction=delta/distance
        perpendicular=np.array([-direction[1],direction[0]])
        first=a+along*direction+height*perpendicular
        second=a+along*direction-height*perpendicular
        desired=first if first[1]>second[1] else second
        result[i,:2]=com[i,:2]
        result[i,1]+=desired[0]-float(p['Hips'].translation.y)
        # Smooth bilateral transfer to avoid hard guide changes at toe-off.
        overlap=min(phase%.5,duty-.5)
        u=np.clip(overlap/(duty-.5),0,1)
        result[i,2]=BILATERAL_GUIDE_WEIGHT*(.25+.75*np.sin(np.pi*u)**2)
    return result


def constrained_vertical(author,name,phases,poses,com,root,reference,loads,duration,*,contact_rates_enabled=None):
    """QP: contact reach + gravity in flight, with support-knee pose costs.

    Reach bounds only involve the feet supporting the body at *this phase*.
    They cannot lower unrelated poses elsewhere in the stride.
    """
    from motion_authoring import DUTIES,STANCE_KNEE_GUIDES
    count=len(phases);duty=DUTIES[name]
    upper=np.full(count,1.15);lower=np.full(count,.85)
    guide=com[:,2].copy()
    nominal=support_loads(name,phases,duty)
    ratios=nominal/np.maximum(nominal.sum(axis=1,keepdims=True),1e-9)
    details=[]
    for i,(phase,p) in enumerate(zip(phases,poses)):
        row=[]
        candidates=[];weights=[]
        for j,(side,offset) in enumerate((('Left',0.),('Right',.5))):
            t=(phase+offset)%1
            if t>duty+1e-9:continue
            h,k,a=[np.asarray(p[side+n].translation,dtype=float) for n in ('UpperLeg','LowerLeg','Foot')]
            target,_,_=author.stance_foot(name,side,t)
            target=np.asarray(target,dtype=float);target[0]=(.05 if name=='Walk' else .02)*(1 if j==0 else -1)
            l1=np.linalg.norm(k-h);l2=np.linalg.norm(a-k)
            horizontal=np.sum((target[:2]-h[:2])**2)
            def root_height(knee):
                reach=l1*l1+l2*l2+2*l1*l2*np.cos(np.radians(knee))
                return target[2]+np.sqrt(max(.01,reach-horizontal))-(h[2]-root[i,2])
            # Keep an articulated leg at toe-off. A nearly straight final
            # support pose with positive length velocity cannot enter swing
            # smoothly: the IK hits full extension a few milliseconds later.
            minimum_flex=(np.interp(t,[0,.20,.36,.45,.52,duty],[5,5,5,8,12,15]) if name=='Walk'
                else np.interp(t,[0,.20,.28,.33,duty],[12,12,15,18,20]))
            maximum=root_height(minimum_flex)-.0015
            upper[i]=min(upper[i],com[i,2]+.87*(maximum-root[i,2]))
            keys=np.asarray(STANCE_KNEE_GUIDES[name])
            target_knee=np.interp(t,keys[:,0],keys[:,1])
            if name=='Walk':
                limit=np.interp(t,[0,.08,.20,.36,.49,duty],[23,25,16,16,39.5,40])
            else:
                limit=np.interp(t,[0,.10,.20,.30,duty],[33,45,45,34,38])
            lower[i]=max(lower[i],com[i,2]+.87*(root_height(limit)-root[i,2]))
            row.append({'side':side,'phase':float(t),'hip':h.tolist(),'ankle':target.tolist(),'root':root[i].tolist(),'maximum':maximum,'minimum':root_height(limit)})
            candidates.append(com[i,2]+.87*(root_height(target_knee)-root[i,2]));weights.append(max(.05,ratios[i,j]))
        if candidates:guide[i]=np.average(candidates,weights=weights)
        details.append(row)
    lap=laplacian(count,duration/count)
    # C2 swing cannot repair a nearly straight landing leg whose length is
    # already collapsing too quickly. Bound the inherited length rate in the
    # support solve, using d(cos knee)/dt = r.dot(v)/(L1*L2).
    first=(np.roll(np.eye(count),1,axis=1)-np.roll(np.eye(count),-1,axis=1))/(2*duration/count)
    rate_rows=[];rate_lower=[];rate_upper=[]
    contact_rates_enabled=author.contact_rate_constraints if contact_rates_enabled is None else contact_rates_enabled
    for side,offset in ((('Left',0.),('Right',.5)) if contact_rates_enabled else ()):
        hip=np.asarray([list(p[side+'UpperLeg'].translation) for p in poses])
        hip_velocity=first@hip
        bias_velocity=first@(hip[:,2]-com[:,2]/.87)
        for t,label in ((0.,'landing'),(duty,'toe_off')):
            phase=(t-offset)%1
            index=int(round(phase*count))%count
            target=np.asarray(author.stance_foot(name,side,t)[0],dtype=float)
            target[0]=.02 if name=='Jog' else .05
            if side=='Right':target[0]*=-1
            direction=1 if t==0. else -1
            offsets=direction*np.arange(6)*.0002
            points=np.asarray([list(author.stance_foot(name,side,t+x)[0]) for x in offsets])
            coefficients=np.polynomial.polynomial.polyfit(offsets/.0002,points,4)
            ankle_velocity=coefficients[1]/(.0002*duration);ankle_velocity[0]=0.
            h,k,a=[np.asarray(poses[index][side+n].translation,dtype=float) for n in ('UpperLeg','LowerLeg','Foot')]
            l1=np.linalg.norm(k-h);l2=np.linalg.norm(a-k)
            delta=target-h
            cosine=np.clip((np.dot(delta,delta)-l1*l1-l2*l2)/(2*l1*l2),-1.,1.)
            sine=max(.05,float(np.sqrt(1-cosine*cosine)))
            # Production boundary guides, not clinical normal ranges. These
            # control a smooth transition from support into the authored swing.
            low,high=((-120.,200.) if name=='Walk' else (-160.,350.)) if label=='landing' else (-80.,350.)
            row=-delta[2]/.87*first[index]
            constant=np.dot(delta[:2],ankle_velocity[:2]-hip_velocity[index,:2])+delta[2]*(ankle_velocity[2]-bias_velocity[index])
            rate_rows.append(row)
            rate_lower.append(-l1*l2*sine*np.radians(high)-constant)
            rate_upper.append(-l1*l2*sine*np.radians(low)-constant)
    total=loads.sum(axis=1);flight=nominal.sum(axis=1)<1e-7
    lo=np.full(count,(-.45 if name=='Walk' else -1.)*GRAVITY)
    hi=np.full(count,(.65 if name=='Walk' else 1.8)*GRAVITY)
    lo[flight]=hi[flight]=-GRAVITY
    # Convex objective and exact linear constraints; no waveform retargeting.
    # A large smoothness penalty previously overwhelmed the stance pose
    # guide: compression persisted through push-off to flatten the pelvis.
    # Preserve the contact-conditioned knee sequence before minimising jerk.
    weight=np.where(flight,40.,16000.)
    jerk=(np.roll(lap,-1,axis=0)-np.roll(lap,1,axis=0))/(2*duration/count)
    hessian=np.diag(weight)+.000025*(jerk.T@jerk)+.001*(lap.T@lap)
    rhs=weight*guide+.001*lap.T@(GRAVITY*(total-1))
    origin=np.full(count,1.)
    linear=hessian@origin-rhs
    zero=sparse.csc_matrix((count,count));eye=sparse.eye(count)
    matrix=sparse.vstack((sparse.hstack((eye,zero)),sparse.hstack((eye,eye)),sparse.hstack((sparse.csc_matrix(lap),zero)),sparse.hstack((zero,eye))),format='csc')
    rate_rows=np.asarray(rate_rows).reshape((-1,count))
    matrix=sparse.vstack((matrix,sparse.hstack((sparse.csc_matrix(rate_rows),sparse.csc_matrix((len(rate_rows),count))))),format='csc')
    optimum,qp_report=quadratic_program(sparse.block_diag((sparse.csc_matrix(hessian),100000*sparse.eye(count)),format='csc'),
        np.concatenate((linear,np.zeros(count))),matrix,
        np.concatenate((np.full(count,-.2),lower-origin,lo,np.zeros(count),np.asarray(rate_lower)-rate_rows@origin)),
        np.concatenate((upper-origin,np.full(count,np.inf),hi,np.full(count,np.inf),np.asarray(rate_upper)-rate_rows@origin)))
    z=optimum[:count]+origin
    forces=np.maximum(0.,1+lap@z/GRAVITY)
    return z,ratios*forces[:,None],{'qp':qp_report,'reach_clearance_min_m':float(np.min(upper-z)),
        'knee_envelope_slack_max_m':float(np.max(optimum[count:])),'knee_envelope_slack_phase':float(phases[np.argmax(optimum[count:])]),
        'contact_leg_rate_constraints':{'enabled':contact_rates_enabled,
            'method':'linearized hip-to-ankle length rate at landing and toe-off; COM-root vertical Jacobian .87',
            'boundaries':len(rate_rows),'maximum_linear_residual_m2ps':float(max(0.,np.max(np.asarray(rate_lower)-rate_rows@z),np.max(rate_rows@z-np.asarray(rate_upper)))) if len(rate_rows) else None}}



def solve_cycle(author, name, count=None, iterations=90):
    """Iteratively solve whole-body poses, support, CoM and angular balance.

    The root correction is local in phase. Swing joint keyposes are transported
    with the pelvis, so a long airborne reach never lowers every stance pose.
    """
    from motion_authoring import DURATIONS, DUTIES,ACTIVE_PROFILE,profile_settings
    duration, duty = DURATIONS[name], DUTIES[name]
    # 100 phase nodes include both .58/.38 toe-off boundaries exactly. The
    # exported animation remains 60fps; constraints include the between-frame
    # extremities instead of silently dropping the final fraction of support.
    count=100 if count is None else count
    phases = np.arange(count)/count
    loads = support_loads(name, phases, duty)
    mean_height = 1.000 if name == 'Walk' else 1.010
    target_z = vertical_com(loads, duration, mean_height)
    root = np.zeros((count, 3))
    torso=np.zeros((count,3))
    author.torso_curves[name]=periodic_curve(torso)
    root[:, 2] = author.rest['Hips'].translation.z + target_z-target_z.mean()-.015
    history = []
    stage_specs=[('cartesian',False)]
    if author.contact_rate_constraints:stage_specs.append(('cartesian',True))
    if author.swing_space=='joint':stage_specs.append(('joint',author.contact_rate_constraints))
    stage_index=0
    stage,enforce_rates=stage_specs[stage_index]
    stage_iteration=0
    stages=[]
    relaxation=.30
    previous_error=np.inf
    consecutive_rises=0
    best=None
    stagnant_iterations=0
    for iteration in range(iterations*len(stage_specs)):
        author.root_curves[name] = periodic_curve(root)
        author.prepare_swing(name,space=stage)
        poses = [author.pose(name, t, skin_correct=True)[0] for t in phases]
        positions = [{key: matrix.translation for key, matrix in pose.items()} for pose in poses]
        com = np.array([center_of_mass(p) for p in positions])
        sole_samples=[[author.skin_contact(p,side) for side in ('Left','Right')] for p in poses]
        points=np.array([[(v*w[:,None]).sum(axis=0) for v,w,_ in row] for row in sole_samples])
        sole_bounds=np.array([[np.array([v[v[:,2]<v[:,2].min()+.002].min(axis=0),v[v[:,2]<v[:,2].min()+.002].max(axis=0)]) for v,_,_ in row] for row in sole_samples])
        momentum=angular_momentum(positions,duration/count)
        # The upper body compensates the angular momentum of leg recovery.
        # An in-flight horizontal force cannot substitute for that coordination.
        inertia=np.array([.065,.065,.018])
        omega=-(momentum-momentum.mean(axis=0))/inertia
        spectrum=np.fft.rfft(omega,axis=0)
        spectrum[5:]=0.  # compensate the gait cycle, not differentiation noise
        frequencies=1j*np.sin(2*np.pi*np.arange(len(spectrum))/count)/(duration/count)
        spectrum[0]=0.
        if count%2==0:spectrum[-1]=0.
        spectrum[1:-1] /= frequencies[1:-1,None]
        adjustment=np.fft.irfft(spectrum,n=count,axis=0)
        # Do not cancel angular momentum arbitrarily during support. Ground
        # contact can exert a moment. The full-body refinement solves torso
        # compensation against the contact wrench and conservation in flight.
        author.torso_curves[name]=periodic_curve(torso)
        if iteration in (3,9,17):
            # Solve arm amplitude/timing against full-body yaw momentum; the
            # shoulder/elbow guide remains independently authored and bounded.
            initial=author.arm_parameters[name].copy();columns=[]
            baseline_positions=[{key:matrix.translation for key,matrix in author.pose(name,t)[0].items()} for t in phases]
            baseline_momentum=angular_momentum(baseline_positions,duration/count)
            for j,epsilon in enumerate((.03,.003)):
                author.arm_parameters[name]=initial.copy();author.arm_parameters[name][j]+=epsilon
                perturbed=[{key:matrix.translation for key,matrix in author.pose(name,t)[0].items()} for t in phases]
                columns.append((angular_momentum(perturbed,duration/count)[:,2]-baseline_momentum[:,2])/epsilon)
            author.arm_parameters[name]=initial
            matrix=np.stack(columns,axis=1)
            delta=np.linalg.solve(matrix.T@matrix+np.diag([.0002,.02]),-matrix.T@baseline_momentum[:,2])
            author.arm_parameters[name]=np.clip(initial+.35*delta,[.90,-.035],[1.15,.035])
        target_z,loads,vertical_report=constrained_vertical(author,name,phases,poses,com,root,target_z,loads,duration,
            contact_rates_enabled=enforce_rates)
        rate = derivative(momentum, duration/count)
        # Vertical reach is re-solved after every horizontal update. Applying
        # a second, frozen-height reach box here can make otherwise feasible
        # contact dynamics infeasible during the nonlinear iterations.
        reach_bounds=np.tile(np.array([[-.06,.06],[-.12,.12]]),(count,1,1))
        guide=bilateral_guide(author,name,phases,poses,com)
        target = np.column_stack((horizontal_com(points, loads, target_z, rate, duration,sole_bounds,reach_bounds,guide), target_z))
        correction = (target-com)/.87
        # Relaxed nonlinear collocation; pose/contact Jacobian changes in stance.
        error = float(np.max(np.abs(target-com)))
        if best is None or error<best['error']:
            best={'error':error,'root':root.copy(),'loads':loads.copy(),
                  'vertical_report':vertical_report,'arm_parameters':author.arm_parameters[name].copy()}
            stagnant_iterations=0
        else:stagnant_iterations+=1
        consecutive_rises=consecutive_rises+1 if error>previous_error*1.03 else 0
        if consecutive_rises>=2 or stagnant_iterations>=8:
            relaxation=max(.025,relaxation*.5)
            consecutive_rises=0
            stagnant_iterations=0
        previous_error=error
        root += np.clip(correction, -.025, .025)*relaxation
        history.append(error)
        if iteration%5==0:
            print('PERIODIC_SOLVE',name,stage,iteration,'COM error',round(error,6),'relaxation',relaxation,'knee slack',round(vertical_report['knee_envelope_slack_max_m'],6),flush=True)
        stage_iteration+=1
        if (stage_iteration>23 and error<.00003) or stage_iteration==iterations:
            root=best['root'];loads=best['loads'];vertical_report=best['vertical_report']
            author.arm_parameters[name]=best['arm_parameters']
            stages.append({'swing_space':stage,'iterations':stage_iteration,'best_com_error_m':best['error'],
                           'last_iterate_com_error_m':error,'final_relaxation':relaxation,'contact_rate_constraints':enforce_rates})
            if stage_index==len(stage_specs)-1:break
            # First establish reachable contact endpoints. An unreachable
            # initial T-pose is not an admissible Hermite knee boundary.
            stage_index+=1;stage,enforce_rates=stage_specs[stage_index];stage_iteration=0
            relaxation=.15;previous_error=np.inf;consecutive_rises=0;best=None
            stagnant_iterations=0
    author.root_curves[name] = periodic_curve(root)
    author.prepare_swing(name)
    return {'method': 'whole_body_periodic_centroidal_collocation',
            'sample_count': count, 'duration': duration, 'duty': duty,
            'mean_com_height_m': mean_height, 'iterations': len(history),
            'com_iteration_max_error_m': history, 'root': root.tolist(), 'loads': loads.tolist(),
            'mass_model': 'de Leva male mass/centre ratios, normalized mass 1',
            'angular_model': 'orbital plus transverse segment inertia; axial twist inertia approximated',
            'vertical_contact_qp':vertical_report,'torso':torso.tolist(),'arm_parameters':author.arm_parameters[name].tolist(),
            'swing_space':author.swing_space,'solve_stages':stages,'authoring_profile':ACTIVE_PROFILE,
            'authoring_settings':profile_settings(),'measured_motion_used_for_generation': False}
