extends SceneTree
var actor: Godot100StyleCharacter
var stage: Node3D
var failures: Array[String] = []
var results: Dictionary = {}
var case_name := ""
var metrics: Dictionary = {}
var _last_support: Dictionary = {}
var _skin_points: Dictionary = {}
var _skin: Skin
func _initialize() -> void:
    call_deferred("run")
func ticks(count: int, direction:=Vector3.ZERO, jogging:=false) -> void:
    for i in count:
        actor.set_move_input(direction,jogging)
        await physics_frame
        if case_name != "":
            for leg: Dictionary in actor.grounding.legs:
                if not actor.grounded or actor.grounding._contact_weight(leg.side)<.5:
                    _last_support.erase(leg.side)
func travel_until(direction:Vector3, target_z:float, max_ticks:int=900) -> void:
    for i in max_ticks:
        actor.set_move_input(direction)
        await physics_frame
        for leg:Dictionary in actor.grounding.legs:
            if not actor.grounded or actor.grounding._contact_weight(leg.side)<.5:
                _last_support.erase(leg.side)
        if (direction.z<0 and actor.position.z<=target_z) or (direction.z>0 and actor.position.z>=target_z):
            break
func check(name:String, ok:bool, details:Variant=null) -> void:
    results[name]={"pass":ok,"details":details}
    if not ok:
        failures.append(name)
        print("FAIL ",name," ",details)
    else:
        print("PASS ",name)
func place(position:Vector3,direction:=Vector3(0,0,1)) -> void:
    actor.teleport(position)
    actor.visual.rotation.y=atan2(direction.x,direction.z)
func resume_case(name:String) -> void:
    case_name=name
    metrics={"max_penetration_m":0.,"max_support_slip_m":0.,"support_samples":0,"skin_vertices":0}
    _last_support.clear()
func begin_case(name:String,position:Vector3,direction:=Vector3(0,0,1)) -> void:
    resume_case(name)
    place(position,direction)
func end_case() -> void:
    results[case_name+"_contact"]=metrics.duplicate(true)
    print("CONTACT ",case_name," ",JSON.stringify(metrics))
    case_name=""
