class_name RocketboxCharacter
extends CharacterBody3D
## Rocketboxの体にMesh2Motionクリップをリターゲットして動かすキャラクター。
## 入力とカメラは持たない。デモ側が移動方向・目標速度・向き固定・
## ギャラリー再生を指示する。

const BODIES := {
	"female_adult_07": {"label": "成人女性（普段着）", "visual_y": -0.07, "height": 1.72},
	"male_adult_04": {"label": "成人男性（普段着）", "visual_y": -0.07, "height": 1.80},
	"medical_female_01": {"label": "医療職の女性（職業服）", "visual_y": -0.07, "height": 1.70},
}
const BODY_ORDER := ["female_adult_07", "male_adult_04", "medical_female_01"]
# クリップ名、ファイル名、ループ。tools/selection.jsonと対応する。
const CLIPS := [
	["Idle_Subtle", "idle-subtle", true],
	["Idle_Listening", "idle-listening", true],
	["Walk_Relaxed", "walk-relaxed", true],
	["Walk_Female", "walk-female", true],
	["Run_Female", "run-female", true],
	["Walk_Backwards", "walk-backwards", true],
	["Strafe_Left", "strafe-left", true],
	["Strafe_Right", "strafe-right", true],
	["Jump_2", "jump-2", false],
	["Freefall", "freefall", true],
	["Land_Three_Point", "land-three-point", false],
	["Kneel", "kneel", false],
	["Pick_Up", "pick-up", false],
	["Open_Door", "open-door", false],
	["Rope_Pull", "rope-pull", true],
	["Greeting", "greeting", false],
	["Clapping", "clapping", true],
	["Head_Nod", "head-nod", false],
	["Sit_Ground_Idle", "sit-ground-idle", true],
	["Sitting_Writing", "sitting-writing", true],
	["Sleeping", "sleeping", true],
	["Knock", "knock", false],
	["Throw_Object", "throw-ball", false],
	["Crawl", "crawl", true],
	["Swim_2", "swim-2", true],
	["Climb_Ladder", "climb-ladder", true],
	["Kick_Front", "kick-front", false],
	["Dance_Arm_Pump", "dance-arm-pump", true],
	["Death_B", "death-b", false],
	["Zombie_Rise", "zombie-rise", false],
]
# クリップの自然速度（接地中の足の後退速度から見積もった値）。
const WALK_SPEED := 0.75
const RUN_SPEED := 2.7
const BACK_SPEED := 0.7
const STRAFE_SPEED := 0.7
const ACCEL := 6.0
const DECEL := 8.0
const TURN_RATE := deg_to_rad(360.0)
const GRAVITY := 18.0
const JUMP_VELOCITY := 5.0

var move_direction := Vector3.ZERO  # ワールド空間の水平方向（正規化済みかゼロ）
var target_speed := 0.0
var facing_locked := false
var facing_direction := Vector3(0, 0, -1)
var body_id := "female_adult_07"

var _visual: Node3D
var _body_instance: Node3D
var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _animations: Dictionary = {}
var _current_clip := ""
var _gallery_clip := ""
var _airborne := false
var _fall_speed := 0.0
var _collision: CollisionShape3D


func _ready() -> void:
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(55.0)
	_collision = CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.30
	capsule.height = 1.70
	_collision.shape = capsule
	_collision.position.y = 0.85
	add_child(_collision)
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	_load_animations()
	set_body(body_id)


func _load_animations() -> void:
	for entry in CLIPS:
		var scene: PackedScene = load("res://assets/animations/%s.glb" % entry[1])
		var instance = scene.instantiate()
		var src: AnimationPlayer = instance.get_node("AnimationPlayer")
		for lib_name in src.get_animation_library_list():
			var lib = src.get_animation_library(lib_name)
			for anim_name in lib.get_animation_list():
				var anim: Animation = lib.get_animation(anim_name).duplicate()
				anim.loop_mode = Animation.LOOP_LINEAR if entry[2] else Animation.LOOP_NONE
				for t in range(anim.get_track_count() - 1, -1, -1):
					var p := String(anim.track_get_path(t))
					if p.contains(":Root") or p.contains("_leaf") or anim.track_get_type(t) == Animation.TYPE_SCALE_3D:
						anim.remove_track(t)
				for t in anim.get_track_count():
					var path := String(anim.track_get_path(t))
					if path.begins_with("%GeneralSkeleton"):
						anim.track_set_path(t, NodePath(path.replace("%GeneralSkeleton", "Bip01/GeneralSkeleton")))
				_animations[entry[0]] = anim
		instance.free()


