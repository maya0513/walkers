extends RefCounted
## 髪の揺れ物（SpringBoneSimulator3D）の実行時構築。
## 体GLB・生成レシピ・素材台帳には触れず、読み込み後に髪骨チェーンを
## headの子として追加し、髪メッシュのウェイトの一部を移す。
## 骨格空間は+Zが正面、-Zが後方。髪型は体ごとに決まる:
## ポニーテール（female_adult）は1本、ボブ（female_heavy /
## female_elderly）は後面・左側面・右側面の3本、短髪の男性3体は
## 頭蓋に密着するため対象外（チェーンなし）。

const HAIR_KIND := {
	"female_adult": "ponytail",
	"female_heavy": "bob",
	"female_elderly": "bob",
}
# 髪メッシュのノード名に含まれる髪型名
const HAIR_NODE_KEYS := ["ponytail", "bob"]
# チェーン定義。骨位置はhead骨の静止位置からの相対オフセット（骨格空間）。
const CHAINS := {
	"ponytail": [
		{"name": "hair_ponytail", "stiffness": 1.0, "drag": 0.4,
			"radius": 0.025, "extend": 0.09,
			"offsets": [Vector3(0, 0.075, -0.05), Vector3(0, 0.0, -0.075),
				Vector3(0, -0.09, -0.085), Vector3(0, -0.18, -0.09)]},
	],
	"bob": [
		{"name": "hair_bob_back", "stiffness": 2.0, "drag": 0.6,
			"radius": 0.03, "extend": 0.06,
			"offsets": [Vector3(0, 0.06, -0.07), Vector3(0, -0.02, -0.095),
				Vector3(0, -0.10, -0.09)]},
		{"name": "hair_bob_left", "stiffness": 2.0, "drag": 0.6,
			"radius": 0.03, "extend": 0.06,
			"offsets": [Vector3(0.075, 0.05, -0.01), Vector3(0.09, -0.03, -0.01),
				Vector3(0.088, -0.11, 0.0)]},
		{"name": "hair_bob_right", "stiffness": 2.0, "drag": 0.6,
			"radius": 0.03, "extend": 0.06,
			"offsets": [Vector3(-0.075, 0.05, -0.01), Vector3(-0.09, -0.03, -0.01),
				Vector3(-0.088, -0.11, 0.0)]},
	],
}
# 頂点の揺れ量t（0=頭に固定、1=先端）から髪骨へ移すウェイトの上限割合
const TRANSFER := {"ponytail": 0.85, "bob": 0.8}
# ウェイトを取る既存骨の優先順（背中に乗る拘束としてspine_03は最後に残す）
const DONOR_BONES := ["head", "neck_01", "spine_03"]


## 揺れ物を構築し、{sim, kind, chains: [{name, bones, tip, tip_rest}]} を返す。
## 対象外の体では空のDictionaryを返す。stiffness_scale / drag_override は
## 設定探索用で、通常は1.0 / -1（表の値）を使う。
static func setup(skeleton: Skeleton3D, body_id: String,
		stiffness_scale := 1.0, drag_override := -1.0) -> Dictionary:
	var kind: String = HAIR_KIND.get(body_id, "")
	if kind == "":
		return {}
	var hair_mesh := _find_hair_mesh(skeleton)
	if hair_mesh == null:
		return {}
	var head_idx := skeleton.find_bone("head")
	var head_rest := skeleton.get_bone_global_rest(head_idx)
	var chains: Array = []
	var bind_base := hair_mesh.skin.get_bind_count()
	for chain_def in CHAINS[kind]:
		var bones: Array = []
		var parent := head_idx
		var parent_global := head_rest
		var offsets: Array = chain_def["offsets"]
		for i in offsets.size():
			var bone_name: String = "%s_%d" % [chain_def["name"], i]
			var idx := skeleton.add_bone(bone_name)
			skeleton.set_bone_parent(idx, parent)
			var target: Vector3 = head_rest.origin + offsets[i]
			# SpringBoneは骨のY軸が次の関節方向を向く前提のため、
			# 静止姿勢の基底をその向きに合わせる
			var dir: Vector3 = (offsets[i + 1] - offsets[i]) 					if i + 1 < offsets.size() else Vector3(0, -1, -0.1)
			var basis := _basis_along(dir.normalized())
			var global_rest := Transform3D(basis, target)
			skeleton.set_bone_rest(idx,
					parent_global.affine_inverse() * global_rest)
			bones.append(bone_name)
			parent = idx
			parent_global = global_rest
		chains.append({"name": chain_def["name"], "bones": bones,
			"def": chain_def})
	skeleton.reset_bone_poses()
	_reweight_hair_mesh(skeleton, hair_mesh, kind, chains, bind_base,
			head_rest.origin)
	var sim := _build_simulator(skeleton, chains, stiffness_scale,
			drag_override)
	for chain in chains:
		var tip: String = chain["bones"][-1]
		chain["tip"] = tip
		chain["tip_rest"] = skeleton.get_bone_global_rest(
				skeleton.find_bone(tip)).origin
	return {"sim": sim, "kind": kind, "chains": chains,
			"head_rest": head_rest}


