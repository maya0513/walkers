"""Normal-load sharing with an explicit admissible foot pressure region.

Lift left/right foot polygons into (x,y,left_load_fraction). A vertical slice
at the required COP gives the feasible sharing interval. This is an inverse
contact calculation, not measured plantar pressure or a muscle simulation.
"""
import numpy as np
from scipy.spatial import ConvexHull,QhullError
from refine_support import hull,outside_vector


class NormalLoadSharing:
    def __init__(self,polygons,contacts,nominal):
        self.polygons,self.contacts=polygons,np.asarray(contacts,dtype=bool)
        sums=np.asarray(nominal).sum(axis=1,keepdims=True)
        self.nominal=np.asarray(nominal)/np.maximum(sums,1e-12)
        zero=(sums[:,0]<=1e-12)&self.contacts.any(axis=1)
        self.nominal[zero]=self.contacts[zero]/self.contacts[zero].sum(axis=1,keepdims=True)
        self.planes=[];self.degenerate=[]
        for i,contact in enumerate(self.contacts):
            equation=None
            if contact.all():
                points=np.concatenate((np.c_[polygons[i][0],np.ones(len(polygons[i][0]))],
                                       np.c_[polygons[i][1],np.zeros(len(polygons[i][1]))]))
                try:equation=ConvexHull(points).equations
                except QhullError:self.degenerate.append(i)
            self.planes.append(equation)

    def weights(self,cops):
        result=np.zeros_like(self.nominal)
        for i,contact in enumerate(self.contacts):
            if not contact.any():continue
            if contact.sum()==1:result[i]=contact;continue
            lower,upper=0.,1.;equation=self.planes[i]
            if equation is not None:
                rhs=-(equation[:,:2]@cops[i]+equation[:,3]);coefficient=equation[:,2]
                positive=coefficient>1e-9;negative=coefficient<-1e-9
                if positive.any():upper=min(upper,float((rhs[positive]/coefficient[positive]).min()))
                if negative.any():lower=max(lower,float((rhs[negative]/coefficient[negative]).max()))
                if np.any((abs(coefficient)<=1e-9)&(rhs<-1e-8)):lower=1.;upper=0.
            else:
                left,right=[np.asarray(p).mean(axis=0) for p in self.polygons[i]]
                delta=left-right
                lower=upper=float(np.clip(np.dot(cops[i]-right,delta)/max(np.dot(delta,delta),1e-12),0.,1.))
            if lower<=upper:
                fraction=np.clip(self.nominal[i,0],max(0.,lower),min(1.,upper))
            else:
                # Outside the union: no fraction can make this contact valid.
                # Keep a bounded diagnostic sharing; wrench deficit stays visible.
                fraction=np.clip((lower+upper)/2,0.,1.)
            result[i]=[fraction,1-fraction]
        return result

    def deficits(self,required_wrench,normal_forces):
        result=[]
        for i,forces in enumerate(normal_forces):
            polygon=np.zeros((1,2))
            for j,value in enumerate(forces):
                if value<=1e-10:continue
                points=np.asarray(self.polygons[i][j])*value
                polygon=hull((polygon[:,None]+points[None]).reshape((-1,2)))
            result.append(outside_vector(required_wrench[i],polygon))
        return np.asarray(result)