func run() -> void:
    # Exercise the actual startup input adapter, not just actor methods.
    var demo:Node3D=load("res://demo/main.tscn").instantiate()
    root.add_child(demo)
    actor=demo.actor
    await ticks(15)
    check("startup_idle",actor.state==&"Idle")
    var hips_local:Vector3=actor.skeleton.get_bone_global_pose(actor.skeleton.find_bone("Hips")).origin
    check("idle_aligned_with_collision",Vector2(hips_local.x,hips_local.z).length()<.06,hips_local)
    check("startup_help_hidden",not demo.help_panel.visible)
    var initial:=actor.position
    Input.action_press("move_forward")
    for i in 120:await physics_frame
    Input.action_release("move_forward")
    check("startup_wasd_moves_without_mode_selection",actor.position.distance_to(initial)>.5,actor.position)
    check("arrow_binding",InputMap.action_get_events("move_forward").size()==2)
    demo.queue_free()
    await physics_frame
    stage=Node3D.new()
    stage.set_script(load("res://demo/stage.gd"))
    root.add_child(stage)
    actor=load("res://addons/godot_100style/gray_humanoid.tscn").instantiate()
    root.add_child(actor)
    _prepare_skin_points()
    actor.skeleton.skeleton_updated.connect(_sample_feet)
    await ticks(20)
    check("15_clips",actor.motion_data.clips.size()==15,actor.animation_player.get_animation_list())
    check("53_bones",actor.skeleton.get_bone_count()==53)
    var walk_animation:=actor.animation_player.get_animation("Walk")
    var dense_keys:=0
    for track in walk_animation.get_track_count():
        if walk_animation.track_get_type(track)==Animation.TYPE_ROTATION_3D and walk_animation.track_get_path(track).get_concatenated_subnames()=="LeftFoot":
            dense_keys=walk_animation.track_get_key_count(track)
    check("runtime_import_60fps",dense_keys>=roundi(walk_animation.length*60),dense_keys)
    check("native_root_motion_track",actor.animation_tree.root_motion_track.get_concatenated_subnames()=="Root")
    check("native_playback_speed",actor.config.playback_speed==1.)
    check("excluded_actions_removed",not actor.has_method("request_jump") and not actor.has_method("request_sit") and not actor.has_method("set_crouching") and not actor.has_method("set_facing_lock"))
    check("invalid_input_rejected",not actor.set_move_input(Vector3(NAN,0,0)))
    begin_case("walk",Vector3(9,.02,-8))
    await ticks(20)
    await ticks(300,Vector3(0,0,1))
    check("walk_captured_speed",absf(Vector2(actor.actual_velocity.x,actor.actual_velocity.z).length()-actor.walk_speed)<.025,actor.actual_velocity)
    end_case()
    resume_case("walk_stop")
    await ticks(140)
    end_case()
    check("stop_returns_idle",actor.state==&"Idle" and actor.actual_velocity.length()<.02,actor.state)
    begin_case("jog",Vector3(9,.02,-10))
    await ticks(20)
    await ticks(300,Vector3(0,0,1),true)
    check("jog_captured_speed",absf(Vector2(actor.actual_velocity.x,actor.actual_velocity.z).length()-actor.jog_speed)<.025,actor.actual_velocity)
    end_case()
    resume_case("switch_turn_stop")
    await ticks(90,Vector3(0,0,1))
    check("jog_to_walk",actor.dominant_clip==&"Walk")
    await ticks(240,Vector3(0,0,-1))
    check("reverse_180_facing",actor.visual.basis.z.dot(Vector3(0,0,-1))>.99,actor.visual.rotation.y)
    await ticks(180,Vector3(1,0,0))
    check("turn_90_facing",actor.visual.basis.z.dot(Vector3(1,0,0))>.99,actor.visual.rotation.y)
    await ticks(60,Vector3(1,0,1).normalized())
    check("diagonal_no_speed_boost",Vector2(actor.actual_velocity.x,actor.actual_velocity.z).length()<actor.walk_speed*1.03)
    await ticks(140)
    end_case()
    place(Vector3(9,.02,0))
    await ticks(2,Vector3(0,0,1))
    await ticks(120)
    check("short_tap_returns_idle",actor.state==&"Idle",actor.state)
    for i in 3:
        await ticks(30,Vector3(0,0,1),i%2==1)
        await ticks(140)
        check("start_stop_repeat_%d"%i,actor.state==&"Idle")
    begin_case("redirect_turn",Vector3(9,.02,-4))
    await ticks(20,Vector3(-1,0,0))
    await ticks(240,Vector3(1,0,0))
    await ticks(150)
    check("redirect_turn_stops",actor.state==&"Idle")
    end_case()
    begin_case("cancel_turn",Vector3(9,.02,-4))
    await ticks(12,Vector3(-1,0,0))
    await ticks(150)
    check("cancel_turn_stops",actor.state==&"Idle")
    end_case()
    begin_case("slope_up",Vector3(-4,.02,-2.8),Vector3(0,0,-1))
    await ticks(20)
    await travel_until(Vector3(0,0,-1),-8.8)
    check("slope_up_20deg",actor.position.y>1.5,actor.position)
    end_case()
    begin_case("slope_down",Vector3(-4,1.73,-9))
    await ticks(20)
    await travel_until(Vector3(0,0,1),-2.5)
    check("slope_down_20deg",actor.position.y<.12,actor.position)
    end_case()
    begin_case("stairs_up",Vector3(3.8,.02,-2.1),Vector3(0,0,-1))
    await ticks(20)
    await travel_until(Vector3(0,0,-1),-5.8)
    check("stairs_up_20cm",actor.position.y>1.5,actor.position)
    end_case()
    begin_case("stairs_down",Vector3(3.8,1.62,-6))
    await ticks(20)
    await travel_until(Vector3(0,0,1),-1.9)
    check("stairs_down_20cm",actor.position.y<.1,actor.position)
    end_case()
    begin_case("small_step",Vector3(0,.02,-3.8),Vector3(0,0,-1))
    await ticks(20)
    await ticks(120,Vector3(0,0,-1))
    check("step_15cm",actor.position.y>.13,actor.position)
    end_case()
    place(Vector3(4.2,.02,3),Vector3(0,0,-1))
    await ticks(20)
    await ticks(240,Vector3(0,0,-1))
    check("45cm_obstacle_blocked",actor.position.z>2.1 and actor.position.y<.1,actor.position)
    place(Vector3(5.6,.02,-4.5),Vector3(-1,0,0))
    await ticks(20)
    await ticks(180,Vector3(-1,0,0))
    check("stairs_side_blocked",actor.position.y<.3,actor.position)
    place(Vector3(0,.02,-10),Vector3(0,0,-1))
    await ticks(20)
    await ticks(240,Vector3(0,0,-1),true)
    check("wall_blocks_root_motion",actor.position.z> -11.7 and actor.actual_velocity.length()<.02,actor.position)
    place(Vector3(3.8,1.62,-6),Vector3(1,0,0))
    await ticks(20)
    await ticks(240,Vector3(1,0,0))
    check("gravity_off_ledge",actor.position.y<.1 and actor.grounded,actor.position)
    var other:Godot100StyleCharacter=load("res://addons/godot_100style/gray_humanoid.tscn").instantiate()
    other.position=Vector3(10,.02,5)
    root.add_child(other)
    check("independent_config",actor.config!=other.config)
    check("independent_shape",actor.get_node("Collider").shape!=other.get_node("Collider").shape)
    other.queue_free()
    for name:String in results.keys():
        if name.ends_with("_contact"):
            var m:Dictionary=results[name]
            check(name+"_penetration",m.max_penetration_m<=(.01 if name in ["walk_contact","jog_contact","walk_stop_contact","switch_turn_stop_contact","redirect_turn_contact","cancel_turn_contact"] else .02),m.max_penetration_m)
            check(name+"_slip",m.max_support_slip_m<=.05,m.max_support_slip_m)
            check(name+"_coverage",m.support_samples>=20,m.support_samples)
    var report:Dictionary={"status":"pass" if failures.is_empty() else "fail","engine":Engine.get_version_info().string,"physics":"Jolt Physics","failures":failures,"scenarios":results,"glb_sha256":FileAccess.get_sha256("res://addons/godot_100style/assets/gray_humanoid.glb"),"motion_data_sha256":FileAccess.get_sha256("res://addons/godot_100style/assets/motion_data.json"),"controller_sha256":FileAccess.get_sha256("res://addons/godot_100style/character.gd"),"grounding_sha256":FileAccess.get_sha256("res://addons/godot_100style/foot_targets.gd"),"contact_method":"Independent skinning of delivered plantar vertices during skeleton_updated; all grounded frames (including idle, starts, stops and turns) for penetration; support weights >= 0.5 (including contact transitions) for slip; marker switches and missing ground end slip intervals."}
    var file:=FileAccess.open("res://reports/runtime_validation.json",FileAccess.WRITE)
    file.store_string(JSON.stringify(report,"\t")+"\n")
    print("REGRESSION ",report.status," ",failures)
    quit(0 if failures.is_empty() else 1)

