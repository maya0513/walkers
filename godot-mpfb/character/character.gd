extends CharacterBody3D
## MPFB生成の体をMesh2Motionクリップで動かすキャラクター。
## 入力とカメラは持たず、方向と目標速度だけを受け取る。

const BODY_IDS := ["male_adult", "female_adult", "male_muscular",
		"female_heavy", "female_elderly", "male_slim"]
const BODY_HEIGHTS := {
	"male_adult": 1.75, "female_adult": 1.62, "male_muscular": 1.78,
	"female_heavy": 1.60, "female_elderly": 1.55, "male_slim": 1.80,
}
# クリップの自然速度（基準身長1.75mでの値）。足の前後振れ幅と周期から
# 推定し、評価コースの足滑り計測で裏付ける。
const WALK_SPEED := 1.0
const RUN_SPEED := 2.5
const ACCEL := 3.0
const DECEL := 4.0
const TURN_RATE := deg_to_rad(360.0)

var input_direction := Vector3.ZERO
var target_speed := 0.0
var facing_fixed := false
var crouching := false
var body_id := "female_adult"
var current_clip := ""
var gallery_clip := ""

var _body: Node3D
var _skeleton: Skeleton3D
var _player: AnimationPlayer
var _clips := {}  # name -> {anim, loop, role}
var _gallery_until := -1.0
var _air_time := 0.0
var _jumped := false


func _ready() -> void:
	_load_clips()
	set_body(body_id)


func _load_clips() -> void:
	var text := FileAccess.get_file_as_string("res://assets/manifest.json")
	var manifest: Dictionary = JSON.parse_string(text)
	for entry in manifest["clips"]:
		var scene: PackedScene = load("res://" + "assets/" + entry["file"])
		var inst = scene.instantiate()
		var src: AnimationPlayer = inst.find_child("AnimationPlayer", true, false)
		var anim: Animation = src.get_animation(src.get_animation_list()[0]).duplicate()
		_clips[entry["name"]] = {"anim": anim, "loop": entry["loop"],
				"role": entry["role"]}
		inst.free()


func set_body(id: String) -> void:
	body_id = id
	if _body:
		_body.queue_free()
		_body = null
	var scene: PackedScene = load("res://assets/bodies/%s.glb" % id)
	_body = scene.instantiate()
	# MPFBの体は+Z向きに書き出されるため、Godotの-Z向きへ合わせる
	_body.rotation.y = PI
	add_child(_body)
	_skeleton = _body.find_child("Skeleton3D", true, false)
	var skel_path := String(_body.get_path_to(_skeleton))
	_player = AnimationPlayer.new()
	_body.add_child(_player)
	var lib := AnimationLibrary.new()
	for clip_name in _clips:
		var anim: Animation = _clips[clip_name]["anim"].duplicate()
		for i in anim.get_track_count():
			var p := String(anim.track_get_path(i))
			var bone := p.get_slice(":", 1)
			anim.track_set_path(i, NodePath(skel_path + ":" + bone))
		anim.loop_mode = Animation.LOOP_LINEAR if _clips[clip_name]["loop"] \
				else Animation.LOOP_NONE
		lib.add_animation(clip_name, anim)
	_player.add_animation_library("", lib)
	current_clip = ""
	_play("Idle_Subtle", 0.0)
	var capsule := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if capsule and capsule.shape is CapsuleShape3D:
		var h: float = BODY_HEIGHTS[id]
		(capsule.shape as CapsuleShape3D).height = h * 0.92
		(capsule.shape as CapsuleShape3D).radius = 0.32
		capsule.position.y = h * 0.46


func height_scale() -> float:
	return BODY_HEIGHTS[body_id] / 1.75


func walk_speed() -> float:
	return WALK_SPEED * height_scale()


func run_speed() -> float:
	return RUN_SPEED * height_scale()


func jump() -> void:
	if is_on_floor():
		velocity.y = 3.2
		_jumped = true
		_play("Jump_2", 0.1)


func play_gallery(clip_name: String) -> void:
	if _clips.has(clip_name):
		gallery_clip = clip_name
		_play(clip_name, 0.2)
		_gallery_until = Time.get_ticks_msec() / 1000.0 + _player.current_animation_length


func stop_gallery() -> void:
	gallery_clip = ""
	_gallery_until = -1.0
	current_clip = ""


func ankle_position(side: String) -> Vector3:
	var idx := _skeleton.find_bone("foot_" + side)
	if idx < 0:
		return global_position
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(idx).origin


func actual_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func _play(clip_name: String, blend: float) -> void:
	if current_clip == clip_name and _player.is_playing():
		return
	current_clip = clip_name
	_player.play(clip_name, blend)


func _physics_process(delta: float) -> void:
	var wish := input_direction
	wish.y = 0.0
	if wish.length() > 1.0:
		wish = wish.normalized()
	var target_vel := wish * target_speed
	var horiz := Vector2(velocity.x, velocity.z)
	var target_h := Vector2(target_vel.x, target_vel.z)
	var rate := ACCEL if target_h.length() > horiz.length() else DECEL
	horiz = horiz.move_toward(target_h, rate * delta)
	velocity.x = horiz.x
	velocity.z = horiz.y
	if is_on_floor():
		_air_time = 0.0
		if _jumped:
			_jumped = false
			_play("Land_Three_Point", 0.1)
			_gallery_until = Time.get_ticks_msec() / 1000.0 + 0.5
			gallery_clip = "Land_Three_Point"
		if velocity.y < 0.0:
			velocity.y = -0.5
	else:
		_air_time += delta
		velocity.y -= 9.8 * delta
	floor_snap_length = 0.4
	move_and_slide()
	if not facing_fixed and wish.length() > 0.05:
		var target_yaw := atan2(-wish.x, -wish.z)
		rotation.y = rotate_toward(rotation.y, target_yaw, TURN_RATE * delta)
	_update_animation()


func _update_animation() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if gallery_clip != "" and now < _gallery_until:
		return
	if gallery_clip != "":
		gallery_clip = ""
		current_clip = ""
	var speed := actual_speed()
	_player.speed_scale = 1.0
	if not is_on_floor() and _air_time > 0.25:
		_play("Freefall", 0.2)
	elif crouching and speed < 0.1:
		_play("Zombie_Idle_Crouch", 0.2)
	elif speed < 0.08:
		_play("Idle_Subtle", 0.25)
	elif facing_fixed:
		var local := global_transform.basis.inverse() * velocity
		if absf(local.x) > absf(local.z):
			_play("Strafe_left" if local.x < 0.0 else "Strafe_right", 0.2)
			_player.speed_scale = clampf(speed / walk_speed(), 0.7, 1.4)
		elif local.z > 0.0:
			_play("Walk_Backwards", 0.2)
			_player.speed_scale = clampf(speed / walk_speed(), 0.7, 1.4)
		else:
			_play_locomotion(speed)
	else:
		_play_locomotion(speed)


func _play_locomotion(speed: float) -> void:
	if speed < (walk_speed() + run_speed()) * 0.5:
		_play("Walk_Relaxed", 0.2)
		_player.speed_scale = clampf(speed / walk_speed(), 0.7, 1.4)
	else:
		_play("Run_Female", 0.2)
		_player.speed_scale = clampf(speed / run_speed(), 0.7, 1.4)
