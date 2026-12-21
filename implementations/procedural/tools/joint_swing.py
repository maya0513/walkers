"""Contact-constrained swing in leg coordinates, before Cartesian FK.

The hip-to-ankle ray and knee flexion are interpolated together. Cartesian
interpolation between reachable ankle keys need not stay inside the leg's
reach sphere, especially when the pelvis moves during terminal swing.
This module does not read motion-capture data or alter the support pelvis.
"""
from __future__ import annotations

import numpy as np
from scipy.interpolate import BPoly, BSpline, PchipInterpolator, PPoly, make_interp_spline


def minimum_jerk_coordinates(times,values,endpoint_jets):
    """Variational quintic spline through poses with fixed contact C2 jets.

    Free interior velocities/accelerations give C4 joins and minimum integrated
    squared jerk. This does not impose per-key zero velocities or bound extrema;
    the whole-body solver must still enforce geometry and temporal constraints.
    """
    times=np.asarray(times,dtype=float);values=np.asarray(values,dtype=float)
    jets=np.asarray(endpoint_jets,dtype=float)
    if (times.ndim!=1 or len(times)<3 or times[0]!=0. or times[-1]!=1.
            or not (np.diff(times)>0).all() or values.shape!=(len(times),2) or jets.shape!=(2,3,2)
            or not np.isfinite(times).all() or not np.isfinite(values).all() or not np.isfinite(jets).all()
            or not np.allclose(jets[:,0],values[[0,-1]],rtol=0.,atol=1e-12)):
        raise ValueError('Invalid minimum-jerk poses or contact jets')
    spline=make_interp_spline(times,values,k=5,bc_type=(
        [(1,jets[0,1]),(2,jets[0,2])],[(1,jets[1,1]),(2,jets[1,2])]))
    coefficients=[]
    for axis in range(2):
        power=PPoly.from_spline((spline.t,spline.c[:,axis],spline.k))
        positive=np.diff(power.x)>0.
        knots=np.r_[power.x[:-1][positive],power.x[-1]]
        coefficients.append(BPoly.from_power_basis(PPoly(power.c[:,positive],knots)).c)
    return BPoly(np.stack(coefficients,axis=2),knots)


def leg_coordinates(ankle, hip, upper, lower):
    delta = np.asarray(ankle, dtype=float)-np.asarray(hip, dtype=float)
    cosine = (np.dot(delta, delta)-upper*upper-lower*lower)/(2*upper*lower)
    if not np.isfinite(cosine) or abs(cosine)>1+1e-5:
        raise ValueError('Contact endpoint is outside the leg reach range')
    # Only the inverse-trigonometric roundoff domain is clipped.
    return np.array([np.arctan2(-delta[1], -delta[2]),
                     np.arccos(np.clip(cosine, -1., 1.))])


def ankle_from_leg(coordinates, hip, lateral, upper, lower):
    theta, knee = coordinates
    hip = np.asarray(hip, dtype=float)
    radius2 = upper*upper+lower*lower+2*upper*lower*np.cos(knee)
    sagittal2 = radius2-(float(lateral)-hip[0])**2
    if sagittal2 <= 0:
        raise ValueError('Swing leg cannot reach its lateral plane')
    radius = np.sqrt(sagittal2)
    return np.array([lateral, hip[1]-radius*np.sin(theta), hip[2]-radius*np.cos(theta)])


def endpoint_jet(function, endpoint, direction, step=.001):
    """One-sided fourth-order fit; parameter derivatives, not seconds."""
    offsets=direction*np.arange(6)*step
    values=np.asarray([function(endpoint+x) for x in offsets])
    # Fit on a unit-sized independent variable to avoid ill-conditioned tiny
    # powers, then restore derivatives to the original parameter.
    coefficients=np.polynomial.polynomial.polyfit(offsets/step, values, 4)
    return [values[0], coefficients[1]/step, 2*coefficients[2]/step**2]