static func _basis_along(y: Vector3) -> Basis:
	var x := y.cross(Vector3(0, 0, -1))
	if x.length() < 0.001:
		x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


static func _find_hair_mesh(skeleton: Skeleton3D) -> MeshInstance3D:
	for child in skeleton.get_children():
		if child is MeshInstance3D:
			for key in HAIR_NODE_KEYS:
				if key in child.name:
					return child
	return null


## 髪メッシュを複製し、頂点ウェイトの一部を髪骨へ移す。
## インポート済みリソースはインスタンス間で共有されるため、複製せずに
## 書き換えると体を切り替えて戻るたびに二重に積み上がる。
static func _reweight_hair_mesh(skeleton: Skeleton3D,
		hair_mesh: MeshInstance3D, kind: String, chains: Array,
		bind_base: int, head_pos: Vector3) -> void:
	var bind_of := {}
	for b in hair_mesh.skin.get_bind_count():
		bind_of[hair_mesh.skin.get_bind_name(b)] = b
	var donor_binds: Array = []
	for bone in DONOR_BONES:
		if bind_of.has(bone):
			donor_binds.append(bind_of[bone])
	# チェーンごとのbind番号の先頭
	var chain_bind_base: Array = []
	var next_bind := bind_base
	for chain in chains:
		chain_bind_base.append(next_bind)
		next_bind += chain["bones"].size()
	var arrays := hair_mesh.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones_arr: PackedInt32Array = arrays[Mesh.ARRAY_BONES].duplicate()
	var weights_arr: PackedFloat32Array = 			arrays[Mesh.ARRAY_WEIGHTS].duplicate()
	for v in verts.size():
		var sway := _vertex_sway(kind, verts[v], head_pos)
		# sway: チェーン番号 -> t（揺れ量）
		if sway.is_empty():
			continue
		var influence := {}
		for k in 4:
			var b := bones_arr[v * 4 + k]
			var w := weights_arr[v * 4 + k]
			if w > 0.0:
				influence[b] = influence.get(b, 0.0) + w
		for chain_idx in sway:
			var t: float = sway[chain_idx]
			var want: float = t * TRANSFER[kind]
			var taken := 0.0
			for donor in donor_binds:
				if taken >= want:
					break
				var have: float = influence.get(donor, 0.0)
				var take := minf(have, want - taken)
				if take > 0.0:
					influence[donor] = have - take
					taken += take
			if taken <= 0.0:
				continue
			# tの位置に応じてチェーン内の隣り合う2骨へ分ける
			var count: int = chains[chain_idx]["bones"].size()
			var pos := clampf(t * count - 0.5, 0.0, count - 1.0)
			var i0 := int(floor(pos))
			var frac := pos - i0
			var b0: int = chain_bind_base[chain_idx] + i0
			influence[b0] = influence.get(b0, 0.0) + taken * (1.0 - frac)
			if i0 + 1 < count and frac > 0.0:
				influence[b0 + 1] = influence.get(b0 + 1, 0.0) + taken * frac
		# 影響骨は4本まで。大きい順に残して再正規化する
		var entries: Array = []
		for b in influence:
			if influence[b] > 0.0001:
				entries.append([b, influence[b]])
		entries.sort_custom(func(a, b): return a[1] > b[1])
		entries = entries.slice(0, 4)
		var total := 0.0
		for e in entries:
			total += e[1]
		for k in 4:
			if k < entries.size():
				bones_arr[v * 4 + k] = entries[k][0]
				weights_arr[v * 4 + k] = entries[k][1] / total
			else:
				bones_arr[v * 4 + k] = 0
				weights_arr[v * 4 + k] = 0.0
	arrays[Mesh.ARRAY_BONES] = bones_arr
	arrays[Mesh.ARRAY_WEIGHTS] = weights_arr
	var new_mesh := ArrayMesh.new()
	new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	new_mesh.surface_set_material(0, hair_mesh.mesh.surface_get_material(0))
	var new_skin := Skin.new()
	for b in hair_mesh.skin.get_bind_count():
		new_skin.add_named_bind(hair_mesh.skin.get_bind_name(b),
				hair_mesh.skin.get_bind_pose(b))
	for chain in chains:
		for bone_name in chain["bones"]:
			var idx := skeleton.find_bone(bone_name)
			new_skin.add_named_bind(bone_name,
					skeleton.get_bone_global_rest(idx).affine_inverse())
	hair_mesh.mesh = new_mesh
	hair_mesh.skin = new_skin