func set_body(id: String) -> void:
	body_id = id
	if _body_instance:
		# 同名スケルトンが残るとアニメーションの宛先が旧体になるため即時破棄する。
		_visual.remove_child(_body_instance)
		_body_instance.free()
	var scene: PackedScene = load("res://assets/bodies/%s.glb" % id)
	_body_instance = scene.instantiate()
	_body_instance.position.y = BODIES[id]["visual_y"]
	# Rocketboxの体は+Z向き。Godotの-Z向きへそろえる。
	_body_instance.rotation.y = PI
	_visual.add_child(_body_instance)
	_skeleton = _body_instance.find_child("GeneralSkeleton", true, false)
	_player = AnimationPlayer.new()
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	_body_instance.add_child(_player)
	var lib := AnimationLibrary.new()
	for clip_name in _animations:
		lib.add_animation(clip_name, _animations[clip_name])
	_player.add_animation_library("", lib)
	_player.animation_finished.connect(_on_animation_finished)
	_current_clip = ""
	_gallery_clip = ""
	_play("Idle_Subtle", 1.0, 0.0)


func body_label() -> String:
	return BODIES[body_id]["label"]


func play_gallery(clip_name: String) -> void:
	_gallery_clip = clip_name
	_play(clip_name, 1.0, 0.25)


func stop_gallery() -> void:
	_gallery_clip = ""
	_current_clip = ""


func is_gallery_playing() -> bool:
	return _gallery_clip != ""


func gallery_clip() -> String:
	return _gallery_clip


func jump() -> void:
	if is_on_floor() and _gallery_clip == "":
		velocity.y = JUMP_VELOCITY
		_play("Jump_2", 1.0, 0.1)
		_gallery_clip = "Jump_2"


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func facing_yaw() -> float:
	return _visual.rotation.y


func ankle_global(left: bool) -> Vector3:
	var bone = _skeleton.find_bone("LeftFoot" if left else "RightFoot")
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(bone).origin


func _on_animation_finished(anim_name: StringName) -> void:
	if String(anim_name) == _gallery_clip:
		_gallery_clip = ""
		_current_clip = ""


func _play(clip_name: String, speed_scale: float, blend: float) -> void:
	if clip_name != _current_clip:
		_player.play(clip_name, blend)
		_current_clip = clip_name
	if absf(_player.speed_scale - speed_scale) > 0.01:
		_player.speed_scale = speed_scale


func _physics_process(delta: float) -> void:
	var was_on_floor := is_on_floor()
	if not was_on_floor:
		velocity.y -= GRAVITY * delta
		_fall_speed = -velocity.y
	elif velocity.y < 0.0:
		velocity.y = -0.5
	var desired := move_direction * target_speed
	if _gallery_clip != "" and _gallery_clip != "Jump_2":
		desired = Vector3.ZERO
	var horizontal := Vector3(velocity.x, 0, velocity.z)
	var rate := ACCEL if desired.length() > horizontal.length() else DECEL
	horizontal = horizontal.move_toward(desired, rate * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	move_and_slide()
	if not was_on_floor and is_on_floor():
		if _gallery_clip == "Jump_2" and _fall_speed > 6.0:
			_gallery_clip = "Land_Three_Point"
			_play("Land_Three_Point", 1.0, 0.1)
		elif _gallery_clip == "Jump_2":
			_gallery_clip = ""
			_current_clip = ""
		_fall_speed = 0.0
	# 向き
	var target_dir := facing_direction if facing_locked else move_direction
	if target_dir.length() > 0.01:
		var target_yaw := atan2(-target_dir.x, -target_dir.z)
		var diff := wrapf(target_yaw - _visual.rotation.y, -PI, PI)
		_visual.rotation.y += clampf(diff, -TURN_RATE * delta, TURN_RATE * delta)


func _update_animation() -> void:
	if _gallery_clip != "":
		return
	var speed := horizontal_speed()
	if not is_on_floor():
		if velocity.y < -3.0:
			_play("Freefall", 1.0, 0.2)
		return
	if speed < 0.08:
		_play("Idle_Subtle", 1.0, 0.25)
		return
	var local := _visual.global_transform.basis.inverse() * Vector3(velocity.x, 0, velocity.z)
	if facing_locked and local.z > speed * 0.5:
		_play("Walk_Backwards", clampf(speed / BACK_SPEED, 0.6, 1.5), 0.2)
	elif facing_locked and absf(local.x) > speed * 0.7:
		_play("Strafe_Left" if local.x < 0.0 else "Strafe_Right",
				clampf(speed / STRAFE_SPEED, 0.6, 1.5), 0.2)
	elif speed < (WALK_SPEED + RUN_SPEED) * 0.5:
		_play("Walk_Relaxed", clampf(speed / WALK_SPEED, 0.6, 1.6), 0.2)
	else:
		_play("Run_Female", clampf(speed / RUN_SPEED, 0.6, 1.4), 0.2)



func _process(_delta: float) -> void:
	_update_animation()