def bounded_coordinates(times, guide, endpoint_jets, minimum_knee_degrees):
    """C2 end jets + globally bounded knee via the B-spline convex hull.

    A hard bound on every control coefficient holds between collocation
    samples too. Contact jets are fixed; no framewise angle clamp is used.
    """
    from periodic_support import quadratic_program
    degree=5
    jets=np.asarray(endpoint_jets).reshape((6,2))
    if not np.isfinite(jets).all():raise ValueError('Non-finite contact endpoint jets')
    endpoint_min=np.degrees(jets[[0,3],1]).min()
    bound=np.radians(max(0.,min(minimum_knee_degrees,endpoint_min-.5)))
    # Topology must not change when a root moves by fractions of a millimetre.
    # Adding progressively smaller end spans hid incompatible contact jets.
    count=48
    nodes=.5-.5*np.cos(np.pi*np.linspace(0,1,count-degree+1))
    knots=np.r_[np.zeros(degree+1),nodes[1:-1],np.ones(degree+1)]
    basis=BSpline(knots,np.eye(count),degree)
    endpoint=np.asarray([basis(u,order) for u in (0.,1.) for order in range(3)])
    fixed=np.r_[np.arange(3),np.arange(count-3,count)]
    fixed_values=np.linalg.solve(endpoint[:,fixed],jets)
    if fixed_values[:,1].min()<bound or fixed_values[:,1].max()>np.radians(135.):
        raise ValueError('Contact knee jets incompatible with swing bound; repair contact/body timing')
    free=np.arange(3,count-3)
    from swing_trajectory import _quadrature
    # Squared quintic values have degree10; squared third derivatives degree4.
    # Gauss6/Gauss3 are exact within each merged polynomial span.
    quadrature,value_weights=_quadrature(np.unique(np.r_[nodes,times]),6)
    jerk_times,jerk_weights=_quadrature(nodes,3)
    b=basis(quadrature);d3=basis(jerk_times,3)
    objective=b.T@(value_weights[:,None]*b)+1e-9*d3.T@(jerk_weights[:,None]*d3)+np.eye(count)*1e-10
    coefficients=[]
    for axis in range(2):
        matrix=np.vstack((np.eye(len(free)),basis(times[1:-1])[:,free]))
        lower_bound=np.full(len(free),bound if axis==1 else -np.pi)
        upper_bound=np.full(len(free),np.radians(135.) if axis==1 else np.pi)
        keys=guide(np.asarray(times[1:-1]))[:,axis]-basis(times[1:-1])[:,fixed]@fixed_values[:,axis]
        tolerance=np.radians(1.)
        lo=np.r_[lower_bound,keys-tolerance]
        hi=np.r_[upper_bound,keys+tolerance]
        linear=-b.T@(value_weights*guide(quadrature)[:,axis])
        linear=linear[free]+objective[np.ix_(free,fixed)]@fixed_values[:,axis]
        variables,_=quadratic_program(objective[np.ix_(free,free)],linear,matrix,lo,hi)
        c=np.empty(count);c[fixed]=fixed_values[:,axis];c[free]=variables
        coefficients.append(c)
    return BSpline(knots,np.stack(coefficients,axis=1),degree),float(np.degrees(bound))


class JointSwing:
    def __init__(self, times, coordinates, endpoint_jets, hip_curve, lateral, upper, lower, minimum_knee_degrees=12.):
        self.x=np.asarray(times, dtype=float)
        coordinates=np.asarray(coordinates, dtype=float)
        if (len(self.x)<3 or self.x[0]!=0 or self.x[-1]!=1 or np.any(np.diff(self.x)<=0)
                or coordinates.shape!=(len(self.x),2) or not np.isfinite(coordinates).all()
                or min(upper,lower)<=0):
            raise ValueError('Invalid swing keys or leg lengths')
        slopes=PchipInterpolator(self.x, coordinates).derivative()(self.x)
        jets=[[value, slope, np.zeros(2)] for value,slope in zip(coordinates,slopes)]
        jets[0],jets[-1]=endpoint_jets
        guide=BPoly.from_derivatives(self.x, jets)
        self.coordinates,self.knee_bound_degrees=bounded_coordinates(self.x,guide,endpoint_jets,minimum_knee_degrees)
        self.hip_curve,self.lateral,self.upper,self.lower=hip_curve,float(lateral),upper,lower
        samples=self.coordinates(np.linspace(0,1,1001))
        if not np.isfinite(samples).all() or samples[:,1].min() < -1e-6 or samples[:,1].max() >= np.pi:
            raise ValueError('Contact endpoint jets produce an invalid swing knee; change contact/body timing rather than clamp IK')
        self.minimum_knee_degrees=float(np.degrees(samples[:,1].min()))

    def __call__(self,u):
        u=float(u)
        return ankle_from_leg(self.coordinates(u),self.hip_curve(u),self.lateral,self.upper,self.lower)
