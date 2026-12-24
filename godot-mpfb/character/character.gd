extends CharacterBody3D
## MPFB生成の体をMesh2Motionクリップで動かすキャラクター。
## 入力とカメラは持たず、方向と目標速度だけを受け取る。

const HairSway := preload("res://character/hair_sway.gd")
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
var _src_rest := {}  # クリップ側骨格の静止姿勢（骨名 -> 全域Basis）
var _src_rest_pos := {}  # クリップ側骨格の静止位置（骨名 -> Vector3）
var _src_rest_local := {}  # クリップ側骨格のローカル静止回転（骨名 -> Quaternion）
## 静止姿勢差補正の方式。"off" は直接適用、"absolute" はクリップ側の
## ローカル回転に合わせる、"twist" は骨軸まわりのねじれだけを補正する。
var rest_fix_mode := "twist"
## 髪の揺れ物。通常起動では有効、入力再生・代表カット・ギャラリーでは
## ベースラインを変えないため無効にする（demo側で設定する）。
var hair_sway_enabled := true
var hair_stiffness_scale := 1.0
var hair_drag_override := -1.0
var _hair := {}
var _twist_q := {}  # 骨名 -> ねじれ補正クォータニオン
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
		if _src_rest.is_empty():
			var src_skel: Skeleton3D = inst.find_child("Skeleton3D", true, false)
			for bi in src_skel.get_bone_count():
				var bname := src_skel.get_bone_name(bi)
				_src_rest[bname] = src_skel.get_bone_global_rest(bi).basis.orthonormalized()
				_src_rest_pos[bname] = src_skel.get_bone_global_rest(bi).origin
				_src_rest_local[bname] = Quaternion(
						src_skel.get_bone_rest(bi).basis.orthonormalized())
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
	_hair = {}
	if hair_sway_enabled:
		_hair = HairSway.setup(_skeleton, id, hair_stiffness_scale,
				hair_drag_override)
	_compute_rest_fix()
	var skel_path := String(_body.get_path_to(_skeleton))
	_player = AnimationPlayer.new()
	_body.add_child(_player)
	var lib := AnimationLibrary.new()
	for clip_name in _clips:
		var anim: Animation = _clips[clip_name]["anim"].duplicate()
		var rotated := {}
		for i in range(anim.get_track_count() - 1, -1, -1):
			var p := String(anim.track_get_path(i))
			var bone := p.get_slice(":", 1)
			if rest_fix_mode != "off" and _skeleton.find_bone(bone) < 0:
				# 体に無い骨（root、leaf骨）へのトラックは適用先が無い
				anim.remove_track(i)
				continue
			anim.track_set_path(i, NodePath(skel_path + ":" + bone))
			if anim.track_get_type(i) == Animation.TYPE_ROTATION_3D:
				rotated[bone] = true
			if rest_fix_mode != "off":
				_fix_track(anim, i, bone)
		if rest_fix_mode != "off":
			_add_missing_rotation_tracks(anim, skel_path, rotated)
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
	reset_hair_sway()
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


# --- 静止姿勢差の計測用 -------------------------------------------------------

## 体側の静止姿勢（骨格空間での全域Basis）。無い骨は空のBasisを返す。
func body_rest_basis(bone: String) -> Basis:
	var idx := _skeleton.find_bone(bone)
	if idx < 0:
		return Basis()
	return _skeleton.get_bone_global_rest(idx).basis.orthonormalized()


## クリップ側骨格の静止姿勢（骨格空間での全域Basis）。
func source_rest_basis(bone: String) -> Basis:
	return _src_rest.get(bone, Basis())


func body_rest_position(bone: String) -> Vector3:
	var idx := _skeleton.find_bone(bone)
	if idx < 0:
		return Vector3.ZERO
	return _skeleton.get_bone_global_rest(idx).origin


func source_rest_position(bone: String) -> Vector3:
	return _src_rest_pos.get(bone, Vector3.ZERO)


