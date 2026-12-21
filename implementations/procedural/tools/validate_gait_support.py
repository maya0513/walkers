"""Independent evaluated-skin/FK checks for grounded walking and jogging.

Run with Blender, e.g. blender -b source/character.blend --python
tools/validate_gait_support.py -- --output reports/gait_support.json.
No trajectory, IK target, authored support point or authoring function is used.
The numeric limits are visual production regression criteria, not a definition
of a medically correct gait. A bent running support knee is expected.
"""
import argparse
import hashlib
import json
import math
import os
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'tools'))
from ankle_articulation import plantarflexion_degrees
SIDES = ('Left', 'Right')
LIMITS = {
    'Walk': {'maximum_support_knee_flexion_degrees': 40.,
             'maximum_passage_knee_flexion_degrees': 20.,
             'total_normal_load_body_weights_min': .5,
             'total_normal_load_body_weights_max': 1.8,
             'minimum_actual_trunk_degrees': -1.25, 'maximum_actual_trunk_degrees': 5.25,
             'maximum_actual_trunk_range_degrees': 4.25, 'maximum_actual_trunk_3d_tilt_degrees': 6.25,
             'maximum_mean_body_lane_offset_m': .015},
    'Jog': {'maximum_support_knee_flexion_degrees': 50.,
            'maximum_passage_knee_flexion_degrees': 38.,
            'maximum_hip_passage_knee_flexion_degrees': 43.,
            'maximum_mean_pelvis_drop_from_idle_m': .035,
            'minimum_recovery_knee_flexion_degrees': 82.,
            'recovery_knee_peak_phase_min': .62,
            'recovery_knee_peak_phase_max': .78,
            'total_normal_load_body_weights_min': -.01,
            'total_normal_load_body_weights_max': 2.8,
            'maximum_knee_flexion_at_contact_relative_cycle_30pct_degrees': 35.,
            'minimum_actual_trunk_degrees': -.25, 'maximum_actual_trunk_degrees': 7.25,
            'maximum_actual_trunk_range_degrees': 4.75, 'maximum_actual_trunk_3d_tilt_degrees': 9.25,
            'maximum_mean_body_lane_offset_m': .015},
    'maximum_geometric_metadata_contact_duration_difference_seconds': 2/60+1e-8,
    'maximum_geometric_metadata_transition_difference_seconds': 1/60+1e-8,
    'maximum_skin_penetration_m': .01,
    'maximum_contact_material_horizontal_drift_m': .02,
    'maximum_force_residual_body_weights_rms': .10,
    'maximum_force_residual_body_weights_max': .20,
    'minimum_normal_contact_force_body_weights': -.01,
    'maximum_flight_contact_force_body_weights': .01,
    'physical_contact_load_threshold_body_weights': .02,
    'maximum_unsupported_contact_force_run_samples': 1,
    'maximum_flight_angular_momentum_rate_body_weight_heights_rms': .02,
    'maximum_flight_angular_momentum_rate_body_weight_heights_max': .04,
    'maximum_contact_wrench_feasibility_error_body_weight_heights_rms': .01,
    'maximum_contact_wrench_feasibility_error_body_weight_heights_max': .025,
    'coefficient_of_friction': .8,
    'maximum_friction_excess_body_weights': .02,
    'support_body_rhythm': {
        'maximum_loading_upward_velocity_mps': .05,
        'maximum_rebound_downward_velocity_mps': .05,
        'minimum_central_normal_load_body_weights': .7,
        'minimum_midpoint_depression_m': .003,
    },
}


def cyclic_runs(mask):
    """All circular true runs, preserving their actual sample indices."""
    n = len(mask)
    if all(mask):
        return [list(range(n))]
    if not any(mask):
        return []
    start = next(i for i, value in enumerate(mask) if not value)
    runs, current = [], []
    for offset in range(1, n+1):
        i = (start+offset) % n
        if mask[i]:
            current.append(i)
        elif current:
            runs.append(current)
            current = []
    if current:
        runs.append(current)
    return runs


def circular_difference(a, b, count):
    return (a-b+count/2) % count-count/2


def convex_hull(points):
    points = sorted(set((float(p[0]), float(p[1])) for p in points))
    if len(points) <= 2:
        return [list(p) for p in points]
    def turn(a, b, c):
        return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
    lower = []
    for point in points:
        while len(lower) >= 2 and turn(lower[-2], lower[-1], point) <= 1e-12:
            lower.pop()
        lower.append(point)
    upper = []
    for point in reversed(points):
        while len(upper) >= 2 and turn(upper[-2], upper[-1], point) <= 1e-12:
            upper.pop()
        upper.append(point)
    return [list(p) for p in lower[:-1]+upper[:-1]]


def distance_to_polygon(point, polygon):
    if not polygon:
        return None
    x, y = point
    if len(polygon) == 1:
        return math.hypot(x-polygon[0][0], y-polygon[0][1])
    inside = len(polygon) >= 3 and all(
        (b[0]-a[0])*(y-a[1])-(b[1]-a[1])*(x-a[0]) >= -1e-10
        for a, b in zip(polygon, polygon[1:]+polygon[:1]))
    if inside:
        return 0.
    distances = []
    for a, b in zip(polygon, polygon[1:]+polygon[:1]):
        dx, dy = b[0]-a[0], b[1]-a[1]
        t = max(0., min(1., ((x-a[0])*dx+(y-a[1])*dy)/max(1e-20, dx*dx+dy*dy)))
        distances.append(math.hypot(x-a[0]-t*dx, y-a[1]-t*dy))
    return min(distances)


