"""Vectorised float64 copy of the author's full-body kinematics.

This is an offline model for simultaneous contact/body optimisation. It uses
the character's own rest skeleton, weights and articulated sole, not mocap.
Godot still consumes a baked GLB. Match against the Blender author before use.
"""
from __future__ import annotations
import numpy as np
import hashlib
import json

from body_dynamics import GRAVITY,derivative,segments
from periodic_support import support_loads
from foot_geometry import SOLE_SOFTNESS, SOLE_CLEARANCE


def geometry_fingerprint(author):
    rest=[(n,[list(row) for row in author.rest[n]]) for n in sorted(author.rest)]
    body=author.body;rig=body.parent
    semantics={'parents':{b.name:b.parent.name if b.parent else None for b in rig.data.bones if b.name in author.rest},
        'deformation_bones':{b.name:{'use_deform':b.use_deform,'inherit_scale':b.inherit_scale,
            'inherit_rotation':b.use_inherit_rotation} for b in rig.data.bones if b.name in author.rest},
        'vertex_groups':[(g.index,g.name) for g in body.vertex_groups],
        'mesh_matrix_basis':list(map(list,body.matrix_basis)),'mesh_parent_inverse':list(map(list,body.matrix_parent_inverse)),
        'rig_matrix_basis':list(map(list,rig.matrix_basis)),
        'deformation_modifiers':[{'type':m.type,'object':m.object.name if m.object else None,
            'preserve_volume':m.use_deform_preserve_volume,'vertex_groups':m.use_vertex_groups,'envelopes':m.use_bone_envelopes,
            'mask_group':m.vertex_group,'invert_mask':m.invert_vertex_group,'viewport':m.show_viewport,'render':m.show_render}
            for m in body.modifiers if m.type=='ARMATURE']}
    return {'rest_sha256':hashlib.sha256(json.dumps(rest).encode()).hexdigest(),
            'mesh_sha256':author.mesh_fingerprint.hex(),
            'kinematic_semantics_sha256':hashlib.sha256(json.dumps(semantics,sort_keys=True).encode()).hexdigest()}


def unit(v):
    return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-12)


def rotation(axis,angles):
    angles=np.asarray(angles,dtype=float)
    result=np.broadcast_to(np.eye(3),(len(angles),3,3)).copy()
    a,b=((1,2),(2,0),(0,1))[axis]
    c,s=np.cos(angles),np.sin(angles)
    result[:,a,a]=result[:,b,b]=c
    result[:,a,b]=-s;result[:,b,a]=s
    return result


def shortest_arc(a,b):
    a,b=unit(a),unit(b)
    cross=np.cross(a,b);cosine=np.sum(a*b,axis=-1)
    quaternion=np.c_[1+cosine,cross]
    opposite=np.linalg.norm(quaternion,axis=1)<1e-8
    if opposite.any():
        auxiliary=np.zeros_like(a[opposite])
        auxiliary[np.arange(len(auxiliary)),np.argmin(abs(a[opposite]),axis=1)]=1.
        quaternion[opposite,0]=0.
        quaternion[opposite,1:]=unit(np.cross(a[opposite],auxiliary))
    quaternion=unit(quaternion)
    w,x,y,z=quaternion.T
    return np.stack((1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w),
                     2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w),
                     2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)),axis=1).reshape((-1,3,3))


def mechanics(positions,dt):
    """Same segment approximation as body_dynamics, batched over time."""
    parts=segments(positions)
    masses=np.asarray([row[1] for row in parts])
    centres=np.stack([row[2] for row in parts],axis=1)
    axes=np.stack([row[3] for row in parts],axis=1)
    radii=np.asarray([row[4] for row in parts])
    com=np.sum(centres*masses[None,:,None],axis=1)
    relative=centres-com[:,None]
    orbital=np.sum(np.cross(relative,derivative(relative,dt))*masses[None,:,None],axis=1)
    lengths=np.linalg.norm(axes,axis=2)
    directions=axes/np.maximum(lengths[:,:,None],1e-8)
    angular_velocity=np.cross(directions,derivative(directions,dt))
    inertia=masses[None,:]*(lengths*radii[None,:])**2
    momentum=orbital+np.sum(angular_velocity*inertia[:,:,None],axis=1)
    return com,momentum


