extends SceneTree

const INPUT := "res://source/retargeting/input/"
const STANDARD := {
	"Hips": "pelvis", "Spine": "spine_01", "Chest": "spine_02", "UpperChest": "spine_03",
	"Neck": "neck_01", "Head": "head"
}

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute("res://source/retargeting/maps")
	for source in ["body", "quaternius", "mocap_idle", "mocap_walk", "mocap_jog", "mocap_startwalkl", "mocap_stopwalkl", "mocap_startjogl", "mocap_stopjogl", "mocap_turn90l", "mocap_turn180l"]:
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		assert(doc.append_from_file(INPUT + source + ".glb", state) == OK)
		var scene: Node = doc.generate_scene(state)
		var skeleton: Skeleton3D = scene.find_children("*", "Skeleton3D", true, false)[0]
		var map := BoneMap.new()
		map.profile = SkeletonProfileHumanoid.new()
		var mapping := STANDARD.duplicate()
		mapping["Root"] = "Root" if source == "body" else "root"
		if source.begins_with("quaternius"):
			mapping["Head"] = "Head"
		for side in ["Left", "Right"]:
			var s := "l" if side == "Left" else "r"
			for pair in [["Shoulder", "clavicle"], ["UpperArm", "upperarm"], ["LowerArm", "lowerarm"], ["Hand", "hand"],
				["UpperLeg", "thigh"], ["LowerLeg", "calf"], ["Foot", "foot"], ["Toes", "ball"]]:
				mapping[side + pair[0]] = pair[1] + "_" + s
			for finger in ["Thumb", "Index", "Middle", "Ring", "Little"]:
				var f: String = finger.to_lower() if finger != "Little" else "pinky"
				for i in 3:
					var suffix: String = ["Proximal", "Intermediate", "Distal"][i]
					if finger == "Thumb":
						suffix = ["Metacarpal", "Proximal", "Distal"][i]
					mapping[side + finger + suffix] = "%s_0%d_%s" % [f, i+1, s]
		if source == "kaykit":
			mapping = {"Root": "root", "Hips": "hips", "Spine": "spine", "Chest": "chest", "Head": "head"}
			for side in ["Left", "Right"]:
				var s := "l" if side == "Left" else "r"
				for pair in [["UpperArm", "upperarm"], ["LowerArm", "lowerarm"], ["Hand", "wrist"],
					["UpperLeg", "upperleg"], ["LowerLeg", "lowerleg"], ["Foot", "foot"], ["Toes", "toes"]]:
					mapping[side+pair[0]] = pair[1] + "." + s
		if source.begins_with("mocap_"):
			mapping = {"Hips": "Hips", "Spine": "Chest", "Chest": "Chest2", "UpperChest": "Chest4", "Neck": "Neck", "Head": "Head"}
			for side in ["Left", "Right"]:
				for pair in [["Shoulder", "Collar"], ["UpperArm", "Shoulder"], ["LowerArm", "Elbow"], ["Hand", "Wrist"],
					["UpperLeg", "Hip"], ["LowerLeg", "Knee"], ["Foot", "Ankle"], ["Toes", "Toe"]]:
					mapping[side+pair[0]] = side+pair[1]
		for key: String in mapping:
			assert(skeleton.find_bone(mapping[key]) >= 0, source + ": " + mapping[key])
			map.set_skeleton_bone_name(key, mapping[key])
		var map_path: String = "res://source/retargeting/maps/" + source + ".tres"
		assert(ResourceSaver.save(map, map_path) == OK)
		var settings := {
			"retarget/bone_map": map,
			"retarget/bone_renamer/rename_bones": true,
			"retarget/bone_renamer/unique_node/make_unique": true,
			"retarget/bone_renamer/unique_node/skeleton_name": "GeneralSkeleton",
			"retarget/rest_fixer/apply_node_transforms": true,
			"retarget/rest_fixer/normalize_position_tracks": true,
			"retarget/rest_fixer/retarget_method": 1,
			"retarget/rest_fixer/fix_silhouette/enable": true,
			"retarget/rest_fixer/fix_silhouette/filter": [&"LeftFoot", &"RightFoot", &"LeftToes", &"RightToes"],
			# Godot 4.7.2's 'except' option duplicates removal indices for valid
			# bone tracks. Our inputs contain only TRS tracks; filter on bake.
			"retarget/remove_tracks/except_bone_transform": false,
			"retarget/remove_tracks/unimportant_positions": true,
			"retarget/remove_tracks/unmapped_bones": 1,
		}
		var cfg := ConfigFile.new()
		assert(cfg.load(INPUT + source + ".glb.import") == OK)
		var node_id := "PATH:" + String(scene.get_path_to(skeleton))
		cfg.set_value("params", "_subresources", {"nodes": {node_id: settings}})
		cfg.set_value("params", "animation/import_rest_as_RESET", true)
		cfg.set_value("params", "animation/fps", 60)
		assert(cfg.save(INPUT + source + ".glb.import") == OK)
		print("CONFIGURED ", source, " ", node_id, " ", mapping.size(), " bones")
		scene.free()
	var runtime := ConfigFile.new()
	var path := "res://addons/godot_100style/assets/gray_humanoid.glb.import"
	if runtime.load(path) == OK:
		runtime.set_value("params","animation/fps",60)
		# Preserve the baked samples and exact mirrored curves. The default
		# importer optimizer otherwise removes a few nearly linear keys.
		var runtime_doc := GLTFDocument.new()
		var runtime_state := GLTFState.new()
		assert(runtime_doc.append_from_file("res://addons/godot_100style/assets/gray_humanoid.glb",runtime_state)==OK)
		var runtime_scene := runtime_doc.generate_scene(runtime_state,60.0)
		var runtime_player: AnimationPlayer = runtime_scene.find_children("*","AnimationPlayer",true,false)[0]
		runtime.set_value("params","_subresources",{"nodes":{"PATH:"+String(runtime_scene.get_path_to(runtime_player)):{"optimizer/enabled":false,"compression/enabled":false}}})
		runtime.save(path)
		runtime_scene.free()
	quit()
