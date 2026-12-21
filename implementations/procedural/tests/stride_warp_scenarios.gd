extends "res://tests/scenarios.gd"
## Reuse the independent final-skin/material oracle for low-speed A/B trials.
var warp_enabled := true

func _ready() -> void:
	cases = [
		{"name":"slow_040","duration":8.0,"start":Vector3(0,.005,5),"direction":Vector3.FORWARD,"speed":.4},
		{"name":"slow_070","duration":6.0,"start":Vector3(0,.005,5),"direction":Vector3.FORWARD,"speed":.7},
		{"name":"slow_100","duration":5.0,"start":Vector3(0,.005,5),"direction":Vector3.FORWARD,"speed":1.0},
		{"name":"walk","duration":4.0,"start":Vector3(0,.005,5),"direction":Vector3.FORWARD,"speed":1.4},
		{"name":"jog","duration":3.5,"start":Vector3(0,.005,5),"direction":Vector3.FORWARD,"speed":2.8}]
	for arg in OS.get_cmdline_user_args():
		if arg == "--warp=off":
			warp_enabled = false
	super._ready()
	actor.config.stride_warp_enabled = warp_enabled
	report_path = "res://reports/stride_%s_r%d.json" % ["on" if warp_enabled else "off", render_rate]

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not samples.is_empty():
		var row: Dictionary = samples[-1]
		row["effective_stride_scale"] = actor.animator.effective_stride_scale
		row["posture_gain"] = actor.stride_posture.gain
		row["phase_rate_hz"] = actor.animator.stride_warp.phase_rate

func _finish() -> void:
	super._finish()
	var report: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(report_path))
	var failures: Array = report.failures
	for result: Dictionary in report.results:
		var phase_distance_error := 0.0
		var count := 0
		var rate_sum := 0.0
		var scale_sum := 0.0
		var last: Dictionary = {}
		for row: Dictionary in result.samples:
			if row.time > 2.0 and row.pose_state == "Move" and last.get("pose_state", "") == "Move" and row.has("effective_stride_scale"):
				var mix: Dictionary = actor.animator._gait_mix(float(row.speed))
				var stride := lerpf(float(mix.a.stride), float(mix.b.stride), float(mix.weight))
				var progress := fposmod(float(row.phase)-float(last.phase), 1.0)
				var previous: Array = last.position
				var current: Array = row.position
				var travel := Vector2(current[0]-previous[0], current[2]-previous[2]).length()
				phase_distance_error = maxf(phase_distance_error, absf(progress*stride*float(row.effective_stride_scale)-travel))
				rate_sum += float(row.phase_rate_hz)
				scale_sum += float(row.effective_stride_scale)
				count += 1
			last = row
		result["stride_measurement"] = {"sample_count":count,"mean_phase_rate_hz":rate_sum/maxi(count,1),
			"mean_spatial_scale":scale_sum/maxi(count,1),"maximum_phase_vs_actor_distance_error_m":phase_distance_error}
		if count < 30:
			failures.append(result.name+": missing stride samples")
		if phase_distance_error > .0002:
			failures.append(result.name+": warped stride and body travel disagree")
		if String(result.name).begins_with("slow_"):
			var expected: float = .4 if result.name == "slow_040" else .7 if result.name == "slow_070" else 1.0
			if absf(float(result.mean_speed_after_settle)-expected) > .02:
				failures.append(result.name+": wrong actual speed")
			if result.support_drift_max_m > .02 or result.sole_penetration_max_m > .01:
				failures.append(result.name+": skin slip/penetration exceeded the original limits")
			for side in ["Left","Right"]:
				if int(result.eligible_support_samples[side]) < 8:
					failures.append(result.name+": missing actual locked support samples for "+side)
		if warp_enabled and result.name == "slow_040" and float(result.stride_measurement.mean_phase_rate_hz) < .6:
			failures.append("slow_040: walking still plays in extreme slow motion")
	report["warp_enabled"] = warp_enabled
	report["status"] = "pass" if failures.is_empty() else "fail"
	report["scope"] = "final skinned feet, body travel, cadence and head motion; not aesthetic or physical motion acceptance"
	FileAccess.open(report_path,FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
	print("STRIDE_WARP_COMPLETE ","on" if warp_enabled else "off"," failures=",failures)
	get_tree().quit(0 if failures.is_empty() else 1)