class CoupledBody:
    def __init__(self,author,name):
        from motion_authoring import DUTIES
        self.author,self.name=author,name
        required={'Root','Hips','Spine','Chest','UpperChest','Neck','Head'}
        required.update(side+part for side in ('Left','Right') for part in
            ('UpperLeg','LowerLeg','Foot','Toes','UpperArm','LowerArm','Hand','MiddleProximal'))
        required.update(bone for bindings in author.skin_bindings.values() for bone in bindings)
        # Fingers that neither carry a segment COM nor influence the foot skin
        # are irrelevant to this solver. Full finger animation stays in Author.
        self.names=[n for n in author.rest if n in required]
        self.index={name:i for i,name in enumerate(self.names)}
        self.rest=np.asarray([list(author.rest[n].translation) for n in self.names])
        self.rest_rotation=np.asarray([list(map(list,author.rest[n].to_3x3())) for n in self.names])
        self.groups={n:[i for i,other in enumerate(self.names) if other==n or self.descendant(other,n)] for n in self.names}
        self.duty=DUTIES[name]
        self._phase_cache={}

    def descendant(self,name,parent):
        while name in self.author.parents:
            name=self.author.parents[name]
            if name==parent:return True
        return False

    def phase_data(self,phases):
        phases=np.asarray(phases,dtype=float)%1
        key=phases.tobytes()
        if key in self._phase_cache:return self._phase_cache[key]
        yaw,roll,chest_yaw=self.author.body_phase_data(self.name,phases)
        self._phase_cache[key]=(yaw,roll,chest_yaw)
        return yaw,roll,chest_yaw

    def transform(self,points,rotations,bone,rotation):
        group=self.groups[bone];origin=points[:,self.index[bone]].copy()
        points[:,group]=np.einsum('nij,nkj->nki',rotation,points[:,group]-origin[:,None])+origin[:,None]
        rotations[:,group]=np.einsum('nij,nkjl->nkil',rotation,rotations[:,group])

    def aim(self,points,rotations,bone,child,target):
        current=points[:,self.index[child]]-points[:,self.index[bone]]
        desired=target-points[:,self.index[bone]]
        self.transform(points,rotations,bone,shortest_arc(current,desired))

    def base(self,phases,root,torso,pelvis_pitch=None):
        count=len(phases);jog=self.name=='Jog'
        points=np.broadcast_to(self.rest,(count,*self.rest.shape)).copy()
        rotations=np.broadcast_to(np.eye(3),(count,len(self.names),3,3)).copy()
        yaw,roll,chest_yaw=self.phase_data(phases)
        pitch=np.full(count,np.radians(3. if jog else .6))
        if pelvis_pitch is not None:pitch+=pelvis_pitch
        self.transform(points,rotations,'Hips',rotation(0,pitch))
        self.transform(points,rotations,'Hips',rotation(1,roll))
        self.transform(points,rotations,'Hips',rotation(2,yaw))
        for bone,share in (('Spine',.45),('Chest',.35),('UpperChest',.20)):
            self.transform(points,rotations,bone,rotation(2,chest_yaw*share))
            self.transform(points,rotations,bone,rotation(1,-roll*.65*share))
            for axis in range(3):self.transform(points,rotations,bone,rotation(axis,torso[:,axis]*share))
        self.transform(points,rotations,'Neck',rotation(2,-.35*(yaw+chest_yaw)))
        indices=[i for i,n in enumerate(self.names) if n!='Root']
        points[:,indices]+=np.asarray(root)[:,None]-points[:,self.index['Hips'],None]
        return points,rotations

    def solve_leg(self,points,rotations,side,target,angle,bend,pole):
        upper,lower,foot=[side+n for n in ('UpperLeg','LowerLeg','Foot')]
        h,k,a=[points[:,self.index[n]].copy() for n in (upper,lower,foot)]
        l1=np.linalg.norm(k-h,axis=1);l2=np.linalg.norm(a-k,axis=1)
        ray=target-h
        distance=np.clip(np.linalg.norm(ray,axis=1),abs(l1-l2)+.005,l1+l2-.0005)
        direction=unit(ray)
        projected=unit(pole-direction*np.sum(pole*direction,axis=1)[:,None])
        along=(distance**2+l1*l1-l2*l2)/(2*distance)
        height=np.sqrt(np.maximum(0.,l1*l1-along*along))
        knee=h+direction*along[:,None]+projected*height[:,None]
        self.aim(points,rotations,upper,lower,knee)
        self.aim(points,rotations,lower,foot,h+direction*distance[:,None])
        desired=rotation(0,angle)
        correction=np.einsum('nij,nkj->nik',desired,rotations[:,self.index[foot]])
        self.transform(points,rotations,foot,correction)
        desired_toe=rotation(0,angle-bend)
        correction=np.einsum('nij,nkj->nik',desired_toe,rotations[:,self.index[side+'Toes']])
        self.transform(points,rotations,side+'Toes',correction)

    def skin(self,points,rotations,side):
        skin=np.zeros((len(points),len(self.author.sole_rest[side]),3))
        for bone,(indices,positions,weights) in self.author.skin_bindings[side].items():
            index=self.index[bone]
            matrix=rotations[:,index]@self.rest_rotation[index]
            skin[:,indices]+=np.einsum('nij,kj->nki',matrix,positions)+points[:,index,None]*weights[None,:,None]
        return skin

    def evaluate(self,phases,root,torso,arm_angles,targets,foot_angles,*,pelvis_pitch=None,skin_correct=True,return_skin=False):
        points,rotations=self.base(phases,np.asarray(root),np.asarray(torso),pelvis_pitch=pelvis_pitch)
        pole=np.einsum('nij,j->ni',rotations[:,self.index['Hips']],np.array([0.,-1.,0.]))
        for j,(side,sign) in enumerate((('Left',1),('Right',-1))):
            angle,bend=foot_angles[:,j].T
            self.solve_leg(points,rotations,side,targets[:,j],angle,bend,pole)
            if skin_correct:
                floor=np.asarray([self.author.rockers[side].contact(a,b)[0] for a,b in zip(angle,bend)])
                for _ in range(2):
                    skin=self.skin(points,rotations,side)
                    lowest=skin[:,:,2].min(axis=1)
                    total=np.exp(-(skin[:,:,2]-lowest[:,None])/SOLE_SOFTNESS).sum(axis=1)
                    bottom=lowest-SOLE_SOFTNESS*np.log(total)-SOLE_CLEARANCE
                    target=points[:,self.index[side+'Foot']].copy()
                    target[:,2]+=targets[:,j,2]-floor-bottom
                    self.solve_leg(points,rotations,side,target,angle,bend,pole)
        up=unit(points[:,self.index['Neck']]-points[:,self.index['Chest']])
        left=unit(points[:,self.index['LeftUpperArm']]-points[:,self.index['RightUpperArm']])
        forward=unit(np.cross(left,up))
        for j,(side,sign) in enumerate((('Left',1),('Right',-1))):
            theta,elbow=arm_angles[:,j].T
            upper,lower,hand=[side+n for n in ('UpperArm','LowerArm','Hand')]
            l1=np.linalg.norm(points[:,self.index[lower]]-points[:,self.index[upper]],axis=1)
            l2=np.linalg.norm(points[:,self.index[hand]]-points[:,self.index[lower]],axis=1)
            direction=unit(left*(sign*.045)+forward*np.sin(theta)[:,None]-up*np.cos(theta)[:,None])
            self.aim(points,rotations,upper,lower,points[:,self.index[upper]]+direction*l1[:,None])
            direction=unit(left*(sign*.025)+forward*np.sin(theta+elbow)[:,None]-up*np.cos(theta+elbow)[:,None])
            self.aim(points,rotations,lower,hand,points[:,self.index[lower]]+direction*l2[:,None])
        result={'points':points,'rotations':rotations,'positions':{n:points[:,i] for n,i in self.index.items()}}
        # Some original vertices have tiny opposite-leg influences. Observe
        # the final full-body skin, after both legs and the arms are solved.
        if return_skin:result['skin']=[self.skin(points,rotations,side) for side in ('Left','Right')]
        return result
