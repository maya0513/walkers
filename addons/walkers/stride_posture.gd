extends SkeletonModifier3D
## A shorter, slower step also uses less pelvis/upper-body excursion. Feet keep
## their authored roll/toe articulation; grounded IK owns their final placement.

var animator: LocomotionAnimator
var config: LocomotionConfig
var neutral: Array[Transform3D] = []
var upper_body: Array[int] = []
var hips: int = -1
var gain: float = 1.0

func setup(driver: LocomotionAnimator, settings: LocomotionConfig) -> void:
	animator = driver
	config = settings
	var skeleton := get_skeleton()
	hips = skeleton.find_bone("Hips")
	for i in range(skeleton.get_bone_count()):
		neutral.append(skeleton.get_bone_pose(i))
		var name := skeleton.get_bone_name(i)
		if name not in ["Root", "Hips", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes", "RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes"]:
			upper_body.append(i)

func reset() -> void:
	gain = 1.0

func _process_modification_with_delta(delta: float) -> void:
	if not is_instance_valid(animator) or hips < 0:
		return
	var target := 1.0
	if config.stride_warp_enabled and animator.state != &"Idle":
		target = minf(animator.effective_stride_scale, 1.0)
	var weight := 1.0 - exp(-log(2.0) * maxf(delta, 0.0) / maxf(config.stride_half_life, .001))
	gain = lerpf(gain, target, weight)
	if gain > .99999:
		return
	var skeleton := get_skeleton()
	var pose := skeleton.get_bone_pose(hips)
	pose.origin.y = lerpf(neutral[hips].origin.y, pose.origin.y, gain)
	skeleton.set_bone_pose(hips, pose)
	var upper_gain := .5 + .5 * gain
	for bone in upper_body:
		skeleton.set_bone_pose(bone, neutral[bone].interpolate_with(skeleton.get_bone_pose(bone), upper_gain))