func _prepare_skin_points() -> void:
    var mesh: MeshInstance3D = actor.model.find_children("*", "MeshInstance3D", true, false)[0]
    _skin = mesh.skin
    var arrays := mesh.mesh.surface_get_arrays(0)
    var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
    var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
    for side: String in ["Left", "Right"]:
        var points: Array = []
        for i in vertices.size():
            if vertices[i].y > 0.014:
                continue
            var foot_weight := 0.0
            var influences: Array = []
            for j in 4:
                var bind := bones[i*4+j]
                var w := weights[i*4+j]
                if w < 0.0001:
                    continue
                var bone := actor.skeleton.find_bone(_skin.get_bind_name(bind)) if _skin.get_bind_name(bind) != &"" else _skin.get_bind_bone(bind)
                var name := actor.skeleton.get_bone_name(bone)
                if String(name).begins_with(side) and ("Foot" in String(name) or "Toes" in String(name)):
                    foot_weight += w
                influences.append([bone, _skin.get_bind_pose(bind), w])
            if foot_weight > 0.8:
                points.append({"rest": vertices[i], "influences": influences})
        _skin_points[side] = points
    print("PLANTAR_VERTICES ", _skin_points.Left.size(), " / ", _skin_points.Right.size())

func _sample_feet() -> void:
    if case_name == "" or not actor.grounded:
        _last_support.clear()
        return
    var sk := actor.skeleton
    var poses: Array[Transform3D] = []
    for b in sk.get_bone_count():
        poses.append(sk.get_bone_global_pose(b))
    for leg: Dictionary in actor.grounding.legs:
        var side: String = leg.side
        var weight: float = actor.grounding._contact_weight(side)
        if weight < 0.5:
            _last_support.erase(side)
        if weight >= 0.5:
            metrics.support_samples += 1
            var heel: Vector3 = sk.global_transform * (poses[leg.foot] * leg.heel_marker)
            var toe: Vector3 = sk.global_transform * (poses[leg.toe] * leg.toe_marker)
            # Compare clearance above each point's own ground, since the downhill
            # toe is lower in world Y even when the heel is the planted pivot.
            var heel_ray := PhysicsRayQueryParameters3D.create(heel+Vector3.UP*0.12, heel-Vector3.UP*0.12, 1, [actor.get_rid()])
            var toe_ray := PhysicsRayQueryParameters3D.create(toe+Vector3.UP*0.12, toe-Vector3.UP*0.12, 1, [actor.get_rid()])
            var heel_hit := actor.get_world_3d().direct_space_state.intersect_ray(heel_ray)
            var toe_hit := actor.get_world_3d().direct_space_state.intersect_ray(toe_ray)
            var heel_gap: float = absf(heel.y-heel_hit.position.y) if not heel_hit.is_empty() else INF
            var toe_gap: float = absf(toe.y-toe_hit.position.y) if not toe_hit.is_empty() else INF
            var point := heel if heel_gap <= toe_gap else toe
            var marker := "heel" if heel_gap <= toe_gap else "toe"
            # A foot hanging beyond a ledge is not a planted support foot even while
            # the body's collider still touches the platform. Keep penetration
            # sampling below, but never bridge a slip interval across missing ground.
            var support_hit := heel_hit if heel_gap <= toe_gap else toe_hit
            if support_hit.is_empty():
                _last_support.erase(side)
            elif _last_support.has(side) and _last_support[side].marker == marker:
                var start: Vector3 = _last_support[side].point
                var slip := Vector2(point.x-start.x, point.z-start.z).length()
                if slip > metrics.max_support_slip_m:
                    metrics.slip_peak = {"clip": actor.dominant_clip, "phase": actor.animation_time(), "side": side,
                        "locked": leg.locked, "weight": weight, "start": [start.x,start.y,start.z], "point": [point.x,point.y,point.z],
                        "facing_yaw": actor.visual.rotation.y, "speed": actor.actual_velocity.length()}
                    metrics.slip_peak["hip_drop"] = actor.grounding._hip_drop
                    metrics.slip_peak["marker"] = marker
                    metrics.slip_peak["anchor_toe"] = leg.anchor_toe
                    var target_point: Vector3 = leg.target.global_transform*(leg.heel_marker if marker == "heel" else sk.get_bone_global_pose(leg.foot).affine_inverse()*sk.get_bone_global_pose(leg.toe)*leg.toe_marker)
                    metrics.slip_peak["target_point"] = [target_point.x,target_point.y,target_point.z]
                    metrics.slip_peak["anchor"] = [leg.anchor.x,leg.anchor.y,leg.anchor.z]
                metrics.max_support_slip_m = maxf(metrics.max_support_slip_m, slip)
            else:
                _last_support[side] = {"point": point, "marker": marker}
        for sample: Dictionary in _skin_points[side]:
            var local := Vector3.ZERO
            for influence: Array in sample.influences:
                local += (poses[influence[0]] * (influence[1] * sample.rest)) * influence[2]
            var world := sk.global_transform * local
            var ray := PhysicsRayQueryParameters3D.create(world+Vector3.UP*0.25, world-Vector3.UP*0.35, 1, [actor.get_rid()])
            var hit := actor.get_world_3d().direct_space_state.intersect_ray(ray)
            if not hit.is_empty() and hit.normal.y > 0.7:
                var depth:float=maxf(0,hit.position.y-world.y)
                if depth>metrics.max_penetration_m:
                    metrics.penetration_peak={"point":[world.x,world.y,world.z],"body":[actor.position.x,actor.position.y,actor.position.z],
                        "side":side,"contact":weight,"phase":actor.animation_time(),"hip_drop":actor.grounding._hip_drop,
                        "foot_target_error_m":(sk.global_transform*poses[leg.foot]).origin.distance_to(leg.target.global_position),
                        "ik_influence":leg.ik.influence,"rest":[sample.rest.x,sample.rest.y,sample.rest.z],
                        "foot_origin":[leg.target.global_position.x,leg.target.global_position.y,leg.target.global_position.z],
                        "influences":sample.influences.map(func(q:Array)->Dictionary:return {"bone":sk.get_bone_name(q[0]),"weight":q[2]}),
                        "grounding":actor.grounding.debug_samples.duplicate(true)}
                metrics.max_penetration_m = maxf(metrics.max_penetration_m,depth)
            metrics.skin_vertices += 1