def evaluate(metadata):
    rig = bpy.data.objects['Humanoid']
    body = bpy.data.objects['Humanoid_CC0']
    rig['foot_ik_Left'] = rig['foot_ik_Right'] = 0.
    rig['preview_root_motion'] = 0.
    for track in rig.animation_data.nla_tracks:
        track.mute = True
    foot_indices = {
        side: [v.index for v in body.data.vertices if v.co.z < .13 and v.co.x*sign > 0]
        for side, sign in (('Left', 1), ('Right', -1))}
    clips = {}
    for name in ('Walk', 'Jog'):
        info = metadata['clips'][name]
        rig.animation_data.action = bpy.data.actions[name]
        rig.update_tag()
        samples = []
        skin_samples = {side: [] for side in SIDES}
        for frame in range(info['frames']+1):
            bpy.context.scene.frame_set(frame)
            bpy.context.view_layer.update()
            graph = bpy.context.evaluated_depsgraph_get()
            bones = rig.evaluated_get(graph).pose.bones
            positions = {b.name: list(rig.matrix_world @ b.matrix.translation) for b in bones}
            evaluated_body = body.evaluated_get(graph)
            mesh = evaluated_body.to_mesh()
            row = {'frame': frame, 'phase': frame/info['frames'],
                   'time_seconds': frame*info['duration']/info['frames'],
                   'positions': positions, 'feet': {}}
            if 'contact_states' in info:
                row['contact_states'] = info['contact_states'][frame]
            if 'loads' in info:
                if info.get('loads_unit') != 'body_weight':
                    raise ValueError(name+': physical loads require explicit body_weight unit')
                row['loads_body_weights'] = info['loads'][frame]
            if 'forces' in info:
                if info.get('forces_space', metadata.get('forces_space')) != 'godot_world':
                    raise ValueError(name+': unsupported or missing forces_space')
                if info.get('forces_unit') != 'body_weight':
                    raise ValueError(name+': contact forces require explicit body_weight unit')
                row['forces_blender_world_body_weights'] = [
                    [f[0], -f[2], f[1]] for f in info['forces'][frame]]
            for index, side in enumerate(SIDES):
                points = [evaluated_body.matrix_world @ mesh.vertices[i].co for i in foot_indices[side]]
                skin_samples[side].append([tuple(p) for p in points])
                minimum = min(p.z for p in points)
                low = [p for p in points if p.z <= minimum+.0005]
                support = sum(low, Vector())/len(low)
                hip, knee, ankle = [Vector(positions[side+b]) for b in ('UpperLeg', 'LowerLeg', 'Foot')]
                flexion = 180-math.degrees((hip-knee).angle(ankle-knee))
                deformation = {part: np.array(bones[side+part].matrix.to_3x3() @
                    rig.data.bones[side+part].matrix_local.to_3x3().inverted(), dtype=float)
                    for part in ('LowerLeg', 'Foot')}
                row['feet'][side] = {
                    'minimum_skin_height_m': minimum,
                    'support_point_m': list(support),
                    'near_lowest_skin_vertices': len(low),
                    'geometric_contact_polygon_xy_m': convex_hull([p for p in points if p.z <= .002]),
                    'knee_flexion_degrees': flexion,
                    'ankle_plantarflexion_proxy_degrees': float(plantarflexion_degrees(
                        deformation['LowerLeg'], deformation['Foot'])),
                    'hip_ankle_distance_m': (ankle-hip).length,
                    'metadata_contact_weight': info['contacts'][frame][index],
                }
            evaluated_body.to_mesh_clear()
            samples.append(row)
        clips[name] = {'duration_seconds': info['duration'],
                       'frame_intervals': info['frames'], 'samples': samples,
                       'contact_material_drift': {side: material_drift(skin_samples[side][:-1],
                                                                      info['duration']/info['frames'],
                                                                      info['nominal_speed'])
                                                  for side in SIDES}}
    return clips


def material_drift(frames, dt, speed):
    """Track each real skin vertex throughout every circular floor-near streak.

    Points enter and leave support independently while the foot rolls. A rolling
    contact-point change must never be counted as sliding of a material point.
    Add nominal forward root travel before comparing world-space positions.
    """
    maximum, worst, streaks = 0., None, 0
    for vertex in range(len(frames[0])):
        mask = [points[vertex][2] <= .002 for points in frames]
        for indices in cyclic_runs(mask):
            if len(indices) < 2:
                continue
            streaks += 1
            initial = frames[indices[0]][vertex]
            for elapsed, k in enumerate(indices[1:], 1):
                p = frames[k][vertex]
                drift = math.hypot(p[0]-initial[0], p[1]-initial[1]-speed*elapsed*dt)
                if drift > maximum:
                    maximum = drift
                    worst = {'foot_vertex_ordinal': vertex, 'start_frame': indices[0],
                             'frame': k, 'elapsed_seconds': elapsed*dt,
                             'start_height_m': initial[2], 'height_m': p[2]}
    return {'maximum_horizontal_drift_m': maximum, 'worst_streak': worst,
            'measured_contact_streaks': streaks,
            'definition': 'same evaluated skin vertex remains <=2mm from floor; add nominal forward root travel; rolling to another vertex does not reset or move this vertex anchor'}


def passage(rows, supported, side, bone):
    """Interpolate actual forward-axis crossing of the geometric support point.

    The contact point can roll, so this is a geometric observation rather than
    a fixed force-plate COP or a claim that the body is vertically balanced.
    If a crossing is missing, report the nearest sample and mark it explicitly.
    """
    distances = [rows[k]['positions'][bone][1]-rows[k]['feet'][side]['support_point_m'][1]
                 for k in supported]
    crossings = []
    for j in range(len(supported)-1):
        if distances[j] >= 0 > distances[j+1]:
            weight = distances[j]/(distances[j]-distances[j+1])
            a, b = rows[supported[j]], rows[supported[j+1]]
            ka, kb = [r['feet'][side]['knee_flexion_degrees'] for r in (a, b)]
            crossings.append({'frame': supported[j]+weight,
                              'phase': ((supported[j]+weight)/len(rows)) % 1,
                              'knee_flexion_degrees': ka+(kb-ka)*weight,
                              'forward_distance_m': 0., 'interpolated_crossing': True})
    if crossings:
        return crossings[0]
    j = min(range(len(supported)), key=lambda j: abs(distances[j]))
    k = supported[j]
    return {'frame': k, 'phase': k/len(rows),
            'knee_flexion_degrees': rows[k]['feet'][side]['knee_flexion_degrees'],
            'forward_distance_m': distances[j], 'interpolated_crossing': False}


