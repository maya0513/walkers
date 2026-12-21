extends SceneTree

func _initialize() -> void:
	var runner := Node3D.new()
	var script := load("res://tests/pose_search_scenarios.gd")
	if script == null:
		quit(1)
		return
	runner.set_script(script)
	root.add_child.call_deferred(runner)
