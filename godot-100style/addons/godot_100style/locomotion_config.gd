class_name Godot100StyleLocomotionConfig
extends Resource
## Metres, seconds, radians. Native motion speed is the default.
@export_range(0.25, 2.0) var playback_speed: float = 1.0
@export var turn_speed: float = 6.0
## Captured turns play at their original cadence; these caps only slow them.
@export var pivot_angular_speed: float = 15.0
## Native TimeScale slows the captured swing instead of snapping a foot.
@export var turn_foot_speed: float = 6.5
@export_range(0.15, 0.6) var redirect_braking_seconds: float = 0.35
@export var gravity: float = 14.0
@export var max_step_height: float = 0.25
@export var max_slope_degrees: float = 35.0
@export var standing_height: float = 1.78
@export var collision_radius: float = 0.24
@export_flags_3d_physics var ground_mask: int = 1
@export var ik_enabled: bool = true
@export var max_hip_drop: float = 0.30
@export var foot_lock_distance: float = 0.35