def metrics_for_side(rows, side, dt, tolerance):
    mask = [r['feet'][side]['minimum_skin_height_m'] <= tolerance for r in rows]
    runs = cyclic_runs(mask)
    support = max(runs, key=len) if runs else []
    if not support:
        return {'geometric_contact_samples': 0, 'geometric_contact_runs': []}
    weights = [r['feet'][side]['metadata_contact_weight'] for r in rows]
    comparisons = {}
    for threshold in (.2, .72):
        authored_runs = cyclic_runs([w > threshold for w in weights])
        authored = max(authored_runs, key=len) if authored_runs else []
        comparisons[str(threshold)] = {
            'contact_samples': len(authored),
            'contact_duration_seconds': len(authored)*dt,
            'duration_difference_seconds': (len(support)-len(authored))*dt,
            'landing_difference_seconds': circular_difference(support[0], authored[0], len(rows))*dt if authored else None,
            'release_difference_seconds': circular_difference((support[-1]+1) % len(rows), (authored[-1]+1) % len(rows), len(rows))*dt if authored else None,
        }
    if 'contact_states' in rows[0]:
        side_index = SIDES.index(side)
        state_runs = cyclic_runs([bool(r['contact_states'][side_index]) for r in rows])
        state = max(state_runs, key=len) if state_runs else []
        comparisons['contact_states'] = {
            'contact_samples': len(state), 'contact_duration_seconds': len(state)*dt,
            'duration_difference_seconds': (len(support)-len(state))*dt,
            'landing_difference_seconds': circular_difference(support[0], state[0], len(rows))*dt if state else None,
            'release_difference_seconds': circular_difference((support[-1]+1) % len(rows), (state[-1]+1) % len(rows), len(rows))*dt if state else None,
        }
    if 'loads_body_weights' in rows[0]:
        side_index = SIDES.index(side)
        loaded_runs = cyclic_runs([r['loads_body_weights'][side_index] > LIMITS['physical_contact_load_threshold_body_weights'] for r in rows])
        loaded = max(loaded_runs, key=len) if loaded_runs else []
        comparisons['physical_loads'] = {
            'contact_samples': len(loaded), 'contact_duration_seconds': len(loaded)*dt,
            'duration_difference_seconds': (len(support)-len(loaded))*dt,
            'landing_difference_seconds': circular_difference(support[0], loaded[0], len(rows))*dt if loaded else None,
            'release_difference_seconds': circular_difference((support[-1]+1) % len(rows), (loaded[-1]+1) % len(rows), len(rows))*dt if loaded else None,
        }
    support_rows = [rows[k]['feet'][side] for k in support]
    max_flex_frame = max(support, key=lambda k: rows[k]['feet'][side]['knee_flexion_degrees'])
    sample_30 = support[0]+.30*len(rows)
    i = math.floor(sample_30) % len(rows)
    j = (i+1) % len(rows)
    fraction = sample_30-math.floor(sample_30)
    a, b = rows[i]['feet'][side], rows[j]['feet'][side]
    phase_30 = {'phase_from_geometric_landing': .30,
                'cycle_phase': (sample_30/len(rows)) % 1,
                'frame': sample_30 % len(rows),
                'knee_flexion_degrees': a['knee_flexion_degrees']*(1-fraction)+b['knee_flexion_degrees']*fraction,
                'still_geometrically_supported': (a['minimum_skin_height_m']*(1-fraction)+b['minimum_skin_height_m']*fraction) <= tolerance}
    result = {
        'geometric_contact_samples': len(support),
        'geometric_contact_duration_seconds': len(support)*dt,
        'geometric_contact_runs': runs,
        'support_knee_flexion_min_degrees': min(r['knee_flexion_degrees'] for r in support_rows),
        'support_knee_flexion_max_degrees': max(r['knee_flexion_degrees'] for r in support_rows),
        'maximum_support_knee_frame': max_flex_frame,
        'maximum_support_knee_phase': max_flex_frame/len(rows),
        'maximum_support_knee_elapsed_contact_fraction': support.index(max_flex_frame)/max(1, len(support)-1),
        'support_leg_hip_ankle_distance_min_m': min(r['hip_ankle_distance_m'] for r in support_rows),
        'support_leg_hip_ankle_distance_max_m': max(r['hip_ankle_distance_m'] for r in support_rows),
        'head_support_point_passage': passage(rows, support, side, 'Head'),
        'hip_support_point_passage': passage(rows, support, side, side+'UpperLeg'),
        'contact_relative_cycle_30pct': phase_30,
        'metadata_contact_comparison': comparisons,
    }
    if 'ankle_plantarflexion_proxy_degrees' in support_rows[0]:
        ankle_values = [r['ankle_plantarflexion_proxy_degrees'] for r in support_rows]
        last = support[-1]
        result['supported_ankle_articulation'] = {
            'minimum_plantarflexion_proxy_degrees': min(ankle_values),
            'maximum_plantarflexion_proxy_degrees': max(ankle_values),
            'last_geometric_contact_frame': last,
            'last_geometric_contact_plantarflexion_proxy_degrees': ankle_values[-1],
            'last_geometric_contact_knee_flexion_degrees': support_rows[-1]['knee_flexion_degrees'],
            'descriptive_only': True,
        }
    pelvis = [rows[k]['positions']['Hips'][2] for k in support]
    result['supported_pelvis_height_range_m'] = [min(pelvis), max(pelvis)]
    result['supported_pelvis_minimum_frame'] = support[min(range(len(support)), key=pelvis.__getitem__)]
    result['supported_pelvis_maximum_frame'] = support[max(range(len(support)), key=pelvis.__getitem__)]
    hip_flexion = []
    for row in rows:
        p = {key: Vector(value) for key, value in row['positions'].items()}
        left = (p['LeftUpperLeg']-p['RightUpperLeg']).normalized()
        up = p['Spine']-p['Hips']
        up = (up-left*up.dot(left)).normalized()
        forward = left.cross(up).normalized()
        thigh = p[side+'LowerLeg']-p[side+'UpperLeg']
        hip_flexion.append(math.degrees(math.atan2(thigh.dot(forward), -thigh.dot(up))))
    hip_peak = max(range(len(rows)), key=hip_flexion.__getitem__)
    knee_peak = max(range(len(rows)), key=lambda k: rows[k]['feet'][side]['knee_flexion_degrees'])
    result['cycle_leg_coordination'] = {
        'hip_flexion_definition': 'sagittal thigh direction relative to the evaluated hip/Spine anatomical point frame; Cardan conventions in reference data are not identical',
        'hip_flexion_max_degrees': hip_flexion[hip_peak],
        'hip_flexion_peak_frame': hip_peak,
        'hip_flexion_peak_contact_relative_phase': ((hip_peak-support[0]) % len(rows))/len(rows),
        'knee_flexion_max_degrees': rows[knee_peak]['feet'][side]['knee_flexion_degrees'],
        'knee_flexion_peak_frame': knee_peak,
        'knee_flexion_peak_contact_relative_phase': ((knee_peak-support[0]) % len(rows))/len(rows),
        'hip_peak_after_knee_peak_cycle_fraction': ((hip_peak-knee_peak) % len(rows))/len(rows),
        'swing_knee_flexion_min_degrees': min((row['feet'][side]['knee_flexion_degrees'] for row in rows if row['feet'][side]['minimum_skin_height_m'] > tolerance), default=None),
    }
    if 'loads_body_weights' in rows[0]:
        j = SIDES.index(side)
        peak_load = max(support, key=lambda k: rows[k]['loads_body_weights'][j])
        result['planned_normal_load_peak'] = {
            'frame': peak_load, 'phase': peak_load/len(rows),
            'load_body_weights': rows[peak_load]['loads_body_weights'][j],
            'knee_flexion_degrees': rows[peak_load]['feet'][side]['knee_flexion_degrees'],
            'knee_peak_offset_seconds': circular_difference(max_flex_frame, peak_load, len(rows))*dt,
        }
    return result