## クリップを指定位相（0〜1）で止め、骨位置をキャラクター局所座標で返す。
func sample_bone_position(clip_name: String, phase: float, bone: String) -> Vector3:
	_player.play(clip_name)
	_player.seek(phase * _player.current_animation_length, true)
	_skeleton.force_update_all_bone_transforms()
	var idx := _skeleton.find_bone(bone)
	if idx < 0:
		return Vector3.ZERO
	var world := _skeleton.global_transform * _skeleton.get_bone_global_pose(idx).origin
	return global_transform.affine_inverse() * world


# --- 静止姿勢差補正 -----------------------------------------------------------
# 体の静止姿勢（Aポーズ寄り、骨ロールがクリップ側と違う）とクリップ側
# 骨格の静止姿勢（Tポーズ）の差が、直接適用では腕の後方伸展や肉の
# ねじれとして出る。読み込み時にアニメーションキーへ補正を焼き込む。

func _compute_rest_fix() -> void:
	_twist_q.clear()
	for bi in _skeleton.get_bone_count():
		var bone := _skeleton.get_bone_name(bi)
		if not _src_rest.has(bone):
			continue
		var gb: Basis = _skeleton.get_bone_global_rest(bi).basis.orthonormalized()
		var gc: Basis = _src_rest[bone]
		var align := Basis(Quaternion(gb.y.normalized(), gc.y.normalized()))
		var residual := (align * gb).inverse() * gc
		var twist := atan2(residual.z.x, residual.x.x)
		_twist_q[bone] = Quaternion(Vector3.UP, -twist)


func _fix_track(anim: Animation, track: int, bone: String) -> void:
	if anim.track_get_type(track) != Animation.TYPE_ROTATION_3D:
		return
	if rest_fix_mode == "absolute":
		# キーはクリップ側のローカル回転そのものなので、そのまま使う。
		# 差が出るのは回転トラックが無い骨（体の静止回転が残る）だけ。
		return
	# twist: 全域姿勢が G * Q_bone になるようローカルキーを直す
	var idx := _skeleton.find_bone(bone)
	var parent := _skeleton.get_bone_parent(idx)
	var q_parent := Quaternion.IDENTITY
	if parent >= 0:
		q_parent = _twist_q.get(_skeleton.get_bone_name(parent),
				Quaternion.IDENTITY)
	var q_bone: Quaternion = _twist_q.get(bone, Quaternion.IDENTITY)
	for k in anim.track_get_key_count(track):
		var pose: Quaternion = anim.track_get_key_value(track, k)
		var fixed := q_parent.inverse() * pose * q_bone
		anim.track_set_key_value(track, k, fixed.normalized())


## 回転トラックが無い骨へ、クリップ側の静止回転のトラックを足す。
## 取り込み時に不変トラックが除去されるため、直接適用ではその骨だけ
## 体の静止回転が残り、鎖骨や脊柱で腕・胴体の向きがずれる。
func _add_missing_rotation_tracks(anim: Animation, skel_path: String,
		rotated: Dictionary) -> void:
	for bi in _skeleton.get_bone_count():
		var bone := _skeleton.get_bone_name(bi)
		if rotated.has(bone) or not _src_rest_local.has(bone):
			continue
		var value: Quaternion = _src_rest_local[bone]
		if rest_fix_mode == "twist":
			var parent := _skeleton.get_bone_parent(bi)
			var q_parent := Quaternion.IDENTITY
			if parent >= 0:
				q_parent = _twist_q.get(_skeleton.get_bone_name(parent),
						Quaternion.IDENTITY)
			var q_bone: Quaternion = _twist_q.get(bone, Quaternion.IDENTITY)
			value = q_parent.inverse() * value * q_bone
		var track := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(track, NodePath(skel_path + ":" + bone))
		anim.rotation_track_insert_key(track, 0.0, value.normalized())


# --- 髪の揺れ物 ---------------------------------------------------------------

func has_hair_sway() -> bool:
	return not _hair.is_empty()


func set_hair_sway_active(on: bool) -> void:
	if _hair.is_empty():
		return
	var sim: SpringBoneSimulator3D = _hair["sim"]
	sim.active = on
	if on:
		sim.reset()


func reset_hair_sway() -> void:
	if not _hair.is_empty():
		(_hair["sim"] as SpringBoneSimulator3D).reset()
