class_name LocomotionStrideWarp
extends RefCounted
## Split speed adaptation between cadence and spatial stride. The same scale
## drives the feet and distance clock, so shortening a step cannot add travel.

var spatial_scale: float = 1.0
var phase_rate: float = 0.0
var scale_velocity: float = 0.0

static func warp_swing_height(height: float, spatial: float, swing: float) -> float:
	# Preserve near-floor contact/roll geometry. Integrate a smooth slope change
	# instead of blending heights: its derivative stays positive, so an ascending
	# foot cannot pause or reverse while crossing the transition band.
	const START := .006
	const WIDTH := .014
	if height <= START:
		return height
	var u := clampf((height-START)/WIDTH,0.0,1.0)
	var integral := WIDTH*(pow(u,6)-3.0*pow(u,5)+2.5*pow(u,4))
	integral += maxf(height-START-WIDTH,0.0)
	var reduction := (1.0-sqrt(clampf(spatial,0.0,1.0)))*clampf(swing,0.0,1.0)
	return height-reduction*integral

func reset() -> void:
	spatial_scale = 1.0
	phase_rate = 0.0
	scale_velocity = 0.0

func track_scale(delta: float, target: float, config: LocomotionConfig) -> void:
	if not config.stride_warp_enabled:
		spatial_scale = target
		scale_velocity = 0.0
		return
	# A critically damped scale retains velocity when the target changes.
	var rate := 1.67834699 / maxf(config.stride_half_life,.001)
	var offset := spatial_scale-target
	var slope := scale_velocity+rate*offset
	var attenuation := exp(-rate*maxf(delta,0))
	spatial_scale = target+(offset+slope*delta)*attenuation
	scale_velocity = (scale_velocity-rate*slope*delta)*attenuation
	var bounded := clampf(spatial_scale,minf(config.transition_stride_min,config.stride_min_scale),config.stride_max_scale)
	if bounded != spatial_scale:
		scale_velocity = 0.0
		spatial_scale = bounded

func relax(delta: float, requested_scale: float, config: LocomotionConfig) -> void:
	var target := clampf(requested_scale, .1, 2.0)
	track_scale(delta,target,config)

func update(delta: float, speed: float, stride: float, reference_speed: float, requested_scale: float, config: LocomotionConfig) -> void:
	var distance := maxf(stride, .01)
	var terrain_scale := clampf(requested_scale, .1, 2.0)
	if not config.stride_warp_enabled:
		spatial_scale = terrain_scale
		scale_velocity = 0.0
	else:
		var native_rate := maxf(reference_speed / distance, .01)
		var cadence := clampf(speed / (distance * terrain_scale), native_rate * config.cadence_min_ratio, native_rate * config.cadence_max_ratio)
		var target := clampf(speed / maxf(distance * cadence, .001), config.stride_min_scale, config.stride_max_scale)
		track_scale(delta,target,config)
	phase_rate = maxf(speed, 0.0) / maxf(distance * spatial_scale, .001)