def body_style_observations(rows):
    """Actual saved anatomical points; no authored torso compensation angles."""
    hips = np.asarray([row['positions']['Hips'] for row in rows], dtype=float)
    neck = np.asarray([row['positions']['Neck'] for row in rows], dtype=float)
    left = np.asarray([row['positions']['LeftFoot'] for row in rows], dtype=float)
    right = np.asarray([row['positions']['RightFoot'] for row in rows], dtype=float)
    if hips.shape != (len(rows), 3) or not all(np.isfinite(v).all() for v in (hips, neck, left, right)):
        raise ValueError('Missing or nonfinite actual body observations')
    trunk = neck-hips
    if np.any(trunk[:, 2] <= 0):
        raise ValueError('Inverted trunk in authored upright locomotion')
    lean = np.degrees(np.arctan2(-trunk[:, 1], trunk[:, 2]))
    tilt = np.degrees(np.arctan2(np.linalg.norm(trunk[:, :2], axis=1), trunk[:, 2]))
    return {'signed_sagittal_inclination_range_degrees': [float(lean.min()), float(lean.max())],
            'signed_sagittal_inclination_span_degrees': float(np.ptp(lean)),
            'maximum_3d_tilt_degrees': float(tilt.max()),
            'mean_hips_offset_from_paired_ankle_lane_m': float(np.mean(hips[:, 0]-(left[:, 0]+right[:, 0])*.5))}


def check_body_style(name, observation):
    limits = LIMITS[name]
    low, high = observation['signed_sagittal_inclination_range_degrees']
    failures = []
    if low < limits['minimum_actual_trunk_degrees'] or high > limits['maximum_actual_trunk_degrees']:
        failures.append(name+': actual trunk leaves the selected relaxed sagittal range')
    if observation['signed_sagittal_inclination_span_degrees'] > limits['maximum_actual_trunk_range_degrees']:
        failures.append(name+': actual trunk rocks excessively through the cycle')
    if observation['maximum_3d_tilt_degrees'] > limits['maximum_actual_trunk_3d_tilt_degrees']:
        failures.append(name+': actual trunk exceeds the selected 3D inclination')
    if abs(observation['mean_hips_offset_from_paired_ankle_lane_m']) > limits['maximum_mean_body_lane_offset_m']:
        failures.append(name+': body remains biased to one side of its foot lane')
    return failures


def summarize(clips):
    result, failures = {}, []
    for name, clip in clips.items():
        rows = clip['samples'][:-1]
        dt = clip['duration_seconds']/len(rows)
        feet = {side: metrics_for_side(rows, side, dt, .002) for side in SIDES}
        body_style = body_style_observations(rows)
        failures.extend(check_body_style(name, body_style))
        for side, values in feet.items():
            prefix = name+': '+side+': '
            if values['geometric_contact_samples'] < 4:
                failures.append(prefix+'no sustained geometric support')
                continue
            if len(values['geometric_contact_runs']) != 1:
                failures.append(prefix+'one stance is split into separate geometric contacts')
            if values['support_knee_flexion_max_degrees'] > LIMITS[name]['maximum_support_knee_flexion_degrees']:
                failures.append(prefix+'support knee flexion exceeds production absolute limit')
            if name=='Jog':
                recovery=values['cycle_leg_coordination']
                if recovery['knee_flexion_max_degrees']<LIMITS[name]['minimum_recovery_knee_flexion_degrees']:
                    failures.append(prefix+'swing recovery remains too shallow for the authored jog')
                phase=recovery['knee_flexion_peak_contact_relative_phase']
                if not LIMITS[name]['recovery_knee_peak_phase_min']<=phase<=LIMITS[name]['recovery_knee_peak_phase_max']:
                    failures.append(prefix+'swing recovery peak occurs outside the authored time window')
            for passage_name in ('head_support_point_passage', 'hip_support_point_passage'):
                observation = values[passage_name]
                passage_limit=LIMITS[name]['maximum_passage_knee_flexion_degrees']
                if passage_name=='hip_support_point_passage':
                    passage_limit=LIMITS[name].get('maximum_hip_passage_knee_flexion_degrees',passage_limit)
                if not observation['interpolated_crossing']:
                    failures.append(prefix+passage_name+' missing actual forward passage')
                elif observation['knee_flexion_degrees'] > passage_limit:
                    failures.append(prefix+passage_name+' knee flexion exceeds passage limit')
            phase_30 = values['contact_relative_cycle_30pct']
            if name == 'Jog' and phase_30['still_geometrically_supported'] and phase_30['knee_flexion_degrees'] > LIMITS[name]['maximum_knee_flexion_at_contact_relative_cycle_30pct_degrees']:
                failures.append(prefix+'support knee has not extended by contact-relative cycle 30 percent')
            comparisons = values['metadata_contact_comparison']
            # Planned physical load must agree with the skin. States copied
            # from skin afterwards would otherwise pass by construction while
            # the author applies a ground force to an airborne foot.
            failures.extend(check_contact_comparisons(comparisons,prefix))
        penetration = max(0., -min(r['feet'][side]['minimum_skin_height_m'] for r in rows for side in SIDES))
        if penetration > LIMITS['maximum_skin_penetration_m']:
            failures.append(name+': skin penetrates floor by >1cm')
        for side, observation in clip['contact_material_drift'].items():
            if observation['measured_contact_streaks'] < 4:
                failures.append(name+': '+side+': insufficient skin material contact streaks')
            elif observation['maximum_horizontal_drift_m'] > LIMITS['maximum_contact_material_horizontal_drift_m']:
                failures.append(name+': '+side+': actual skin material slides >2cm')
        result[name] = {
            'duration_seconds': clip['duration_seconds'], 'sample_interval_seconds': dt,
            'feet': feet, 'maximum_skin_penetration_m': penetration,
            'actual_body_style': body_style,
            'contact_material_drift': clip['contact_material_drift'],
            'geometric_flight_fraction': sum(all(r['feet'][s]['minimum_skin_height_m'] > .002 for s in SIDES) for r in rows)/len(rows),
            'metadata_flight_fraction_at_0_2': sum(all(r['feet'][s]['metadata_contact_weight'] <= .2 for s in SIDES) for r in rows)/len(rows),
            'sensitivity': {str(tol): {s: metrics_for_side(rows, s, dt, tol) for s in SIDES} for tol in (.001, .003)},
        }
        if name == 'Walk' and result[name]['geometric_flight_fraction'] > 0.:
            failures.append('Walk: both feet leave geometric support during steady walking')
    return result, failures