## 頂点位置からチェーンごとの揺れ量tを返す。位置の関数として滑らかにし、
## 毛束の連結成分では決めない（成分単位だと束同士が分離する）。
static func _vertex_sway(kind: String, p: Vector3,
		head_pos: Vector3) -> Dictionary:
	if kind == "ponytail":
		# 束ね位置（head+0.075）より下で、後方かつ中央寄りの頂点だけ
		var bundle_y := head_pos.y + 0.075
		if p.y >= bundle_y or p.z > -0.02:
			return {}
		var t := smoothstep(bundle_y, bundle_y - 0.30, p.y)
		t *= 1.0 - smoothstep(0.035, 0.06, absf(p.x))
		t *= smoothstep(-0.02, -0.05, p.z)
		t = pow(t, 1.5)
		return {0: t} if t > 0.001 else {}
	# bob: 高さでtを決め、方位で後面・側面チェーンへ振り分ける。
	# 前髪（正面）は顔へのめり込みを避けるため弱める。
	var t := 0.65 * smoothstep(head_pos.y + 0.02, head_pos.y - 0.14, p.y)
	if t <= 0.001:
		return {}
	var rel := Vector2(p.x, p.z)
	var r := rel.length()
	if r < 0.02:
		return {}
	var dir := rel / r
	var back_w := pow(maxf(0.0, -dir.y), 2.0)
	var left_w := pow(maxf(0.0, dir.x), 2.0)
	var right_w := pow(maxf(0.0, -dir.x), 2.0)
	var front := maxf(0.0, dir.y)
	t *= 1.0 - 0.85 * front
	t = pow(t / 0.65, 1.5) * 0.65
	var total := back_w + left_w + right_w
	if total <= 0.001:
		return {}
	var out := {}
	var weights := [back_w, left_w, right_w]
	for i in 3:
		var ti: float = t * weights[i] / total
		if ti > 0.001:
			out[i] = ti
	return out


static func _build_simulator(skeleton: Skeleton3D, chains: Array,
		stiffness_scale: float, drag_override: float) -> SpringBoneSimulator3D:
	# コライダーは頭の球と首〜背面上部のカプセルだけに絞る。
	# 静止時に尾が背中へ接するのが正しい姿なので、カプセルは
	# 深いめり込みだけを止める大きさにする。
	var sim := SpringBoneSimulator3D.new()
	sim.name = "HairSpringBone"
	skeleton.add_child(sim)
	# コライダーはシミュレーターの子に置くと全設定に適用される
	var head_col := SpringBoneCollisionSphere3D.new()
	head_col.name = "HairCollisionHead"
	head_col.bone_name = "head"
	head_col.position_offset = Vector3(0, 0.02, 0.02)
	head_col.radius = 0.085
	sim.add_child(head_col)
	var back_col := SpringBoneCollisionCapsule3D.new()
	back_col.name = "HairCollisionBack"
	back_col.bone_name = "spine_03"
	back_col.position_offset = Vector3(0, 0.10, 0.03)
	back_col.radius = 0.07
	back_col.height = 0.30
	sim.add_child(back_col)
	sim.setting_count = chains.size()
	for i in chains.size():
		var chain: Dictionary = chains[i]
		var def: Dictionary = chain["def"]
		sim.set_root_bone_name(i, chain["bones"][0])
		sim.set_end_bone_name(i, chain["bones"][-1])
		sim.set_extend_end_bone(i, true)
		sim.set_end_bone_length(i, def["extend"])
		sim.set_stiffness(i, def["stiffness"] * stiffness_scale)
		sim.set_drag(i, drag_override if drag_override >= 0.0 				else def["drag"])
		sim.set_gravity(i, 0.0)
		sim.set_radius(i, def["radius"])
		# 中心は骨盤。定速移動では静かで、加減速・転換・跳躍で揺れる
		sim.set_center_from(i,
				SpringBoneSimulator3D.CENTER_FROM_BONE)
		sim.set_center_bone_name(i, "pelvis")
	return sim
