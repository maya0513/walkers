class_name LocomotionConfig
extends Resource
## Metres, seconds and radians. One resource per movement style.

@export_group("Movement")
@export var walk_speed: float = 1.4
@export var jog_speed: float = 2.8
@export var acceleration: float = 3.5
@export var braking: float = 4.5
@export var turn_speed: float = 8.5
@export var hard_turn_angle: float = 125.0
@export var max_slope_degrees: float = 25.0
@export var step_height: float = 0.15
@export var floor_snap: float = 0.23
@export_range(0.5, 1.0) var downhill_stride_scale: float = 0.7

@export_group("Grounding")
@export var foot_lock: bool = true
@export var pelvis_limit: float = 0.16
@export var foot_correction_limit: float = 0.26
@export var sole_height: float = 0.075
@export var grounding_speed: float = 16.0
@export var character_height: float = 1.78
@export var use_library_sole_height: bool = true
@export_file("*.json") var sole_samples_file: String = "res://addons/walkers/assets/sole_samples.json"

@export_group("Motion library")
@export var motion_metadata: String = "res://addons/walkers/assets/motions.json"
@export var walk_animation: StringName = &"Walk"
@export var jog_animation: StringName = &"Jog"
## Zero follows the authored clip's speed × duration; positive values override it.
@export var walk_stride_length: float = 0.0
@export var jog_stride_length: float = 0.0
@export var extra_gaits: Array[LocomotionGait] = []

@export_group("Stride warping")
@export var stride_warp_enabled: bool = true
@export_range(0.3, 1.0) var cadence_min_ratio: float = .65
@export_range(1.0, 2.0) var cadence_max_ratio: float = 1.5
@export_range(0.1, 1.0) var stride_min_scale: float = .35
@export_range(1.0, 2.0) var stride_max_scale: float = 1.25
@export_range(0.01, 0.3) var stride_half_life: float = .08
@export_range(0.05, 0.35) var transition_stride_min: float = .08

@export_group("Pose search")
@export var pose_search_enabled: bool = true
## Initial fraction to search in a start/stop clip. Braking time further limits stops.
@export_range(0.0, 0.5) var pose_search_entry_fraction: float = .3

@export_group("Foot trajectories")
@export var inertial_foot_targets: bool = true
@export_range(0.03, 0.3) var foot_inertia_duration: float = .12
@export_range(0.08, 0.35) var foot_release_duration: float = .18

func max_speed() -> float:
	var result := jog_speed
	for gait: LocomotionGait in extra_gaits:
		result = maxf(result, gait.speed)
	return result

func gait_points() -> Array[Dictionary]:
	var result: Array[Dictionary] = [
		{"animation":walk_animation,"speed":walk_speed,"stride":walk_stride_length,"transition":"Walk"},
		{"animation":jog_animation,"speed":jog_speed,"stride":jog_stride_length,"transition":"Jog"}]
	for gait: LocomotionGait in extra_gaits:
		result.append({"animation":gait.animation,"speed":gait.speed,"stride":gait.stride_length,"transition":gait.transition_prefix})
	result.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.speed < b.speed)
	return result