def check_contact_comparisons(comparisons,prefix=''):
    """Loads and contact flags have independent consumers; validate both."""
    names=[name for name in ('physical_loads','contact_states') if name in comparisons]
    if not names:names=['0.2']
    failures=[]
    for name in names:
        compare=comparisons[name]
        label=prefix+name+': '
        if abs(compare['duration_difference_seconds'])>LIMITS['maximum_geometric_metadata_contact_duration_difference_seconds']:
            failures.append(label+'geometric and metadata support durations disagree')
        for event in ('landing','release'):
            difference=compare[event+'_difference_seconds']
            if difference is None or abs(difference)>LIMITS['maximum_geometric_metadata_transition_difference_seconds']:
                failures.append(label+'geometric and metadata '+event+' disagree')
    return failures


def nonfinite_paths(value,path='input'):
    """NaN comparisons are false; reject nonfinite input before thresholding."""
    result=[]
    if isinstance(value,dict):
        for key,item in value.items():result.extend(nonfinite_paths(item,path+'.'+str(key)))
    elif isinstance(value,(list,tuple,np.ndarray)):
        for i,item in enumerate(value):result.extend(nonfinite_paths(item,path+'.'+str(i)))
    elif isinstance(value,(float,np.floating)) and not math.isfinite(float(value)):
        result.append(path)
    return result


def contact_flight_masks(rows):
    geometric=np.asarray([all(r['feet'][s]['minimum_skin_height_m']>.002 for s in SIDES) for r in rows])
    declared=np.asarray([not any(r['contact_states']) for r in rows]) if 'contact_states' in rows[0] else geometric.copy()
    return declared,geometric


def central_difference(values, dt):
    values = np.asarray(values, dtype=float)
    return (np.roll(values, -1, axis=0)-np.roll(values, 1, axis=0))/(2*dt)


