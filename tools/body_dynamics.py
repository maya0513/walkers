"""Normalised segment mechanics for authoring and independent observations.

Metres, Blender axes (+X left, -Y forward, +Z up), total mass = 1 kg.
Male segment mass/centre fractions: de Leva (1996), doi:10.1016/0021-9290(95)00178-6.
Trunk is one distributed segment from the neck/CERV proxy to paired hip
joint MIDH; fingers belong to the hands. Intrinsic angular momentum uses one
isotropic transverse gyration radius per segment, not the full anisotropic
inertia tensor or a muscle/skeletal dynamics simulation. Axial twisting inertia is not inferred
from joint-centre positions. Reports must retain that limitation.
"""
import numpy as np

GRAVITY = 9.81
MODEL_VERSION = 'cervicale_to_midhip_proxy_v2'
MASS_REFERENCE = 'de Leva 1996 male CERV-to-MIDH mass/centre convention; normalized mass1; proxy geometry and isotropic transverse inertia'
TRUNK_COM_FROM_CERVICALE = .5138
TRUNK_TRANSVERSE_RADIUS = .328


def segments(positions):
    p = {k: np.asarray(v, dtype=float) for k, v in positions.items()}
    result = []
    def add(name, mass, a, b, fraction, radius=.289):
        result.append((name, mass, a+(b-a)*fraction, b-a, radius))
    # De Leva's CERV–MIDH alternative trunk is measured downward from
    # cervicale, not upward from the pelvis animation root. The skeleton's
    # neck origin is the CERV proxy; paired thigh origins give joint MIDH.
    midhip=(p['LeftUpperLeg']+p['RightUpperLeg'])*.5
    add('trunk', .4346, p['Neck'], midhip, TRUNK_COM_FROM_CERVICALE, TRUNK_TRANSVERSE_RADIUS)
    head_a = p['Neck']
    head_b = p['Head']+(p['Head']-p['Neck'])*.9
    add('head_neck', .0694, head_a, head_b, .5002, .303)
    for side in ('Left', 'Right'):
        add(side+'thigh', .1416, p[side+'UpperLeg'], p[side+'LowerLeg'], .4095, .329)
        add(side+'shank', .0433, p[side+'LowerLeg'], p[side+'Foot'], .4459, .251)
        add(side+'foot', .0137, p[side+'Foot'], p[side+'Toes'], .4415, .245)
        add(side+'upperarm', .0271, p[side+'UpperArm'], p[side+'LowerArm'], .5772, .285)
        add(side+'forearm', .0162, p[side+'LowerArm'], p[side+'Hand'], .4574, .276)
        add(side+'hand', .0061, p[side+'Hand'], p.get(side+'MiddleProximal', p[side+'Hand']), .7900, .628)
    return result


def center_of_mass(positions):
    return sum(mass*centre for _, mass, centre, _, _ in segments(positions))


def derivative(values, dt, order=1):
    """Periodic central difference, usable on in-place coordinates."""
    values = np.asarray(values, dtype=float)
    if order == 1:
        return (np.roll(values, -1, axis=0)-np.roll(values, 1, axis=0))/(2*dt)
    if order == 2:
        return (np.roll(values, -1, axis=0)-2*values+np.roll(values, 1, axis=0))/(dt*dt)
    raise ValueError('derivative order must be 1 or 2')


def angular_momentum(positions, dt):
    rows = [segments(p) for p in positions]
    masses = np.array([r[1] for r in rows[0]])
    centres = np.array([[r[2] for r in row] for row in rows])
    axes = np.array([[r[3] for r in row] for row in rows])
    com = (centres*masses[None, :, None]).sum(axis=1)
    relative = centres-com[:, None, :]
    orbital = (np.cross(relative, derivative(relative, dt))*masses[None, :, None]).sum(axis=1)
    lengths = np.linalg.norm(axes, axis=2)
    unit = axes/np.maximum(lengths[:, :, None], 1e-8)
    omega = np.cross(unit, derivative(unit, dt))
    radii = np.array([r[4] for r in rows[0]])
    transverse_inertia = masses[None, :]*(lengths*radii[None, :])**2
    return orbital+(omega*transverse_inertia[:, :, None]).sum(axis=1)


def contact_forces(positions, contact_points, loads, duration, contact_states=None):
    """Forces in body weights, and centroidal residuals in the same units.

    The total translational force is inferred from the *evaluated* CoM. Load
    sharing distributes it only among actual contacts. This does not measure
    ground reaction force; the independent validator checks angular balance,
    unilateral contact, friction and flight rather than accepting this fit.
    """
    dt = duration/len(positions)
    com = np.array([center_of_mass(p) for p in positions])
    acceleration = derivative(com, dt, 2)
    total = acceleration/GRAVITY+np.array([0., 0., 1.])
    loads = np.asarray(loads, dtype=float)
    sums=loads.sum(axis=1,keepdims=True)
    weights = loads/np.maximum(sums, 1e-9)
    if contact_states is not None:
        available=np.asarray(contact_states,dtype=bool)
        if available.shape!=loads.shape:
            raise ValueError('contact_states must match the per-frame/per-foot loads')
        # Instantaneous model load is zero at first touch. A finite-difference
        # acceleration samples an interval around that instant and can already
        # require contact impulse. Zero load is not equivalent to no contact.
        # Only supply this fallback on genuinely touching feet. Preserve any
        # positive nominal load on a floating foot so independent validation
        # can detect, rather than silently redistribute, that modelling error.
        fallback=(sums[:,0]<=1e-8)&available.any(axis=1)
        weights[fallback]=available[fallback]/available[fallback].sum(axis=1,keepdims=True)
    forces = weights[:, :, None]*total[:, None, :]
    momentum = angular_momentum(positions, dt)
    torque = np.cross(np.asarray(contact_points)-com[:, None, :], forces*GRAVITY).sum(axis=1)
    angular_residual = derivative(momentum, dt)-torque
    linear_residual = acceleration+np.array([0., 0., GRAVITY])-forces.sum(axis=1)*GRAVITY
    return forces, linear_residual, angular_residual