def dynamics_observations(clips, height):
    """Independent finite differences of evaluated FK and modelled mass.

    The mass model is shared to avoid silently comparing different bodies; the
    sampled skin contact and finite-difference residuals are independent of the
    authoring solver. These are model-based mechanics, never measured GRFs.
    """
    from body_dynamics import angular_momentum, center_of_mass
    result = {}
    gravity = 9.81
    for name, clip in clips.items():
        rows = clip['samples'][:-1]
        invalid=nonfinite_paths(rows,name)
        if invalid:raise ValueError('Nonfinite evaluated pose/force/load: '+', '.join(invalid[:5]))
        dt = clip['duration_seconds']/len(rows)
        positions = [r['positions'] for r in rows]
        com = np.asarray([center_of_mass(p) for p in positions], dtype=float)
        velocity = central_difference(com, dt)
        # Use direct second differences rather than differentiating velocity:
        # the latter silently applies a 2-frame stencil and hides rapid changes.
        acceleration = (np.roll(com, -1, axis=0)-2*com+np.roll(com, 1, axis=0))/(dt*dt)
        momentum = np.asarray(angular_momentum(positions, dt), dtype=float)
        momentum_rate = central_difference(momentum, dt)
        required_force = acceleration+np.asarray([0., 0., gravity])
        flight,geometric_flight=contact_flight_masks(rows)
        flight_errors = np.linalg.norm(required_force[flight], axis=1)/gravity
        geometric_flight_errors = np.linalg.norm(required_force[geometric_flight], axis=1)/gravity
        item = {
            'method': 'normalized segment mass model from body_dynamics; actual evaluated FK; centered finite difference; nominal constant forward root translation has zero acceleration',
            'center_of_mass_height_range_m': [float(com[:, 2].min()), float(com[:, 2].max())],
            'center_of_mass_vertical_acceleration_range_mps2': [float(acceleration[:, 2].min()), float(acceleration[:, 2].max())],
            'required_total_normal_force_body_weights_range': [float(required_force[:, 2].min()/gravity), float(required_force[:, 2].max()/gravity)],
            'flight_samples': int(flight.sum()),
            'flight_definition': 'explicit contact states when present, otherwise evaluated skin; zero instantaneous load does not imply flight. Independent skin flight is always also reported.',
            'zero_planned_load_samples': sum(max(r.get('loads_body_weights',[1.,1.]))<=LIMITS['physical_contact_load_threshold_body_weights'] for r in rows),
            'touching_without_planned_load_samples': sum(not geometric_flight[i] and max(r.get('loads_body_weights',[1.,1.]))<=LIMITS['physical_contact_load_threshold_body_weights'] for i,r in enumerate(rows)),
            'flight_ballistic_residual_body_weights_rms': float(np.sqrt(np.mean(flight_errors**2))) if len(flight_errors) else None,
            'flight_ballistic_residual_body_weights_max': float(flight_errors.max()) if len(flight_errors) else None,
            'geometric_flight_samples': int(geometric_flight.sum()),
            'geometric_flight_ballistic_residual_body_weights_rms': float(np.sqrt(np.mean(geometric_flight_errors**2))) if len(geometric_flight_errors) else None,
            'geometric_flight_ballistic_residual_body_weights_max': float(geometric_flight_errors.max()) if len(geometric_flight_errors) else None,
            'flight_angular_momentum_rate_body_weight_heights_rms': float(np.sqrt(np.mean(np.linalg.norm(momentum_rate[flight], axis=1)**2)))/(gravity*height) if flight.any() else None,
            'flight_angular_momentum_rate_body_weight_heights_max': float(np.linalg.norm(momentum_rate[flight], axis=1).max())/(gravity*height) if flight.any() else None,
            'geometric_flight_angular_momentum_rate_body_weight_heights_rms': float(np.sqrt(np.mean(np.linalg.norm(momentum_rate[geometric_flight],axis=1)**2)))/(gravity*height) if geometric_flight.any() else None,
            'geometric_flight_angular_momentum_rate_body_weight_heights_max': float(np.linalg.norm(momentum_rate[geometric_flight],axis=1).max())/(gravity*height) if geometric_flight.any() else None,
            'samples': [{'frame': k, 'phase': k/len(rows), 'com_m': com[k].tolist(),
                         'velocity_mps': velocity[k].tolist(), 'acceleration_mps2': acceleration[k].tolist(),
                         'angular_momentum_per_kg_m2ps': momentum[k].tolist(),
                         'angular_momentum_rate_per_kg_m2ps2': momentum_rate[k].tolist(),
                         'required_contact_force_body_weights': (required_force[k]/gravity).tolist(),
                         'geometric_flight': bool(geometric_flight[k]), 'metadata_flight': bool(flight[k])}
                        for k in range(len(rows))],
        }
        if 'forces_blender_world_body_weights' in rows[0]:
            forces = np.asarray([r['forces_blender_world_body_weights'] for r in rows])*gravity
            total = forces.sum(axis=1)
            force_errors = np.linalg.norm(total-required_force, axis=1)/gravity
            moments = []
            for k, row in enumerate(rows):
                # Metadata COP is deliberately not used; independent actual skin
                # points reveal disagreement between contact solver and display.
                moments.append(sum((np.cross(np.asarray(row['feet'][s]['support_point_m'])-com[k], forces[k, j])
                                    for j, s in enumerate(SIDES)), np.zeros(3)))
            torque_errors = np.linalg.norm(np.asarray(moments)-momentum_rate, axis=1)/(gravity*height)
            loaded = forces[:, :, 2] > .01*gravity
            friction = np.linalg.norm(forces[:, :, :2], axis=2)/np.maximum(forces[:, :, 2], .01*gravity)
            friction_excess=np.maximum(0.,np.linalg.norm(forces[:,:,:2],axis=2)/gravity-
                LIMITS['coefficient_of_friction']*np.maximum(0.,forces[:,:,2]/gravity))
            item.update({
                'force_residual_body_weights_rms': float(np.sqrt(np.mean(force_errors**2))),
                'force_residual_body_weights_max': float(force_errors.max()),
                'centroidal_moment_residual_body_weight_heights_rms': float(np.sqrt(np.mean(torque_errors**2))),
                'centroidal_moment_residual_body_weight_heights_max': float(torque_errors.max()),
                'minimum_normal_load_body_weights': float(forces[:, :, 2].min()/gravity),
                'total_normal_load_body_weights_range': [float(total[:, 2].min()/gravity), float(total[:, 2].max()/gravity)],
                'maximum_required_friction_coefficient_when_loaded': float(friction[loaded].max()) if loaded.any() else None,
                'maximum_friction_excess_body_weights':float(friction_excess.max()),
                'flight_force_max_body_weights': float(np.max(np.linalg.norm(forces[flight], axis=2))/gravity) if flight.any() else None,
            })
            item['unsupported_contact_forces'] = {}
            for j, side in enumerate(SIDES):
                unsupported = [np.linalg.norm(forces[k, j])/gravity > LIMITS['physical_contact_load_threshold_body_weights'] and
                               row['feet'][side]['minimum_skin_height_m'] > .002
                               for k, row in enumerate(rows)]
                runs = cyclic_runs(unsupported)
                item['unsupported_contact_forces'][side] = {
                    'sample_count': int(sum(unsupported)),
                    'longest_run_samples': max(map(len, runs), default=0),
                    'frames': [k for k, value in enumerate(unsupported) if value],
                    'maximum_skin_clearance_m': max((row['feet'][side]['minimum_skin_height_m'] for k, row in enumerate(rows) if unsupported[k]), default=0.),
                }
            if 'loads_body_weights' in rows[0]:
                loads = np.asarray([r['loads_body_weights'] for r in rows])
                load_errors = np.abs(forces[:, :, 2]/gravity-loads)
                item['planned_normal_load_residual_body_weights_rms'] = float(np.sqrt(np.mean(load_errors**2)))
                item['planned_normal_load_residual_body_weights_max'] = float(load_errors.max())
            cop_distances = []
            cop_observations = []
            wrench_errors=[];missing_wrench_samples=[]
            for k, sample in enumerate(item['samples']):
                sample['actual_force_residual_body_weights'] = float(force_errors[k])
                sample['actual_skin_moment_residual_body_weight_heights'] = float(torque_errors[k])
                # Work in force-times-position space. Dividing by near-zero
                # Fz makes COP distances singular; this remains finite at zero.
                target_wrench=np.array([com[k,0]*total[k,2]-com[k,2]*total[k,0]-momentum_rate[k,1],
                                       com[k,1]*total[k,2]-com[k,2]*total[k,1]+momentum_rate[k,0]])/gravity
                force_polygon=[[0.,0.]];missing=False
                for j,side in enumerate(SIDES):
                    normal=forces[k,j,2]/gravity
                    if normal<=1e-8:continue
                    polygon=rows[k]['feet'][side]['geometric_contact_polygon_xy_m']
                    if not polygon:
                        missing=True;break
                    force_polygon=convex_hull([[a[0]+normal*b[0],a[1]+normal*b[1]] for a in force_polygon for b in polygon])
                if missing:
                    missing_wrench_samples.append(k)
                    sample['contact_wrench_feasibility_error_body_weight_heights']=None
                else:
                    error=distance_to_polygon(target_wrench,force_polygon)/height
                    wrench_errors.append(error)
                    sample['contact_wrench_feasibility_error_body_weight_heights']=error
                if total[k, 2] > .02*gravity:
                    required_cop = [com[k, 0]-(momentum_rate[k, 1]+com[k, 2]*total[k, 0])/total[k, 2],
                                    com[k, 1]+(momentum_rate[k, 0]-com[k, 2]*total[k, 1])/total[k, 2]]
                    weighted_polygon = [[0., 0.]]
                    missing_loaded_contact = False
                    for j, side in enumerate(SIDES):
                        ratio = forces[k, j, 2]/total[k, 2]
                        if ratio <= .001:
                            continue
                        polygon = rows[k]['feet'][side]['geometric_contact_polygon_xy_m']
                        if not polygon:
                            missing_loaded_contact = True
                            break
                        weighted_polygon = convex_hull([[a[0]+ratio*b[0], a[1]+ratio*b[1]]
                                                        for a in weighted_polygon for b in polygon])
                    distance = None if missing_loaded_contact else distance_to_polygon(required_cop, weighted_polygon)
                    sample['required_resultant_cop_xy_m'] = [float(v) for v in required_cop]
                    sample['required_cop_distance_to_actual_support_polygon_m'] = distance
                    sample['required_cop_has_loaded_skin_support'] = not missing_loaded_contact
                    if distance is not None:
                        cop_distances.append(distance)
                        cop_observations.append({'frame': k, 'phase': k/len(rows),
                                                 'distance_m': distance, 'normal_force_body_weights': float(total[k, 2]/gravity)})
            item['required_cop_distance_to_actual_support_polygon_max_m'] = max(cop_distances, default=None)
            item['required_cop_distance_to_actual_support_polygon_rms_m'] = math.sqrt(sum(v*v for v in cop_distances)/len(cop_distances)) if cop_distances else None
            item['required_cop_worst_sample'] = max(cop_observations, key=lambda row: row['distance_m'], default=None)
            item['required_cop_force_weighted_distance_rms_m'] = math.sqrt(sum(v['distance_m']**2*v['normal_force_body_weights'] for v in cop_observations)/sum(v['normal_force_body_weights'] for v in cop_observations)) if cop_observations else None
            item['required_cop_definition'] = 'roll/pitch wrench balance gives resultant COP on z=0. Compare with normal-load-weighted Minkowski sum of the actual floor-near skin convex hulls; missing loaded skin is reported separately. No claim of measured pressure, axial-twist completeness or soft-tissue contact area.'
            item['contact_wrench_feasibility_error_body_weight_heights_rms']=math.sqrt(sum(v*v for v in wrench_errors)/len(wrench_errors)) if wrench_errors else None
            item['contact_wrench_feasibility_error_body_weight_heights_max']=max(wrench_errors,default=None)
            item['missing_loaded_skin_wrench_samples']=missing_wrench_samples
            item['contact_wrench_definition']='Distance of required roll/pitch moment numerator to normal-force-weighted actual foot polygons, divided by character height. No COP division at small Fz. Skin-centroid proxy torque is descriptive; any pressure centre inside the contact polygon is admissible. Axial contact twist is not reconstructed.'
        if name == 'Jog':
            item['support_body_rhythm'] = support_body_rhythm(rows, com, dt)
        result[name] = item
    return result


def support_body_rhythm(rows, com, dt):
    """Saved full-body COM against *geometric* contact, no authored clock.

    Separate implementation from the optimizer: observations come from the
    saved deformed skin and independently reconstructed segment centres.
    """
    height = np.asarray(com)[:, 2]
    velocity = (np.roll(height, -1)-np.roll(height, 1))/(2*dt)
    normal = 1+(np.roll(height, -1)-2*height+np.roll(height, 1))/(dt*dt*9.81)
    result = {}
    for side in SIDES:
        runs = cyclic_runs([row['feet'][side]['minimum_skin_height_m'] <= .002 for row in rows])
        contact = max(runs, key=len) if runs else []
        if len(contact) < 4:
            result[side] = {'status': 'missing_contact'}
            continue
        fraction = np.linspace(0., 1., len(contact))
        loading = [frame for frame, t in zip(contact, fraction) if .12 <= t <= .45]
        rebound = [frame for frame, t in zip(contact, fraction) if .62 <= t <= .93]
        central = [frame for frame, t in zip(contact, fraction) if .25 <= t <= .70]
        if not all((loading, rebound, central)):
            result[side] = {'status': 'insufficient_samples'}
            continue
        middle_height = float(np.interp(.5, fraction, height[contact]))
        result[side] = {
            'status': 'observed', 'geometric_contact_frames': contact,
            'maximum_loading_upward_velocity_mps': float(max(velocity[loading])),
            'maximum_rebound_downward_velocity_mps': float(max(-velocity[rebound])),
            'minimum_central_normal_load_body_weights': float(min(normal[central])),
            'touchdown_to_midpoint_descent_m': float(height[contact[0]]-middle_height),
            'midpoint_to_last_contact_ascent_m': float(height[contact[-1]]-middle_height),
            'minimum_com_height_contact_fraction': float(fraction[int(np.argmin(height[contact]))]),
        }
    return result


def check_dynamics(dynamics):
    if not dynamics:return ['no evaluated dynamics clips']
    failures = []
    for name, values in dynamics.items():
        invalid=nonfinite_paths(values,name)
        if invalid:
            failures.append(name+': nonfinite dynamics values: '+', '.join(invalid[:5]))
            continue
        for field in ('force_residual_body_weights_rms','force_residual_body_weights_max',
                      'total_normal_load_body_weights_range','minimum_normal_load_body_weights'):
            if values.get(field) is None:failures.append(name+': missing independent force observation: '+field)
        for definition in ('flight', 'geometric_flight'):
            for metric in ('rms', 'max'):
                value = values.get(definition+'_ballistic_residual_body_weights_'+metric)
                if value is not None and value > LIMITS['maximum_force_residual_body_weights_'+metric]:
                    failures.append(name+': '+definition+' CoM acceleration disagrees with gravity ('+metric+')')
                moment=values.get(definition+'_angular_momentum_rate_body_weight_heights_'+metric)
                if values.get(definition+'_samples',0)>0 and moment is None:
                    failures.append(name+': missing '+definition+' angular-momentum observation ('+metric+')')
                elif moment is not None and moment>LIMITS['maximum_flight_angular_momentum_rate_body_weight_heights_'+metric]:
                    failures.append(name+': '+definition+' angular momentum changes without ground contact ('+metric+')')
        for metric in ('rms', 'max'):
            value = values.get('force_residual_body_weights_'+metric)
            if value is not None and value > LIMITS['maximum_force_residual_body_weights_'+metric]:
                failures.append(name+': evaluated CoM acceleration disagrees with contact force ('+metric+')')
        if values.get('minimum_normal_load_body_weights', 0.) < LIMITS['minimum_normal_contact_force_body_weights']:
            failures.append(name+': contact force pulls the ground')
        if (values.get('flight_force_max_body_weights') or 0.) > LIMITS['maximum_flight_contact_force_body_weights']:
            failures.append(name+': external ground force remains during flight')
        if 'force_residual_body_weights_max' in values:
            for metric in ('rms','max'):
                key='contact_wrench_feasibility_error_body_weight_heights_'+metric
                if values.get(key) is None:failures.append(name+': missing independent contact-wrench feasibility ('+metric+')')
                elif values[key]>LIMITS['maximum_'+key]:
                    failures.append(name+': required contact wrench lies outside actual loaded skin support ('+metric+')')
            excess=values.get('maximum_friction_excess_body_weights')
            if excess is None:failures.append(name+': missing independent friction observation')
            elif excess>LIMITS['maximum_friction_excess_body_weights']:
                failures.append(name+': tangential contact force exceeds the friction cone')
        if name in ('Walk','Jog') and 'total_normal_load_body_weights_range' in values:
            low, high = values['total_normal_load_body_weights_range']
            if low < LIMITS[name]['total_normal_load_body_weights_min']:
                failures.append(name+': normal load falls below the production minimum')
            if high > LIMITS[name]['total_normal_load_body_weights_max']:
                failures.append(name+': normal load exceeds the production maximum')
        for side, observation in values.get('unsupported_contact_forces', {}).items():
            if observation['longest_run_samples'] > LIMITS['maximum_unsupported_contact_force_run_samples']:
                failures.append(name+': '+side+': contact force is applied to an unsupported foot for more than one frame')
        if name == 'Jog':
            limits = LIMITS['support_body_rhythm']
            observations = values.get('support_body_rhythm')
            if not isinstance(observations, dict) or set(observations) != set(SIDES):
                failures.append(name+': missing independent geometric support-body rhythm')
                continue
            for side, observation in observations.items():
                prefix = name+': '+side+': '
                fields = ('maximum_loading_upward_velocity_mps', 'maximum_rebound_downward_velocity_mps',
                          'minimum_central_normal_load_body_weights', 'touchdown_to_midpoint_descent_m',
                          'midpoint_to_last_contact_ascent_m')
                if (not isinstance(observation, dict) or observation.get('status') != 'observed'
                        or any(field not in observation for field in fields)):
                    failures.append(prefix+'missing geometric support-body rhythm observations')
                    continue
                for field in ('maximum_loading_upward_velocity_mps',
                              'maximum_rebound_downward_velocity_mps'):
                    if observation[field] > limits[field]:
                        failures.append(prefix+field+' exceeds contact-relative production limit')
                if observation['minimum_central_normal_load_body_weights'] < limits['minimum_central_normal_load_body_weights']:
                    failures.append(prefix+'central support approaches unsupported fall instead of accepting load')
                if min(observation['touchdown_to_midpoint_descent_m'], observation['midpoint_to_last_contact_ascent_m']) < limits['minimum_midpoint_depression_m']:
                    failures.append(prefix+'COM does not compress then rebound within support')
    return failures


def check_mean_pelvis_drop(samples,metrics,idle_height):
    """Measure saved Action positions against its own evaluated Idle Action."""
    if not math.isfinite(idle_height) or idle_height<=0.:return ['Invalid evaluated Idle pelvis reference']
    failures=[]
    for name,clip in samples.items():
        rows=clip['samples'][:-1]
        heights=[row['positions']['Hips'][2] for row in rows]
        if not heights or not all(math.isfinite(v) for v in heights):
            failures.append(name+': missing or nonfinite evaluated pelvis observations');continue
        mean=sum(heights)/len(heights);drop=idle_height-mean
        metrics[name].update(mean_pelvis_height_m=mean,mean_pelvis_drop_from_idle_m=drop)
        limit=LIMITS[name].get('maximum_mean_pelvis_drop_from_idle_m')
        if limit is not None and drop>limit:
            failures.append(name+': pelvis remains below the authored mean-height limit')
    return failures


def evaluated_idle_height():
    rig=bpy.data.objects['Humanoid']
    previous=rig.animation_data.action;frame=bpy.context.scene.frame_current
    try:
        rig.animation_data.action=bpy.data.actions['Idle']
        bpy.context.scene.frame_set(0);bpy.context.view_layer.update()
        return float((rig.matrix_world@rig.pose.bones['Hips'].matrix).translation.z)
    finally:
        rig.animation_data.action=previous;bpy.context.scene.frame_set(frame)


def main():
    from body_dynamics import MODEL_VERSION
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', type=Path, default=ROOT/'reports/gait_support.json')
    parser.add_argument('--metadata', type=Path, default=ROOT/'addons/walkers/assets/motions.json')
    args = parser.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    blend_digest = hashlib.sha256(Path(bpy.data.filepath).read_bytes()).hexdigest()
    metadata_bytes = args.metadata.read_bytes()
    metadata_digest = hashlib.sha256(metadata_bytes).hexdigest()
    metadata = json.loads(metadata_bytes)
    invalid=nonfinite_paths(metadata,'metadata')
    if invalid:raise ValueError('Nonfinite metadata: '+', '.join(invalid[:5]))
    samples = evaluate(metadata)
    metrics, failures = summarize(samples)
    idle_height=evaluated_idle_height()
    failures.extend(check_mean_pelvis_drop(samples,metrics,idle_height))
    dynamics = dynamics_observations(samples, metadata['height'])
    failures.extend(check_dynamics(dynamics))
    if hashlib.sha256(Path(bpy.data.filepath).read_bytes()).hexdigest() != blend_digest or hashlib.sha256(args.metadata.read_bytes()).hexdigest() != metadata_digest:
        failures.append('generation inputs changed during evaluation; rerun against a stable asset snapshot')
    report = {
        'status': 'fail' if failures else 'pass',
        'measurement_source': {'kind': 'evaluated_Blender_mesh_and_FK', 'blend': Path(bpy.data.filepath).name,
                               'blend_sha256': blend_digest,
                               'metadata_sha256': metadata_digest,
                               'validator_sha256': hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
                               'mass_model_sha256': hashlib.sha256((ROOT/'tools/body_dynamics.py').read_bytes()).hexdigest(),
                               'mass_model_version': MODEL_VERSION},
        'definitions': {'geometric_contact': 'complete lower-foot skin minimum <=2mm; 1mm and 3mm sensitivity also reported',
                        'support_point': 'mean of actual skin vertices within 0.5mm of the instantaneous lowest point; geometric proxy, not measured pressure centre',
                        'passage': 'world forward-axis crossing interpolated between evaluated samples; no metadata phase windows',
                        'ankle_plantarflexion_proxy': 'sagittal tilt of rest-up foot axis in the rest-calibrated shank deformation frame; positive plantarflexion; actual saved bone rotations, not world foot pitch or uncalibrated ankle-to-toe slope; not identical to clinical Cardan definitions; descriptive only',
                        'support_body_rhythm': 'geometric contact-relative COM loading12..45%, rebound62..93%, central normal force25..70%, and endpoint-to-middle depth; selected light-jog production criteria; independent bounds allow small skin/contact timing and float-pose margins, not universal clinical thresholds',
                        'actual_body_style': 'saved Hips-to-Neck inclination in the known authored -Y-forward frame, signed sagittal span and3D tilt; mean Hips offset relative to paired ankle lane, not absolute origin; selected relaxed-character style criteria with0.25deg export margin, not clinical norms',
                        'mean_pelvis_reference': 'evaluated saved Idle Action, rather than an imported rest or metadata target; authored production criterion, not a medical normal range',
                        'contact_timing_tolerance': 'Each geometric-vs-load transition may differ by at most one 60Hz frame. Their duration difference may therefore sum to two frames: geometric touch includes zero/very small load, whereas planned support uses >0.02BW. This does not enlarge either event tolerance.',
                        'limits': 'visual regression limits, not clinical normal ranges; bent running support knees are expected'},
        'acceptance_thresholds': LIMITS, 'evaluated_idle_pelvis_height_m':idle_height,'clips': metrics, 'dynamics': dynamics,
        'sampled_clips': samples, 'failures': failures,
    }
    reference_path = ROOT/'reports/gait_reference_metrics.json'
    if reference_path.exists():
        report['independent_descriptive_reference'] = {
            'report': 'gait_reference_metrics.json',
            'sha256': hashlib.sha256(reference_path.read_bytes()).hexdigest(),
            'use': 'context for production limits only, no source trajectories are imported by this evaluator; hip/head passage differs from a fixed-percent midstance window',
            'interpretation': 'A 50-degree support-knee limit selects a moderate character expression; human individual data can exceed it and this test does not classify health or physical possibility',
            'angle_convention': 'This evaluator uses the geometric 3D hip-knee-ankle included angle; published anatomical/Cardan sagittal angles are descriptive context rather than an identical measurement pipeline',
        }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2)+'\n')
    print('GAIT_SUPPORT', json.dumps({'status': report['status'], 'failures': failures, 'output': str(args.output)}), flush=True)
    os._exit(int(bool(failures)))


if __name__ == '__main__':
    try:
        main()
    except BaseException:
        import traceback
        traceback.print_exc()
        sys.stdout.flush()
        sys.stderr.flush()
        os._exit(1)
